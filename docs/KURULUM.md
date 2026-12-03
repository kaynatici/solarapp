# Kurulum: kendi Firebase projeniz + ESP32

Bu rehber uygulamayı **size ait** yeni bir Firebase projesine taşır, sunucu
fonksiyonlarını yükler ve ESP32'yi bağlar. Komutlar Windows **PowerShell** içindir
(WSL gerekmez). Eski projedeki (`gunesproje2`) veriler taşınmaz.

## 1. Firebase projesini oluşturun

1. <https://console.firebase.google.com> > **Proje ekle**. Ad örneğin `solar-kaynatici`.
   Oluşan **proje ID**'sini not edin (ör. `solar-kaynatici-1a2b3`).
2. **Build > Firestore Database > Create database**
   - Konum: **europe-west1 (Belgium)**. Sonradan değiştirilemez.
   - "Production mode" seçin (kuralları biz yükleyeceğiz).
3. **Build > Authentication > Get started > Sign-in method > Email/Password** > Enable.
   (Uygulamadaki kullanıcı adları arka planda `ad@solarapp.local` e-postasına çevrilir.)
4. **Blaze planına geçin**: sol alttaki **Spark** > **Upgrade** > kart ekleyin.
   - Ardından <https://console.cloud.google.com/billing> > **Budgets & alerts** >
     örneğin **50 TL** bütçe ve %50/%90/%100 e-posta uyarısı oluşturun.
   - Tek cihaz için beklenen kullanım ücretsiz kotanın çok altındadır (günde ~150
     fonksiyon çağrısı, birkaç bin Firestore işlemi).

## 2. Uygulamayı yeni projeye bağlayın

Proje klasöründe (`solar_app`), en güncel kodu çektikten sonra:

```powershell
git pull
```

```powershell
firebase login
```

```powershell
dart pub global activate flutterfire_cli
```

```powershell
flutterfire configure --project=PROJE_ID
```

Platform sorusunda kullandıklarınızı (android, web, windows...) seçin. Bu komut
`lib/firebase_options.dart`, `android/app/google-services.json` ve `firebase.json`
içindeki proje bilgilerini yeni projeyle değiştirir.

```powershell
firebase use --add PROJE_ID
```

Takma ad sorulursa `default` yazın.

## 3. Sunucuyu yükleyin

```powershell
cd functions; npm install; cd ..
```

```powershell
firebase deploy --only "firestore:rules,firestore:indexes,functions"
```

İlk dağıtımda Google birkaç API'yi (Cloud Functions, Cloud Build, Artifact Registry,
Cloud Scheduler) etkinleştirir; 5-10 dakika sürebilir. Hata alırsanız komutu bir kez
daha çalıştırın. Sonunda şuna benzer bir adres görürsünüz:

```
Function URL (olcumGonder(europe-west1)): https://olcumgonder-xxxxx-ew.a.run.app
```

ESP32 kodu `https://europe-west1-PROJE_ID.cloudfunctions.net/olcumGonder` adresini
kullanır; bu adres de aynı fonksiyona gider.

## 4. ESP32'yi hazırlayın

1. Arduino IDE > **Tercihler > Ek kart yöneticisi URL'leri**:
   `https://espressif.github.io/arduino-esp32/package_esp32_index.json`
   Ardından **Kart Yöneticisi**'nden **esp32 by Espressif Systems** kurun.
2. **Kütüphane Yöneticisi**'nden (yalnızca kullandığınız sensörler için):
   `INA226` (Rob Tillaart), `BH1750` (Christopher Laws), `Adafruit AHTX0`,
   `OneWire`, `DallasTemperature`.
   Bağlantı: INA226, BH1750 ve AHT20 aynı I2C hattına (SDA → GPIO21, SCL → GPIO22, 3V3, GND);
   DS18B20 veri ucu GPIO4'e, 4,7 kΩ ile 3V3'e. Panel akımı INA226'nın IN+ → IN- yolundan geçer.
3. `esp32/solar_cihaz/config.example.h` dosyasını aynı klasöre **`config.h`** adıyla
   kopyalayıp düzenleyin:
   - `WIFI_SSID`, `WIFI_SIFRE`
   - `FIREBASE_PROJE_ID`: 1. adımdaki proje ID
   - `CIHAZ_ID`: ör. `SOLAR-0001`
   - `CIHAZ_ANAHTARI`: rastgele, en az 16 karakter. Üretmek için:
     ```powershell
     [guid]::NewGuid().ToString("N")
     ```
   - `ESLESTIRME_KODU`: en az 6 karakter, ör. `482915`
   - `PANEL_ADI`, `PANEL_ENLEM`, `PANEL_BOYLAM`
   - `PANEL_GUCU_W`: panel etiket gücü, ör. 12 V × 0,15 A ≈ `1.8`. "Üretim durdu"
     uyarısı ve beklenen üretim buna göre ölçeklenir.
   - Kullanmadığınız sensörleri `0` yapın. Akım/gerilim (`SENSOR_INA226` veya kendi
     okuma kodunuz) zorunludur.
   `config.h` `.gitignore`'dadır; GitHub'a gönderilmez.
