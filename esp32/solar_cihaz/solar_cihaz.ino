/*
 * Solar App - ESP32 ölçüm cihazı (ÖRNEK; kendi donanımınıza göre uyarlayın)
 *
 * Firebase ücretsiz (Spark) planıyla çalışır, sunucu kodu gerekmez:
 *   1. Cihaz Firebase Auth'a kendi hesabıyla girer:
 *        e-posta = cihaz-<cihaz id küçük harf>@solarapp.local, şifre = CIHAZ_ANAHTARI
 *      Hesap yoksa ilk açılışta kendisi oluşturur.
 *   2. cihazlar/{CIHAZ_ID} belgesine eşleştirme kodunu, paneller/{CIHAZ_ID}
 *      belgesine panel bilgilerini yazar (panel yoksa).
 *   3. OLCUM_ARALIGI_DK dakikalık ortalamaları paneller/{CIHAZ_ID}/dakikalik
 *      altına Firestore REST API ile yazar. İnternet yokken ölçümler bellekte
 *      biriktirilir (en fazla TAMPON_KAPASITE adet) ve bağlantı gelince toplu gönderilir.
 * Sonra uygulamada "Kayıt ol" ekranında CIHAZ_ID + ESLESTIRME_KODU ile hesap açılır.
 * Ayrıntılı veri biçimi: docs/KURULUM.md "Cihaz veri protokolü".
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
static const size_t PAKET_BOYUTU = 20;      // tek istekte en fazla ölçüm
static const uint32_t HTTP_ZAMAN_ASIMI_MS = 15000;
static const time_t GECERLI_ZAMAN_ESIGI = 1700000000;  // NTP senkronu yapılmadıysa saat 1970'tedir

// ---- Ölçüm kaydı ----
struct Olcum {
  uint32_t zaman;  // Unix saniye (UTC); 0 = bilinmiyor, Firestore sunucu saatini kullanır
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
  // Güvenlik kurallarındaki aralıklar: dışındaki değerler gönderilmez
  if (!(o.akim >= -100 && o.akim <= 100 && o.gerilim >= 0 && o.gerilim <= 1000)) {
    Serial.println("[olcum] akım/gerilim aralık dışında, ölçüm atıldı");
    toplam = Toplam();
    return;
  }
  if (!(o.isinim >= 0 && o.isinim <= 2000)) o.isinim = NAN;
  if (!(o.panelSicaklik >= -50 && o.panelSicaklik <= 120)) o.panelSicaklik = NAN;
  if (!(o.ortamSicaklik >= -50 && o.ortamSicaklik <= 70)) o.ortamSicaklik = NAN;
  if (!(o.ortamNem >= 0 && o.ortamNem <= 100)) o.ortamNem = NAN;
  tamponaEkle(o);
  Serial.printf("[olcum] %u örnek: %.2f A, %.2f V, %.1f W (tamponda %u)\n",
                toplam.n, o.akim, o.gerilim, o.guc, (unsigned)tamponAdet);
  toplam = Toplam();
}

// ---- JSON yardımcıları ----
static void jsonMetin(String& s, const char* metin) {
  s += '"';
  for (const char* p = metin; *p; p++) {
    if (*p == '"' || *p == '\\') s += '\\';
    s += *p;
  }
  s += '"';
}

// Firestore REST değerleri
static void fsSayi(String& s, const char* ad, float v, int basamak, bool& ilk) {
  if (isnan(v)) return;
  if (!ilk) s += ',';
  ilk = false;
  s += '"';
  s += ad;
  s += "\":{\"doubleValue\":";
  s += String(v, basamak);
  s += '}';
}

static String rfc3339(uint32_t unixSn) {
  time_t t = unixSn;
  struct tm tmv;
  gmtime_r(&t, &tmv);
  char buf[24];
  strftime(buf, sizeof(buf), "%Y-%m-%dT%H:%M:%SZ", &tmv);
  return String(buf);
}

// Yanıttaki "anahtar": "değer" metnini bulur (yalnızca düz metin değerler için)
static String jsonAlan(const String& yanit, const char* anahtar) {
  String ara = String('"') + anahtar + '"';
  int i = yanit.indexOf(ara);
  if (i < 0) return "";
  i = yanit.indexOf(':', i + ara.length());
  if (i < 0) return "";
  i = yanit.indexOf('"', i);
  if (i < 0) return "";
  int j = yanit.indexOf('"', i + 1);
  return j < 0 ? "" : yanit.substring(i + 1, j);
}

// ---- HTTPS ----
WiFiClientSecure tls;

static int httpPost(const String& url, const String& govde, String& yanit, const String& token = "") {
  HTTPClient http;
  http.setTimeout(HTTP_ZAMAN_ASIMI_MS);
  if (!http.begin(tls, url)) {
    yanit = "baglanti kurulamadi";
    return -1;
  }
  http.addHeader("Content-Type", "application/json");
  if (token.length()) http.addHeader("Authorization", "Bearer " + token);
  int kod = http.POST(govde);
  yanit = kod > 0 ? http.getString() : http.errorToString(kod);
  http.end();
  return kod;
}

static int httpGet(const String& url, String& yanit, const String& token) {
  HTTPClient http;
  http.setTimeout(HTTP_ZAMAN_ASIMI_MS);
  if (!http.begin(tls, url)) {
    yanit = "baglanti kurulamadi";
    return -1;
  }
  http.addHeader("Authorization", "Bearer " + token);
  int kod = http.GET();
  yanit = kod > 0 ? http.getString() : http.errorToString(kod);
  http.end();
  return kod;
}

// ---- Firebase Auth (REST) ----
String idToken;
uint32_t tokenAlinmaMs = 0;
bool anahtarHatali = false;  // hesap var ama CIHAZ_ANAHTARI uyuşmuyor

static String cihazEposta() {
  String id = CIHAZ_ID;
  id.toLowerCase();
  return "cihaz-" + id + "@solarapp.local";
}

static bool authIstek(const char* islem, String& yanit) {
  String url = String("https://identitytoolkit.googleapis.com/v1/accounts:") + islem + "?key=" + FIREBASE_API_KEY;
  String govde = "{\"email\":";
  jsonMetin(govde, cihazEposta().c_str());
  govde += ",\"password\":";
  jsonMetin(govde, CIHAZ_ANAHTARI);
  govde += ",\"returnSecureToken\":true}";
  int kod = httpPost(url, govde, yanit);
  if (kod != 200) return false;
  idToken = jsonAlan(yanit, "idToken");
  tokenAlinmaMs = millis();
  return idToken.length() > 0;
}

// Geçerli bir kimlik jetonu sağlar (jetonlar 1 saat geçerlidir; 50 dakikada yenilenir)
bool oturumAc() {
  if (idToken.length() && millis() - tokenAlinmaMs < 50UL * 60 * 1000) return true;
  idToken = "";
  String yanit;
  if (authIstek("signInWithPassword", yanit)) {
    Serial.println("[auth] giriş yapıldı");
    return true;
  }
  // Hesap yoksa oluştur (ilk açılış)
  if (yanit.indexOf("EMAIL_NOT_FOUND") >= 0 || yanit.indexOf("INVALID_LOGIN_CREDENTIALS") >= 0) {
    String y2;
    if (authIstek("signUp", y2)) {
      Serial.println("[auth] cihaz hesabı oluşturuldu");
      return true;
    }
    if (y2.indexOf("EMAIL_EXISTS") >= 0) {
      anahtarHatali = true;
      Serial.println("[auth] Bu CIHAZ_ID başka bir anahtarla kayıtlı! CIHAZ_ANAHTARI'nı kontrol edin.");
    } else {
      Serial.printf("[auth] hesap oluşturulamadı: %s\n", y2.c_str());
    }
    return false;
  }
  if (yanit.indexOf("INVALID_PASSWORD") >= 0) {
    anahtarHatali = true;
    Serial.println("[auth] CIHAZ_ANAHTARI yanlış! Bu CIHAZ_ID ilk kez başka bir anahtarla kaydedilmiş.");
    return false;
  }
  Serial.printf("[auth] giriş başarısız: %s\n", yanit.c_str());
  return false;
}

// ---- Firestore (REST) ----
static String belgeYolu(const String& yol) {
  return String("projects/") + FIREBASE_PROJE_ID + "/databases/(default)/documents/" + yol;
}

// Yazmalar tek istekte, ya hep ya hiç uygulanır. HTTP durum kodunu döner.
static int commit(const String& yazmalar, String& yanit) {
  String url = String("https://firestore.googleapis.com/v1/projects/") + FIREBASE_PROJE_ID +
               "/databases/(default)/documents:commit";
  return httpPost(url, "{\"writes\":[" + yazmalar + "]}", yanit, idToken);
}

bool kayitTamam = false;

// Eşleştirme kodunu ve (yoksa) panel belgesini yazar. Her açılışta bir kez çalışır.
bool cihaziKaydet() {
  String yanit;
  // 1. Eşleştirme kodu (yalnızca cihaz okuyabilir)
  String w = "{\"update\":{\"name\":\"" + belgeYolu(String("cihazlar/") + CIHAZ_ID) + "\",\"fields\":{";
  w += "\"eslestirmeKodu\":{\"stringValue\":";
  jsonMetin(w, ESLESTIRME_KODU);
  w += "}}},\"updateTransforms\":[{\"fieldPath\":\"olusturma\",\"setToServerValue\":\"REQUEST_TIME\"}]}";
  int kod = commit(w, yanit);
  if (kod != 200) {
    Serial.printf("[kayit] cihaz belgesi yazılamadı (%d): %s\n", kod, yanit.c_str());
    return false;
  }

  // 2. Panel belgesi; varsa yalnızca güç ve ölçüm aralığı güncellenir
  //    (ad ve konum uygulamadan değiştirilmiş olabilir)
  String panelYolu = belgeYolu(String("paneller/") + CIHAZ_ID);
  kod = httpGet("https://firestore.googleapis.com/v1/" + panelYolu, yanit, idToken);
  String p;
  if (kod == 404) {
    p = "{\"update\":{\"name\":\"" + panelYolu + "\",\"fields\":{";
    p += "\"ad\":{\"stringValue\":";
    jsonMetin(p, PANEL_ADI);
    p += "},\"cihazId\":{\"stringValue\":";
    jsonMetin(p, CIHAZ_ID);
    p += "},\"enlem\":{\"doubleValue\":" + String(PANEL_ENLEM, 6) + "}";
    p += ",\"boylam\":{\"doubleValue\":" + String(PANEL_BOYLAM, 6) + "}";
    p += ",\"kapasiteW\":{\"doubleValue\":" + String(PANEL_GUCU_W, 3) + "}";
    p += ",\"olcumAraligiDk\":{\"integerValue\":\"" + String(OLCUM_ARALIGI_DK) + "\"}";
    p += ",\"uyeUidler\":{\"arrayValue\":{}}";
    p += "}},\"currentDocument\":{\"exists\":false},";
    p += "\"updateTransforms\":[{\"fieldPath\":\"olusturmaTarihi\",\"setToServerValue\":\"REQUEST_TIME\"}]}";
  } else if (kod == 200) {
    p = "{\"update\":{\"name\":\"" + panelYolu + "\",\"fields\":{";
    p += "\"kapasiteW\":{\"doubleValue\":" + String(PANEL_GUCU_W, 3) + "}";
    p += ",\"olcumAraligiDk\":{\"integerValue\":\"" + String(OLCUM_ARALIGI_DK) + "\"}}},";
    p += "\"updateMask\":{\"fieldPaths\":[\"kapasiteW\",\"olcumAraligiDk\"]},\"currentDocument\":{\"exists\":true}}";
  } else {
    Serial.printf("[kayit] panel okunamadı (%d): %s\n", kod, yanit.c_str());
    return false;
  }
  kod = commit(p, yanit);
  if (kod != 200) {
    Serial.printf("[kayit] panel yazılamadı (%d): %s\n", kod, yanit.c_str());
    return false;
  }
  Serial.printf("[kayit] hazır. Uygulamada Cihaz ID: %s, eşleştirme kodu: config.h'deki ESLESTIRME_KODU\n", CIHAZ_ID);
  return true;
}

static void olcumYazmasi(String& s, const Olcum& o) {
  char belgeId[24];
  snprintf(belgeId, sizeof(belgeId), "%lu-%08lx", (unsigned long)o.zaman, (unsigned long)esp_random());
  s += "{\"update\":{\"name\":\"" + belgeYolu(String("paneller/") + CIHAZ_ID + "/dakikalik/" + belgeId) + "\",\"fields\":{";
  bool ilk = true;
  fsSayi(s, "akim", o.akim, 4, ilk);
  fsSayi(s, "gerilim", o.gerilim, 3, ilk);
  fsSayi(s, "guc", o.guc, 4, ilk);
  fsSayi(s, "isinim", o.isinim, 1, ilk);
  fsSayi(s, "panel_sicaklik", o.panelSicaklik, 1, ilk);
  fsSayi(s, "ortam_sicaklik", o.ortamSicaklik, 1, ilk);
  fsSayi(s, "ortam_nem", o.ortamNem, 1, ilk);
  if (o.zaman) s += ",\"zaman_damgasi\":{\"timestampValue\":\"" + rfc3339(o.zaman) + "\"}";
  s += "}},\"currentDocument\":{\"exists\":false}";
  // Saat bilinmiyorsa Firestore'un sunucu saati kullanılır
  if (!o.zaman) s += ",\"updateTransforms\":[{\"fieldPath\":\"zaman_damgasi\",\"setToServerValue\":\"REQUEST_TIME\"}]";
  s += '}';
}

String paketYazmalari(size_t adet) {
  String s;
  s.reserve(520 * adet + 300);
  uint32_t sonZaman = 0;
  for (size_t i = 0; i < adet; i++) {
    const Olcum& o = tampon[(tamponBas + i) % TAMPON_KAPASITE];
    if (i) s += ',';
    olcumYazmasi(s, o);
    if (o.zaman > sonZaman) sonZaman = o.zaman;
  }
  // Panelin "son ölçüm" zamanı (uygulamadaki bağlantı durumu için)
  s += ",{\"update\":{\"name\":\"" + belgeYolu(String("paneller/") + CIHAZ_ID) + "\",\"fields\":{";
  if (sonZaman) s += "\"sonOlcumMs\":{\"integerValue\":\"" + String((uint64_t)sonZaman * 1000ULL) + "\"}";
  s += "}},\"updateMask\":{\"fieldPaths\":[";
  if (sonZaman) s += "\"sonOlcumMs\"";
  s += "]},\"updateTransforms\":[{\"fieldPath\":\"sonOlcum\",\"setToServerValue\":\"REQUEST_TIME\"}],";
  s += "\"currentDocument\":{\"exists\":true}}";
  return s;
}

// ---- Gönderim ----
uint32_t sonrakiDenemeMs = 0;
uint32_t beklemeMs = 0;
size_t paketBoyutu = PAKET_BOYUTU;

enum class Sonuc { Tamam, TekrarDene, Kalici };

Sonuc paketGonder(size_t adet) {
  if (anahtarHatali) return Sonuc::TekrarDene;
  if (!oturumAc()) return Sonuc::TekrarDene;
  if (!kayitTamam) {
    kayitTamam = cihaziKaydet();
    if (!kayitTamam) return Sonuc::TekrarDene;
  }

  String yanit;
  int kod = commit(paketYazmalari(adet), yanit);
  Serial.printf("[firestore] %d (%u ölçüm)\n", kod, (unsigned)adet);
  if (kod == 200) return Sonuc::Tamam;
  Serial.println(yanit);

  if (kod == 401) {  // jetonun süresi doldu
    idToken = "";
    return Sonuc::TekrarDene;
  }
  if (kod == 400) return Sonuc::Kalici;  // biçim hatası: tekrar göndermek işe yaramaz
  if (kod == 403) {
    // Kurallar reddetti: önce kaydı yenile; tek ölçüm bile reddediliyorsa o ölçüm atılır
    if (adet == 1) return Sonuc::Kalici;
    kayitTamam = false;
    paketBoyutu = 1;
  }
  return Sonuc::TekrarDene;
}

void gonder() {
  if (tamponAdet == 0 || WiFi.status() != WL_CONNECTED) return;
  if ((int32_t)(millis() - sonrakiDenemeMs) < 0) return;

  while (tamponAdet > 0) {
    size_t adet = tamponAdet < paketBoyutu ? tamponAdet : paketBoyutu;
    Sonuc s = paketGonder(adet);
    if (s == Sonuc::TekrarDene) {
      // Üstel geri çekilme: 30 sn, 1 dk, 2 dk ... en fazla 15 dk
      const uint32_t enFazla = 15UL * 60 * 1000;
      beklemeMs = beklemeMs == 0 ? 30000 : (beklemeMs * 2 > enFazla ? enFazla : beklemeMs * 2);
      sonrakiDenemeMs = millis() + beklemeMs;
      return;
    }
    if (s == Sonuc::Kalici) Serial.printf("[firestore] %u ölçüm reddedildi ve atıldı\n", (unsigned)adet);
    tampondanSil(adet);
    beklemeMs = 0;
    if (s == Sonuc::Tamam) paketBoyutu = PAKET_BOYUTU;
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
  // UTC; saat dilimi uygulamada uygulanır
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
