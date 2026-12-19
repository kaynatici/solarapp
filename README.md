# Solar Panel Takip

Güneş paneli sahalarından gelen ölçümleri (akım, gerilim, güç, ışınım, sıcaklık, nem)
canlı izleyen; geçmiş verileri, dönemsel enerji/gelir raporlarını ve uyarıları gösteren
Flutter + Firebase uygulaması.

## Mimari

Firebase'in ücretsiz **Spark** planıyla çalışır; sunucu kodu yoktur.

```
ESP32 ──Auth REST (cihaz hesabı)──► Firestore ◄── Flutter uygulaması
      ──Firestore REST (ölçüm)───►     ▲          (kayıt/eşleştirme, saatlik ve günlük özet,
                                       │           kalibrasyon, verim uyarısı)
                              firestore.rules: tüm yetki ve veri doğrulaması
```

- **Cihaz**: `esp32/solar_cihaz/` (örnek) `cihaz-<id>@solarapp.local` hesabıyla giriş
  yapar, ilk açılışta `cihazlar/{id}` (eşleştirme kodu) ve `paneller/{id}` belgelerini
  oluşturur, ölçümleri `paneller/{id}/dakikalik` altına yazar; internet yokken bellekte
  biriktirir. Protokol: [docs/KURULUM.md](docs/KURULUM.md#cihaz-veri-protokolü).
- **Kullanıcı**: uygulamada *Kayıt ol* ekranında kullanıcı adı, şifre, **cihaz ID** ve
  **eşleştirme kodu** ile hesap açar; sonra kullanıcı adı + şifre ile girer.
  Başka cihazlar *Ayarlar > Cihaz Ekle* ile bağlanır. Yönetici onayı gerekmez.

Kurulum adımları: **[docs/KURULUM.md](docs/KURULUM.md)**.

| Klasör | İçerik |
| --- | --- |
| `lib/models/` | Veri modelleri (`SolarData`, `Panel`), beklenen üretim modeli, sabitler |
| `lib/services/` | Firestore erişimi, kayıt/eşleştirme (`AuthService`), verim (`PerformanceService`), rapor, dışa aktarma |
| `lib/screens/` | Giriş/kayıt, yetki kontrolü (`AuthGate`), ana panel ve sekmeleri |
| `lib/widgets/` | Tekrar kullanılan kartlar ve grafik bileşenleri |
| `lib/utils/` | Grafik, önbellek ve enerji hesaplama yardımcıları |
| `esp32/solar_cihaz/` | Örnek ESP32 Arduino kodu (`config.example.h` -> `config.h`) |
| `firestore.rules` | Güvenlik kuralları; testleri `rules-test/` altında |
| `test/` | Birim ve widget testleri (`test/fixtures/` örnek ölçümler) |

### Firestore veri modeli

```
cihazlar/{cihazId}                 eslestirmeKodu, olusturma (yalnızca cihazın kendisi okur)
kullanicilar/{uid}                 kullaniciAdi, email, fcmTokenlar[]
paneller/{panelId = cihazId}       ad, enlem, boylam, birimFiyat, olcumAraligiDk, uyeUidler[],
                                   roller {uid: sahip|yonetici|izleyici},
                                   cihazId, kapasiteW, sonOlcum, sonOlcumMs,
                                   kalibrasyon {a, b, n, r2}, kalibrasyonBaslangicMs
  ├─ uyelikler/{uid}               kod, ad (üyelik kanıtı / onay bekleyen istek)
  ├─ dakikalik/{doc}               ham ölçümler (cihaz yazar)
  ├─ saatlik/{YYYY-MM-DDTHH}       saatlik özet (uygulama yazar)
  ├─ gunluk/{YYYY-MM-DD}           günlük enerji özeti (uygulama yazar)
  └─ bildirimler/{doc}             uyarılar (cihaz oluşturabilir, sahip/yönetici okundu işaretler)
sensorVerisi/olcumler/...          eski tek-panel yolu (eskiYol: true paneller için, salt okunur)
```

**Eşleştirme**: kullanıcı doğru kodla `paneller/{id}/uyelikler/{uid}` = `{kod, ad}` belgesini
oluşturur. Kurallar, kodun `cihazlar/{id}.eslestirmeKodu` ile aynı olduğunu doğrular; kullanıcı
cihazın kodunu hiçbir zaman okuyamaz. Panelin hiç üyesi yoksa kullanıcı aynı batch'te **sahip** olur.
Panelin sahibi varsa belge bir istektir: sahip onaylayana kadar hiçbir veri görülemez. Kod yanlışsa
yeni açılan hesap silinir.

**Roller** (kurallar ve uygulama birlikte uygular):

| | Sahip | Yönetici | İzleyici |
| --- | --- | --- | --- |
| Canlı veri, geçmiş, kazanç | ✓ | ✓ | ✓ |
| Excel ve PDF indirme | ✓ | ✓ | ✓ |
| Ekranda rapor hesaplama* | ✓ | ✓ | ✓ |
| Birim fiyat, kalibrasyon, özetleri yazma | ✓ | ✓ | – |
| İstek onaylama, rol verme, kullanıcı çıkarma | ✓ | – | – |

\* İzleyicinin hesapladığı günler `gunluk/` özeti olarak kaydedilmez; özeti olmayan günler
her seferinde ham ölçümlerden hesaplanır. Okuma kotasını (Spark: günde 50.000) korumak için
izleyici en fazla `kIzleyiciMaxRaporAy` (3) takvim aylık rapor hesaplar (Aylık, Mevsimlik;
yıllık yok). Özeti olmayan 3 aylık bir rapor ölçüm aralığına bağlı olarak en kötü durumda
≈ 92 gün × günlük ölçüm sayısı kadar okur: 10 dakikada (cihaz varsayılanı) ≈ 13.250,
1 dakikada (`OLCUM_ARALIGI_DK 1`) ≈ 132.500 okuma. Sınır kotayı yalnızca 10 dakikalık ölçümde
ve tek bir hesap için korur: sonuç önbelleğe alınmaz, izleyici özet de yazmadığından her
"Raporu Hesapla" aynı okumaları baştan yapar. Örneğin aynı 3 aylık rapor gün içinde 4 kez
hesaplanırsa (≈ 53.000) ya da 3 hesap ve bir Excel (15.000) yapılırsa projenin tüm kullanıcıları
için ortak olan günlük kota biter. Sahip veya yönetici aynı dönemi bir kez hesaplayıp özetleri
kaydettiğinde izleyicinin raporları da yalnızca birkaç belge okur. Excel okuması tüm rollerde
`kMaxExcelRecords` (15.000 kayıt) ile zaten sınırlıdır; izleyicinin Excel aralığı da
tutarlılık için 3 aya çekilir (10 dakikalık ölçümde bu aralık kayıt sınırına sığar, dosya
eksik kalmaz). Sınırlar yalnızca arayüzdedir (izleyici veriyi
okumaya yetkilidir). `roller` alanı olmayan eski panellerde ilk üye sahip, diğerleri izleyicidir.

## Geliştirme

Gereksinimler: Flutter (stable), Node.js 22, pnpm, Java 25 (Firestore emülatörü için), `firebase-tools`.

```bash
flutter pub get
flutter run
```

### Testler

```bash
flutter analyze
flutter test
```

Firestore güvenlik kuralı testleri (emülatör gerektirir):

```bash
cd rules-test && pnpm install && cd ..
firebase emulators:exec --only firestore --project demo-solar "cd rules-test && node --test firestore_rules.test.js"
```

ESP32 örneği, emülatöre karşı bilgisayarda da çalıştırılarak denenmiştir
(Auth + Firestore emülatörü; hesap açma, kayıt ve ölçüm yazma).

Her push ve pull request'te GitHub Actions bu adımları otomatik çalıştırır (`.github/workflows/ci.yml`).

### Bildirimler

Spark planında sunucu kodu olmadığı için uygulama kapalıyken push bildirimi gönderilemez.
Cihaz kodunuzun oluşturduğu uyarılar (`paneller/{id}/bildirimler`) ve verim uyarısı uygulama
açıkken gösterilir. FCM token kaydı ileride Blaze planına geçilirse diye korunmuştur.

### Raporlar ve günlük özetler

Raporlar önce `paneller/{panelId}/gunluk/{YYYY-MM-DD}` özetlerinden, özeti olmayan
günleri ham ölçümlerden hesaplar. Ham veriden hesaplanan **tamamlanmış** günler
(gün bittikten 48 saat sonra; cihazda bekleyen ölçümler gelsin diye) uygulama tarafından özet olarak kaydedilir; böylece aynı
rapor ikinci kez yalnızca birkaç belge okur. Sonuç tamamen ham veriyle yapılan hesapla aynıdır.

### Beklenen üretim ve verim

Uygulama tamamlanmış saatleri ham ölçümlerden `paneller/{id}/saatlik/{YYYY-MM-DDTHH}`
belgelerine özetler (`ortGuc`, `ortIsinim`, `ortPanelSic`, `enerji_kwh`; en fazla 7 gün
geriye) ve beklenen güçle karşılaştırır (`lib/models/expected_production.dart`):

```
G_etkin   = ışınım × (1 − 0,004 · (panel sıcaklığı − 25))
beklenen  = a · (G_etkin / 1000) ^ b
```

`a` ve `b` donanımdan bağımsız olarak panelin ilk ≥ 20 güneşli saatinden (son 14 gün, ışınım ≥ 150 W/m²)
log-log regresyonla **bir kez** öğrenilir ve panel belgesine yazılır; böylece yavaş gelişen
kirlenme gizlenmez. `b` sensör birimi/yeri ve yük tipinden (ör. sabit direnç) kaynaklanan
doğrusal olmayan ilişkiyi karşılar. Art arda 3 tamamlanmış güneşli saat boyunca oran
%70'in altında kalırsa verim kartında "Verim düşük" uyarısı çıkar. Panel temizlendikten
veya donanım değiştikten sonra verim kartından kalibrasyon yeniden başlatılır.

Makine öğrenimi karşılaştırması `kaynatici/solar_ml` reposundadır (Aşama C1): ESP32 girdileriyle
eğitilen LightGBM, basit fiziksel modelden anlamlı biçimde iyi olmadığı için uygulamada fiziksel model kullanılır.

### Saat dilimi

Gün doğumu/batımı ve "veri gecikti / gece modu" kararları panel sahasının yerel saatine
(`kPanelUtcOffset`, Türkiye için UTC+3) göre verilir; telefonun saat diliminden bağımsızdır.

## Güvenlik notları

- Gerçek veri dökümleri, `.env` dosyaları, keystore'lar ve `node_modules` repoya eklenmez
  (bkz. `.gitignore`).
- `lib/firebase_options.dart` ve `google-services.json` içindeki Firebase API anahtarları
  istemci tarafında herkese açık olacak şekilde tasarlanmıştır; erişim güvenliği
  `firestore.rules` ile sağlanır.
