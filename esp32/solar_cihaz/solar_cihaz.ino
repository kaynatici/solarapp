/*
 * Solar App - ESP32 ölçüm cihazı
 *
 * Sensörleri okur, OLCUM_ARALIGI_DK dakikalık ortalamaları HTTPS ile
 * Cloud Function "olcumGonder"e yollar. İnternet yokken ölçümler bellekte
 * biriktirilir (en fazla TAMPON_KAPASITE adet) ve bağlantı gelince toplu gönderilir.
 *
 * İlk istekte cihaz kendini sunucuya kaydeder (eşleştirme kodu + panel bilgisi),
 * sonra uygulamada "Kayıt ol" ekranında CIHAZ_ID + ESLESTIRME_KODU ile hesap açılır.
 *
 * Gerekli kütüphaneler (Arduino IDE > Kütüphane Yöneticisi), yalnızca açık sensörler için:
 *   - INA226 (Rob Tillaart)          akım/gerilim
 *   - BH1750 (Christopher Laws)      ışık (lux -> W/m²)
 *   - Adafruit AHTX0                 AHT20 ortam sıcaklığı/nemi
 *   - OneWire, DallasTemperature     DS18B20 panel sıcaklığı
 * INA226, BH1750 ve AHT20 aynı I2C hattını paylaşır (SDA=21, SCL=22).
 * Kart: "ESP32 Dev Module" (esp32 by Espressif Systems, 2.x veya 3.x)
 */
#include <WiFi.h>
#include <WiFiClientSecure.h>
#include <HTTPClient.h>
#include <time.h>

#include "config.h"

#include <Wire.h>
#if SENSOR_INA226
#include <INA226.h>
INA226 ina226(INA226_ADRES);
#endif
#if SENSOR_BH1750
#include <BH1750.h>
BH1750 bh1750;
#endif
#if SENSOR_AHT20
#include <Adafruit_AHTX0.h>
Adafruit_AHTX0 aht20;
bool aht20Hazir = false;
#endif
#if SENSOR_DS18B20
#include <OneWire.h>
#include <DallasTemperature.h>
OneWire oneWire(DS18B20_PIN);
DallasTemperature ds18b20(&oneWire);
#endif

// ---- Sabitler ----
static const size_t TAMPON_KAPASITE = 144;  // 10 dk aralıkla 24 saat
static const size_t PAKET_BOYUTU = 50;      // tek istekte en fazla (sunucu sınırı 200)
static const uint32_t HTTP_ZAMAN_ASIMI_MS = 15000;
static const time_t GECERLI_ZAMAN_ESIGI = 1700000000;  // NTP senkronu yapılmadıysa saat 1970'tedir

// ---- Ölçüm kaydı ----
struct Olcum {
  uint32_t zaman;  // Unix saniye (UTC); 0 = bilinmiyor, sunucu kendi saatini kullanır
  float akim, gerilim, guc;
  float isinim, panelSicaklik, ortamSicaklik, ortamNem;  // NAN = yok
};

// Halka tampon: en eski ölçüm silinerek yer açılır
Olcum tampon[TAMPON_KAPASITE];
size_t tamponBas = 0, tamponAdet = 0;

void tamponaEkle(const Olcum& o) {
  if (tamponAdet == TAMPON_KAPASITE) {
    tamponBas = (tamponBas + 1) % TAMPON_KAPASITE;
    tamponAdet--;
    Serial.println("[tampon] dolu, en eski ölçüm silindi");
  }
  tampon[(tamponBas + tamponAdet) % TAMPON_KAPASITE] = o;
  tamponAdet++;
}

void tampondanSil(size_t adet) {
  tamponBas = (tamponBas + adet) % TAMPON_KAPASITE;
  tamponAdet -= adet;
}

// ---- Örnekleme toplamları ----
struct Toplam {
  double akim = 0, gerilim = 0, guc = 0, isinim = 0, panelSic = 0, ortamSic = 0, nem = 0;
  uint16_t n = 0, nIsinim = 0, nPanelSic = 0, nOrtamSic = 0, nNem = 0;
} toplam;

static float ortalama(double t, uint16_t n) { return n ? (float)(t / n) : NAN; }

