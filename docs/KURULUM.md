# Kurulum: kendi Firebase projeniz + ESP32 (ücretsiz Spark planı)

Bu rehber uygulamayı **size ait** Firebase projesine (ör. `solar-6422e`) bağlar ve
ESP32'yi çalıştırır. **Kart veya ödeme gerekmez**: sunucu kodu (Cloud Functions)
yoktur, ESP32 ölçümleri doğrudan Firestore'a yazar, güvenliği `firestore.rules` sağlar.
Komutlar Windows **PowerShell** içindir. Eski projedeki (`gunesproje2`) veriler taşınmaz.

## 1. Firebase projesi

1. <https://console.firebase.google.com> > projeniz (ör. `solar-6422e`).
2. **Build > Firestore Database**: veritabanı **europe-west1** konumunda, "Production mode".
3. **Build > Authentication > Get started > Sign-in method > Email/Password** > **Enable** > Save.
   Hem kullanıcılar (`ad@solarapp.local`) hem cihazlar (`cihaz-<id>@solarapp.local`)
   bu yöntemle giriş yapar.
4. **Proje ayarları (dişli) > Genel**: **Proje kimliği** ve **Web API anahtarı**'nı not edin
   (Web API anahtarı görünmüyorsa 2. adımdan sonra görünür).

## 2. Uygulamayı projeye bağlayın

Proje klasöründe (`solar_app`):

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
flutterfire configure --project=solar-6422e
```

Platform sorusunda kullandıklarınızı (android, web...) seçin. Bu komut
`lib/firebase_options.dart`, `android/app/google-services.json` ve `firebase.json`
içindeki proje bilgilerini günceller.

```powershell
firebase use solar-6422e
```

## 3. Güvenlik kurallarını yükleyin

```powershell
firebase deploy --only "firestore:rules,firestore:indexes"
```

Bu, Spark planında çalışır. Kurallar yüklenmeden ESP32 de uygulama da veri yazamaz.

## 4. ESP32'yi hazırlayın

`esp32/solar_cihaz/` bir **örnektir**; kendi donanımınıza göre uyarlayın. Önemli olan
aşağıdaki [veri protokolü](#cihaz-veri-protokolü)dür.

1. Arduino IDE'ye **esp32 by Espressif Systems** kartını ve kullandığınız sensör
   kütüphanelerini kurun (`solar_cihaz.ino` başındaki listede).
2. `config.example.h`'yi aynı klasöre **`config.h`** adıyla kopyalayıp düzenleyin:
   - `WIFI_SSID`, `WIFI_SIFRE`
   - `FIREBASE_PROJE_ID` (ör. `solar-6422e`) ve `FIREBASE_API_KEY` (1. adım, 4. madde)
   - `CIHAZ_ID`: ör. `SOLAR-0001` (harf, rakam, `-`, `_`)
   - `CIHAZ_ANAHTARI`: rastgele, en az 16 karakter; cihaz hesabının şifresidir:
     ```powershell
     [guid]::NewGuid().ToString("N")
     ```
   - `ESLESTIRME_KODU`: 8-64 karakter. Uygulamada kayıt olurken girilir; bilen herkes
     panele bağlanabilir.
   - `PANEL_ADI`, `PANEL_ENLEM`, `PANEL_BOYLAM`, `PANEL_GUCU_W` (ör. 12 V × 0,15 A ≈ `1.8`)
   `config.h` `.gitignore`'dadır; GitHub'a gönderilmez.
3. Yükleyip **Seri Monitör**'ü (115200) açın. İlk ölçüm aralığının sonunda:
   ```
   [auth] cihaz hesabı oluşturuldu
   [kayit] hazır. Uygulamada Cihaz ID: SOLAR-0001, ...
   [firestore] 200 (1 ölçüm)
   ```
   Sonraki açılışlarda `[auth] giriş yapıldı` görünür.

## 5. Uygulamada hesap açın

1. `flutter run` (veya APK'yı kurun).
2. Giriş ekranında **"Hesabınız yok mu? Cihaz ID ile kayıt olun"**.
3. Kullanıcı adı, şifre, `CIHAZ_ID` ve `ESLESTIRME_KODU` girin. Cihaz en az bir kez
   bağlanmış olmalıdır.
4. Sonraki girişlerde kullanıcı adı + şifre yeterlidir. Başka bir ESP32 eklemek için:
   **Ayarlar > Hesap ve Oturum > Cihaz Ekle**.

## Cihaz veri protokolü

Kendi cihaz kodunuzu yazıyorsanız (ESP32, Raspberry Pi, ...) yalnızca şunlar gerekir.
Tüm istekler HTTPS + JSON'dur.

### 1. Giriş (Firebase Auth REST)

```http
POST https://identitytoolkit.googleapis.com/v1/accounts:signInWithPassword?key=<WEB_API_KEY>
{"email":"cihaz-solar-0001@solarapp.local","password":"<CIHAZ_ANAHTARI>","returnSecureToken":true}
```

- E-posta: `cihaz-` + cihaz ID'sinin **küçük harfli** hâli + `@solarapp.local`.
- Hesap yoksa (`EMAIL_NOT_FOUND` / `INVALID_LOGIN_CREDENTIALS`) aynı gövdeyle
  `accounts:signUp` çağrılır. `EMAIL_EXISTS` dönerse ID başka bir anahtarla alınmıştır.
- Yanıttaki `idToken` 1 saat geçerlidir; sonraki isteklerde
  `Authorization: Bearer <idToken>` başlığı kullanılır. Süresi dolunca (HTTP 401) yeniden giriş yapılır.

### 2. Kayıt (her açılışta bir kez)

Yazmalar `POST https://firestore.googleapis.com/v1/projects/<PROJE>/databases/(default)/documents:commit`
ile `{"writes":[...]}` gövdesinde gönderilir (ya hepsi ya hiçbiri uygulanır).

