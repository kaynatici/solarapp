// Bu dosyayı aynı klasöre "config.h" adıyla kopyalayıp düzenleyin.
// config.h .gitignore'dadır: anahtarlar GitHub'a gitmez.
#pragma once

// --- WiFi ---
#define WIFI_SSID      "ev-wifi"
#define WIFI_SIFRE     "wifi-sifresi"

// --- Sunucu ---
// Firebase proje ID'si (Firebase konsolu > Proje ayarları)
#define FIREBASE_PROJE_ID  "proje-id"
#define FUNCTIONS_BOLGE    "europe-west1"

// --- Cihaz kimliği ---
// CIHAZ_ID: 4-40 karakter; harf, rakam, - ve _. Uygulamada kayıt olurken bunu girersiniz.
#define CIHAZ_ID         "SOLAR-0001"
// CIHAZ_ANAHTARI: en az 16 karakter, rastgele ve gizli. Cihazın sunucuya kimliğini kanıtlar.
//   PowerShell ile üretmek için:  [guid]::NewGuid().ToString("N")
#define CIHAZ_ANAHTARI   "buraya-en-az-16-karakterlik-rastgele-anahtar"
// ESLESTIRME_KODU: en az 6 karakter. Uygulamada kayıt olurken / cihaz eklerken girilir.
#define ESLESTIRME_KODU  "482915"

// --- Panel bilgileri (yalnızca ilk kayıtta kullanılır) ---
#define PANEL_ADI   "Çatı Paneli"
#define PANEL_ENLEM   39.92
#define PANEL_BOYLAM  32.85
// Panelin etiket gücü (W). Ör. 12 V × 0,15 A ≈ 1,8 W. "Üretim durdu" uyarısı ve
// beklenen üretim hesabı buna göre ölçeklenir.
#define PANEL_GUCU_W  1.8

// --- Ölçüm ---
// Sensörler ORNEKLEME_SN saniyede bir okunur; OLCUM_ARALIGI_DK dakikanın ortalaması gönderilir.
// Uygulamadaki enerji hesabı 10 dakikalık bloklara göredir; 1, 2, 5 veya 10 seçin.
#define ORNEKLEME_SN       5
#define OLCUM_ARALIGI_DK   10

// --- Sensörler: kullanmadıklarınızı 0 yapın ---
#define SENSOR_INA219   1   // akım/gerilim (I2C: SDA=21, SCL=22)
// INA219 ölçüm aralığı: küçük panel (< 1 A) için 1 daha hassastır; 2 A'e kadar 0 yapın.
#define INA219_1A_ARALIGI 1
#define SENSOR_DHT22    1   // ortam sıcaklığı/nemi
#define DHT_PIN         4
#define SENSOR_DS18B20  1   // panel sıcaklığı
#define DS18B20_PIN     15
#define SENSOR_ISINIM   1   // analog ışınım sensörü (ör. referans hücre/piranometre)
#define ISINIM_PIN      34
// ADC milivoltunu W/m²'ye çeviren katsayı; sensörünüzün veri sayfasına göre kalibre edin.
#define ISINIM_W_M2_PER_MV  0.5f

// INA219 yerine harici şönt/bölücü kullanıyorsanız bu katsayılarla ölçeklenir.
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