void ornekAl() {
  float akim = NAN, gerilim = NAN;
#if SENSOR_INA226
  akim = ina226.getCurrent();                                  // A
  gerilim = ina226.getBusVoltage() + ina226.getShuntVoltage();  // panel uçları (V)
#endif
  akim *= AKIM_CARPANI;
  gerilim *= GERILIM_CARPANI;
  if (isnan(akim) || isnan(gerilim)) return;  // zorunlu alanlar yoksa örnek sayılmaz

  toplam.akim += akim;
  toplam.gerilim += gerilim;
  toplam.guc += akim * gerilim;  // anlık gücün ortalaması (ortalamaların çarpımı değil)
  toplam.n++;

#if SENSOR_BH1750
  float lux = bh1750.readLightLevel();
  if (lux >= 0) {  // negatif: okuma hatası
    toplam.isinim += lux / LUX_PER_WM2;
    toplam.nIsinim++;
  }
#endif
#if SENSOR_DS18B20
  ds18b20.requestTemperatures();
  float ps = ds18b20.getTempCByIndex(0);
  if (ps != DEVICE_DISCONNECTED_C) {
    toplam.panelSic += ps;
    toplam.nPanelSic++;
  }
#endif
#if SENSOR_AHT20
  sensors_event_t nemOlay, sicOlay;
  if (aht20Hazir && aht20.getEvent(&nemOlay, &sicOlay)) {
    toplam.ortamSic += sicOlay.temperature;
    toplam.nOrtamSic++;
    toplam.nem += nemOlay.relative_humidity;
    toplam.nNem++;
  }
#endif
}

void aralikKapat() {
  if (toplam.n == 0) {
    Serial.println("[olcum] bu aralıkta geçerli örnek yok");
    toplam = Toplam();
    return;
  }
  Olcum o;
  time_t simdi = time(nullptr);
  o.zaman = simdi > GECERLI_ZAMAN_ESIGI ? (uint32_t)simdi : 0;
  o.akim = ortalama(toplam.akim, toplam.n);
  o.gerilim = ortalama(toplam.gerilim, toplam.n);
  o.guc = ortalama(toplam.guc, toplam.n);
  o.isinim = ortalama(toplam.isinim, toplam.nIsinim);
  o.panelSicaklik = ortalama(toplam.panelSic, toplam.nPanelSic);
  o.ortamSicaklik = ortalama(toplam.ortamSic, toplam.nOrtamSic);
  o.ortamNem = ortalama(toplam.nem, toplam.nNem);
  tamponaEkle(o);
  Serial.printf("[olcum] %u örnek: %.2f A, %.2f V, %.1f W (tamponda %u)\n",
                toplam.n, o.akim, o.gerilim, o.guc, (unsigned)tamponAdet);
  toplam = Toplam();
}

// ---- JSON ----
static void alanEkle(String& s, const char* ad, float v, int basamak) {
  if (isnan(v)) return;
  s += ",\"";
  s += ad;
  s += "\":";
  s += String(v, basamak);
}

static void jsonMetin(String& s, const char* metin) {
  s += '"';
  for (const char* p = metin; *p; p++) {
    if (*p == '"' || *p == '\\') s += '\\';
    s += *p;
  }
  s += '"';
}

String paketJson(size_t adet) {
  String s;
  s.reserve(160 * adet + 200);
  s += "{\"olcumler\":[";
  for (size_t i = 0; i < adet; i++) {
    const Olcum& o = tampon[(tamponBas + i) % TAMPON_KAPASITE];
    if (i) s += ',';
    s += "{\"akim\":" + String(o.akim, 3) + ",\"gerilim\":" + String(o.gerilim, 2);
    alanEkle(s, "guc", o.guc, 2);
    alanEkle(s, "isinim", o.isinim, 1);
    alanEkle(s, "panel_sicaklik", o.panelSicaklik, 1);
    alanEkle(s, "ortam_sicaklik", o.ortamSicaklik, 1);
    alanEkle(s, "ortam_nem", o.ortamNem, 1);
    if (o.zaman) s += ",\"zaman\":" + String(o.zaman);
    s += '}';
  }
  // İlk kayıt bilgileri: cihaz zaten kayıtlıysa sunucu bunları yok sayar
  s += "],\"eslestirmeKodu\":";
  jsonMetin(s, ESLESTIRME_KODU);
  s += ",\"ad\":";
  jsonMetin(s, PANEL_ADI);
  s += ",\"enlem\":" + String(PANEL_ENLEM, 6);
  s += ",\"boylam\":" + String(PANEL_BOYLAM, 6);
  s += ",\"aralikDk\":" + String(OLCUM_ARALIGI_DK);
  s += ",\"kapasiteW\":" + String(PANEL_GUCU_W, 3);
  s += '}';
  return s;
}

// ---- Gönderim ----
WiFiClientSecure tls;
uint32_t sonrakiDenemeMs = 0;
uint32_t beklemeMs = 0;

enum class Sonuc { Tamam, TekrarDene, Kalici };