4. `esp32/solar_cihaz/solar_cihaz.ino`'yu açın, kart olarak **ESP32 Dev Module** seçip
   yükleyin. **Seri Monitör** (115200) açıkken her ölçüm aralığının sonunda
   `[http] 200 {"kabul":1,...,"yeniCihaz":true}` görmelisiniz. İlk yanıtta
   `yeniCihaz: true` cihazın kaydolduğunu gösterir.

Kendi sensör okuma kodunuz varsa `ornekAl()` fonksiyonunu ona göre değiştirmeniz
yeterlidir; gönderim, tamponlama ve yeniden deneme kısmı aynı kalır.

### Gönderilen veri

```http
POST /olcumGonder
X-Cihaz-Id: SOLAR-0001
Authorization: Bearer <CIHAZ_ANAHTARI>
Content-Type: application/json

{"olcumler":[{"akim":2.1,"gerilim":18.4,"guc":38.6,"isinim":640,"panel_sicaklik":41.2,
  "ortam_sicaklik":27.5,"ortam_nem":38,"zaman":1764750000}],
 "eslestirmeKodu":"482915","ad":"Çatı Paneli","enlem":39.92,"boylam":32.85,"aralikDk":10,
 "kapasiteW":1.8}
```

`akim` ve `gerilim` zorunlu; `zaman` Unix saniyesi (UTC) ve son 7 gün içinde olmalı,
yoksa sunucu kendi saatini kullanır. Tek istekte en fazla 200 ölçüm gönderilebilir.

Elle denemek için (PowerShell):

```powershell
$h = @{ "X-Cihaz-Id" = "SOLAR-0001"; "Authorization" = "Bearer ANAHTAR" }
```

```powershell
Invoke-RestMethod -Method Post -Uri "https://europe-west1-PROJE_ID.cloudfunctions.net/olcumGonder" -Headers $h -ContentType "application/json" -Body '{"akim":1.5,"gerilim":18,"eslestirmeKodu":"482915"}'
```

## 5. Uygulamada hesap açın

1. `flutter run` (veya APK'yı kurun).
2. Giriş ekranında **"Hesabınız yok mu? Cihaz ID ile kayıt olun"**.
3. Kullanıcı adı, şifre, `CIHAZ_ID` ve `ESLESTIRME_KODU` girin. Cihaz en az bir kez
   veri göndermiş olmalıdır; yoksa "cihaz bulunamadı" hatası alırsınız.
4. Sonraki girişlerde yalnızca kullanıcı adı + şifre yeterlidir. Başka bir ESP32
   eklemek için: **Ayarlar > Hesap ve Oturum > Cihaz Ekle**.

## Sorun giderme

| Belirti | Sebep / çözüm |
| --- | --- |
| Seri monitörde `[http] 401` | `CIHAZ_ANAHTARI`, cihazın ilk kaydındakinden farklı. Firestore'da `cihazlar/<ID>` belgesini silip cihazı yeniden başlatın (cihaz yeniden kaydolur). |
| `[http] 403` | İlk kayıtta eşleştirme kodu eksik veya 6 karakterden kısa. |
| `[http] -1` / bağlantı hatası | WiFi veya DNS; cihaz veriyi tamponda tutar ve 30 sn'den 15 dk'ya kadar artan aralıklarla yeniden dener. |
| Uygulamada "Çok fazla hatalı deneme" | 10 yanlış eşleştirme kodu: cihaz 1 saat kilitli. |
| Saat 1970 görünüyor | NTP'ye ulaşılamadı; sunucu kendi saatini kullanır, veri kaybolmaz. |
| "Bağlantı kesildi" bildirimi | 30 dakikadır cihazdan veri gelmedi. |

## Güvenlik notları

- Cihaz anahtarı ve eşleştirme kodu Firestore'da yalnızca SHA-256 özeti olarak tutulur;
  `cihazlar` koleksiyonu istemcilere tamamen kapalıdır.
- Bir cihaz ID'si **ilk veri gönderen** tarafından sahiplenilir. Cihazı ilk kez
  çalıştırmadan önce ID'yi başkalarıyla paylaşmayın.
- Varsayılan ESP32 kodu sunucu sertifikasını doğrulamaz (`setInsecure`). Bağlantı
  şifrelidir ama aynı ağdaki biri araya girerse anahtarı görebilir. Daha güvenli
  kullanım için `config.h`'de `KOK_SERTIFIKA_KULLAN`'ı açın (açıklama dosyada).
