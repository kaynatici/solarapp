// Bu dosyayı aynı klasöre "config.h" adıyla kopyalayıp düzenleyin.
// config.h .gitignore'dadır: anahtarlar GitHub'a gitmez.
#pragma once

// --- WiFi ---
#define WIFI_SSID      "ev-wifi"
#define WIFI_SIFRE     "wifi-sifresi"

// --- Firebase ---
// Firebase konsolu > Proje ayarları > Genel: "Proje kimliği" ve "Web API anahtarı".
// API anahtarı gizli değildir (uygulamada da bulunur); güvenliği Firestore kuralları sağlar.
#define FIREBASE_PROJE_ID  "solar-6422e"
#define FIREBASE_API_KEY   "AIza..."

// --- Cihaz kimliği ---
// CIHAZ_ID: 4-40 karakter; harf, rakam, - ve _. Uygulamada kayıt olurken bunu girersiniz.
#define CIHAZ_ID         "SOLAR-0001"
// CIHAZ_ANAHTARI: en az 16 karakter, rastgele ve gizli. Cihazın Firebase hesabının şifresidir.
//   İlk açılışta cihaz-<id>@solarapp.local hesabı bu şifreyle oluşturulur; sonra değiştirilemez.
//   PowerShell ile üretmek için:  [guid]::NewGuid().ToString("N")
#define CIHAZ_ANAHTARI   "buraya-en-az-16-karakterlik-rastgele-anahtar"
// ESLESTIRME_KODU: 8-64 karakter. Uygulamada kayıt olurken / cihaz eklerken girilir.
//   Bilen herkes panelinizi görebilir; tahmin edilmesi zor bir şey seçin.
#define ESLESTIRME_KODU  "Gunes-7391-Kod"

// --- Panel bilgileri (ad ve konum yalnızca ilk kayıtta kullanılır) ---
#define PANEL_ADI   "Çatı Paneli"
#define PANEL_ENLEM   39.92
#define PANEL_BOYLAM  32.85
// Panelin etiket gücü (W). Ör. 12 V × 0,15 A ≈ 1,8 W.
#define PANEL_GUCU_W  1.8

// --- Ölçüm ---
// Sensörler ORNEKLEME_SN saniyede bir okunur; OLCUM_ARALIGI_DK dakikanın ortalaması gönderilir.
// Uygulamadaki enerji hesabı 10 dakikalık bloklara göredir; 1, 2, 5 veya 10 seçin.
#define ORNEKLEME_SN       5
#define OLCUM_ARALIGI_DK   10

// --- Sensörler: kullanmadıklarınızı 0 yapın ---
// I2C (SDA=21, SCL=22): INA226 (0x40), BH1750 (0x23), AHT20 (0x38)
#define SENSOR_INA226   1   // akım/gerilim, ZORUNLU
#define INA226_ADRES        0x40
#define INA226_SONT_OHM     0.1f   // modül üzerindeki R100 = 0,1 ohm
#define INA226_MAKS_AKIM_A  0.8f
#define SENSOR_BH1750   1   // ışık sensörü (lux)
// Güneş ışığında yaklaşık 1 W/m² ≈ 120 lux. Kesin değer sahada kalibre edilir.
#define LUX_PER_WM2     120.0f
#define SENSOR_AHT20    1   // ortam sıcaklığı/nemi
#define SENSOR_DS18B20  1   // panel sıcaklığı (4,7 kΩ pull-up ile)
#define DS18B20_PIN     4

// Panel ölçümü INA226 üzerinden yapılır; harici bölücü/şönt kullanıyorsanız ölçekleyin.
#define AKIM_CARPANI    1.0f
#define GERILIM_CARPANI 1.0f

// --- TLS ---
// Varsayılan: sunucu sertifikası DOĞRULANMAZ (setInsecure). Bağlantı yine şifrelidir ama
// aynı ağdaki biri araya girip cihaz anahtarını görebilir. Daha güvenli kullanım için
// Google'ın kök sertifikasını (GTS Root R1, https://pki.goog/repository/) PEM olarak
// aşağıya yapıştırıp KOK_SERTIFIKA_KULLAN'ı 1 yapın.
#define KOK_SERTIFIKA_KULLAN 0
static const char KOK_SERTIFIKA[] PROGMEM = R"PEM(
-----BEGIN CERTIFICATE-----
...
-----END CERTIFICATE-----
)PEM";