Sonuc paketGonder(size_t adet) {
  static const String url = String("https://") + FUNCTIONS_BOLGE + "-" + FIREBASE_PROJE_ID +
                            ".cloudfunctions.net/olcumGonder";
  HTTPClient http;
  http.setTimeout(HTTP_ZAMAN_ASIMI_MS);
  if (!http.begin(tls, url)) return Sonuc::TekrarDene;
  http.addHeader("Content-Type", "application/json");
  http.addHeader("X-Cihaz-Id", CIHAZ_ID);
  http.addHeader("Authorization", String("Bearer ") + CIHAZ_ANAHTARI);

  int kod = http.POST(paketJson(adet));
  String yanit = kod > 0 ? http.getString() : http.errorToString(kod);
  http.end();
  Serial.printf("[http] %d %s\n", kod, yanit.c_str());

  if (kod == 200) return Sonuc::Tamam;
  // 400: veriler geçersiz, tekrar göndermek işe yaramaz -> atılır
  if (kod == 400) return Sonuc::Kalici;
  // 401/403: anahtar veya eşleştirme kodu hatalı. Veri korunur; config.h'yi düzeltin.
  if (kod == 401 || kod == 403) {
    Serial.println("[http] Kimlik reddedildi: CIHAZ_ANAHTARI / ESLESTIRME_KODU'nu kontrol edin");
  }
  return Sonuc::TekrarDene;
}

void gonder() {
  if (tamponAdet == 0 || WiFi.status() != WL_CONNECTED) return;
  if ((int32_t)(millis() - sonrakiDenemeMs) < 0) return;

  while (tamponAdet > 0) {
    size_t adet = tamponAdet < PAKET_BOYUTU ? tamponAdet : PAKET_BOYUTU;
    Sonuc s = paketGonder(adet);
    if (s == Sonuc::TekrarDene) {
      // Üstel geri çekilme: 30 sn, 1 dk, 2 dk ... en fazla 15 dk
      const uint32_t enFazla = 15UL * 60 * 1000;
      beklemeMs = beklemeMs == 0 ? 30000 : (beklemeMs * 2 > enFazla ? enFazla : beklemeMs * 2);
      sonrakiDenemeMs = millis() + beklemeMs;
      return;
    }
    tampondanSil(adet);
    beklemeMs = 0;
  }
}

// ---- WiFi ----
uint32_t sonWifiDenemeMs = 0;

void wifiKontrol() {
  if (WiFi.status() == WL_CONNECTED) return;
  if (sonWifiDenemeMs && millis() - sonWifiDenemeMs < 30000) return;
  sonWifiDenemeMs = millis();
  Serial.println("[wifi] bağlanılıyor...");
  WiFi.disconnect();
  WiFi.begin(WIFI_SSID, WIFI_SIFRE);
}

// ---- Ana döngü ----
uint32_t sonOrnekMs = 0, aralikBaslangicMs = 0;

void setup() {
  Serial.begin(115200);
  delay(200);
  Serial.printf("\nSolar cihaz %s başlıyor\n", CIHAZ_ID);

  Wire.begin();
#if SENSOR_INA226
  if (!ina226.begin()) Serial.println("[sensor] INA226 bulunamadı!");
  // 0,1 ohm şönt: en fazla 81,92 mV / 0,1 = ~0,8 A
  ina226.setMaxCurrentShunt(INA226_MAKS_AKIM_A, INA226_SONT_OHM);
#endif
#if SENSOR_BH1750
  if (!bh1750.begin(BH1750::CONTINUOUS_HIGH_RES_MODE)) Serial.println("[sensor] BH1750 bulunamadı!");
  // Varsayılan aralık ~54.000 lux'te doyar; doğrudan güneş ~100.000 lux.
  // MTreg=31 ile aralık ~120.000 lux'e çıkar.
  bh1750.setMTreg(31);
#endif
#if SENSOR_AHT20
  aht20Hazir = aht20.begin();
  if (!aht20Hazir) Serial.println("[sensor] AHT20 bulunamadı!");
#endif
#if SENSOR_DS18B20
  ds18b20.begin();
#endif

#if KOK_SERTIFIKA_KULLAN
  tls.setCACert(KOK_SERTIFIKA);
#else
  tls.setInsecure();
#endif

  WiFi.mode(WIFI_STA);
  WiFi.setAutoReconnect(true);
  wifiKontrol();
  // UTC; saat dilimi sunucu ve uygulamada uygulanır
  configTime(0, 0, "pool.ntp.org", "time.google.com");

  aralikBaslangicMs = millis();
}

void loop() {
  wifiKontrol();

  uint32_t simdi = millis();
  if (simdi - sonOrnekMs >= ORNEKLEME_SN * 1000UL) {
    sonOrnekMs = simdi;
    ornekAl();
  }
  if (simdi - aralikBaslangicMs >= OLCUM_ARALIGI_DK * 60000UL) {
    aralikBaslangicMs += OLCUM_ARALIGI_DK * 60000UL;
    aralikKapat();
  }
  gonder();
  delay(50);
}