| Belge | Alanlar | Kural |
| --- | --- | --- |
| `cihazlar/{ID}` | `eslestirmeKodu` (8-64 karakter), `olusturma` | Yalnızca cihaz okur/yazar |
| `paneller/{ID}` (yoksa) | `ad`, `cihazId` (= ID), `enlem`, `boylam`, `kapasiteW`, `olcumAraligiDk`, `uyeUidler: []`, `olusturmaTarihi` | Cihaz oluşturur; üye ve rol eklenemez. İlk katılan kullanıcı sahip olur, sonrakiler onun onayını bekler |
| `paneller/{ID}` (varsa) | yalnızca `kapasiteW`, `olcumAraligiDk`, `sonOlcum`, `sonOlcumMs` (+ `ad`, `enlem`, `boylam`) güncellenebilir | |

### 3. Ölçüm

`paneller/{ID}/dakikalik/{rastgele}` belgesi, `currentDocument: {exists: false}` ile:

| Alan | Tür | Aralık |
| --- | --- | --- |
| `akim` | sayı (A), zorunlu | −100 … 100 |
| `gerilim` | sayı (V), zorunlu | 0 … 1000 |
| `guc` | sayı (W), zorunlu | −100000 … 100000 |
| `isinim` | sayı (W/m²) | 0 … 2000 |
| `panel_sicaklik` | sayı (°C) | −50 … 120 |
| `ortam_sicaklik` | sayı (°C) | −50 … 70 |
| `ortam_nem` | sayı (%) | 0 … 100 |
| `zaman_damgasi` | timestamp (UTC), zorunlu | son 7 gün ile şimdi + 5 dk arası |

Başka alan kabul edilmez. Cihazın saati yoksa `zaman_damgasi` yerine
`updateTransforms: [{"fieldPath":"zaman_damgasi","setToServerValue":"REQUEST_TIME"}]`
kullanılır. Aynı istekte panelin `sonOlcum` (sunucu saati) ve `sonOlcumMs` alanları
güncellenir. Örnek bir ölçüm yazması:

```json
{"update":{"name":"projects/solar-6422e/databases/(default)/documents/paneller/SOLAR-0001/dakikalik/1764750000-3fa2c1d0",
  "fields":{"akim":{"doubleValue":0.12},"gerilim":{"doubleValue":11.9},"guc":{"doubleValue":1.43},
            "isinim":{"doubleValue":650},"panel_sicaklik":{"doubleValue":41.5},
            "zaman_damgasi":{"timestampValue":"2025-12-03T08:20:00Z"}}},
 "currentDocument":{"exists":false}}
```

Bekletilen ölçümler, ait oldukları gün bittikten sonra en geç 48 saat içinde gönderilmelidir;
uygulama günlük özeti bu süre sonunda kesinleştirir.

Kurallar reddederse HTTP 403 döner: değerlerden biri aralık dışında veya panel kaydı eksiktir.

## Sorun giderme

| Belirti | Sebep / çözüm |
| --- | --- |
| `[auth] ... CONFIGURATION_NOT_FOUND` / `OPERATION_NOT_ALLOWED` | Authentication'da Email/Password etkin değil (1. adım). |
| `[auth] API key not valid` | `FIREBASE_API_KEY` yanlış. |
| `CIHAZ_ANAHTARI yanlış` | Bu ID ilk kez başka bir anahtarla kaydedilmiş. Firebase konsolu > Authentication'da `cihaz-<id>@solarapp.local` kullanıcısını silip cihazı yeniden başlatın. |
| `[firestore] 403` | Kurallar yüklenmemiş (3. adım) veya değerler aralık dışında. |
| `-1` / bağlantı hatası | WiFi veya DNS; cihaz veriyi tamponda tutar ve 30 sn'den 15 dk'ya kadar artan aralıklarla yeniden dener. |
| Uygulamada "Cihaz ID veya eşleştirme kodu hatalı" | ID/kod yanlış ya da cihaz henüz hiç bağlanmamış. |
| Saat 1970 görünüyor | NTP'ye ulaşılamadı; Firestore sunucu saati kullanılır, veri kaybolmaz. |

## Spark planında olmayanlar

- **Uygulama kapalıyken push bildirimi** gönderilemez (sunucu kodu gerektirir). Uyarılar
  (verim düşük, veri gecikmesi) uygulama açıldığında gösterilir.
- Saatlik/günlük özetleri ve kalibrasyonu uygulama hesaplayıp kaydeder; bu yüzden
  uygulama haftada en az bir kez açılmalıdır (en fazla 7 gün geriye özet çıkarılır;
  raporlar her durumda ham veriden doğru hesaplanır).

## Donanım olmadan deneme

`tools/test_cihazi.ps1`, ESP32 ile aynı protokolle `TEST-0001` adlı sahte bir cihaz
oluşturur ve son 4 günün **örnek** (gerçek olmayan) ölçümlerini yazar:

```powershell
powershell -ExecutionPolicy Bypass -File tools\test_cihazi.ps1
```

Ardından uygulamada Cihaz ID `TEST-0001`, eşleştirme kodu `Test-Kodu-2468` ile kayıt
olun. Verim uyarısını görmek için `-Kirli` ekleyin.

Canlı grafiği denemek için, Ctrl+C'ye basılana kadar her 10 saniyede bir ölçüm gönderen
canlı mod (`-Gun 0` geçmişi yeniden yazmaz):

```powershell
powershell -ExecutionPolicy Bypass -File tools\test_cihazi.ps1 -Gun 0 -Canli
```

Gerçek cihazda grafiğin daha akıcı olması için `config.h`'de `OLCUM_ARALIGI_DK` 1 yapılabilir
(günde ~2.900 yazma, ücretsiz kotanın içinde). Proje ID ve API anahtarı
`lib/firebase_options.dart`'tan okunur; API anahtarı reddedilirse konsoldaki Web API
anahtarını `-ApiKey AIza...` ile verin.

Gerçek cihaza geçince test verisini silin: Firestore'da `paneller/TEST-0001` (alt
koleksiyonlarıyla) ve `cihazlar/TEST-0001`, Authentication'da
`cihaz-test-0001@solarapp.local` kullanıcısı.
- Ücretsiz kota: günde 50.000 okuma, 20.000 yazma. Varsayılan 10 dakikalık ölçümle tek
  cihaz günde ~300 yazma yapar (1 dakikalıkta ~2.900).

Daha önceki Cloud Functions sürümü git geçmişindedir (`main`, `e704810`); Blaze planına
geçerseniz geri getirilebilir.

## Güvenlik notları

- Eşleştirme kodu `cihazlar/{ID}` belgesinde düz metin durur ama bu belgeyi **yalnızca
  cihazın kendisi** okuyabilir; kullanıcıların girdiği kod kurallar içinde karşılaştırılır.
- Bir cihaz ID'si **ilk kez bağlanan** tarafından sahiplenilir. Cihazı ilk kez
  çalıştırmadan önce ID'yi paylaşmayın.
- "cihaz-" ile başlayan kullanıcı adları uygulamada yasaktır.
- Varsayılan ESP32 kodu sunucu sertifikasını doğrulamaz (`setInsecure`). Bağlantı
  şifrelidir ama aynı ağdaki biri araya girerse anahtarı görebilir. Daha güvenli
  kullanım için `config.h`'de `KOK_SERTIFIKA_KULLAN`'ı açın.
