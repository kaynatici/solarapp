# Solar Panel Takip

Güneş paneli sahalarından gelen ölçümleri (akım, gerilim, güç, ışınım, sıcaklık, nem)
canlı izleyen; geçmiş verileri, dönemsel enerji/gelir raporlarını ve uyarıları gösteren
Flutter + Firebase uygulaması.

## Mimari

```
ESP32 (sensörler) ──HTTPS──► Cloud Function olcumGonder ──► Firestore ──► Flutter uygulaması
                              (cihaz anahtarı doğrulanır,       │
                               ölçümler doğrulanır, uyarılar)   └──► Cloud Functions ──► FCM push
```

- **Cihaz**: `esp32/solar_cihaz/` sensörleri okur, 10 dakikalık ortalamayı gönderir;
  internet yokken bellekte biriktirir. İlk isteğinde kendini kaydeder.
- **Kullanıcı**: uygulamada *Kayıt ol* ekranında kullanıcı adı, şifre, **cihaz ID** ve
  **eşleştirme kodu** ile hesap açar; sonra kullanıcı adı + şifre ile girer.
  Başka cihazlar *Ayarlar > Cihaz Ekle* ile bağlanır. Yönetici onayı gerekmez.

Kurulum adımları: **[docs/KURULUM.md](docs/KURULUM.md)**.

| Klasör | İçerik |
| --- | --- |
| `lib/models/` | Veri modelleri (`SolarData`, `Panel`), sabitler, gün doğumu/batımı hesapları |
| `lib/services/` | Firestore erişimi (`SolarRepository`, `PanelRepository`), canlı seri, rapor, dışa aktarma, FCM |
| `lib/screens/` | Giriş, yetki kontrolü (`AuthGate`), ana panel ve sekmeleri |
| `lib/widgets/` | Tekrar kullanılan kartlar ve grafik bileşenleri |
| `lib/utils/` | Grafik, önbellek ve enerji hesaplama yardımcıları |
| `functions/` | Cloud Functions: ölçüm alma (`olcumGonder`), kayıt (`kayitOl`, `cihazEkle`), veri kesintisi kontrolü, push bildirimi, günlük özetler |
| `esp32/solar_cihaz/` | ESP32 Arduino kodu (`config.example.h` -> `config.h`) |
| `firestore.rules` | Güvenlik kuralları; testleri `rules-test/` altında |
| `test/` | Birim ve widget testleri (`test/fixtures/` örnek ölçümler) |

### Firestore veri modeli

```
cihazlar/{cihazId}                 anahtarHash, eslestirmeKoduHash, panelId (yalnızca sunucu erişir)
kullanicilar/{uid}                 kullaniciAdi, email, fcmTokenlar[], yetkili (sunucu yazar)
paneller/{panelId}                 ad, enlem, boylam, birimFiyat, olcumAraligiDk, uyeUidler[],
                                   cihazId, kapasiteW, sonOlcum, sonOlcumMs, uyariDurumu, esikler
  ├─ dakikalik/{doc}               ham ölçümler (zaman_damgasi, akim, gerilim, isinim, ...)
  ├─ saatlik/{doc}                 saatlik enerji özeti (enerji_kwh)
  └─ bildirimler/{doc}             uyarılar (okundu)
sensorVerisi/olcumler/...          eski tek-panel yolu (eskiYol: true paneller için)
```

Kullanıcılar `kayitOl` / `cihazEkle` fonksiyonlarıyla panelin `uyeUidler` listesine eklenir;
istemci bu alanları doğrudan yazamaz. Hatalı eşleştirme kodu 10 denemeden sonra cihazı
1 saat kilitler. Firebase Auth e-posta istediği için kullanıcı adı `<ad>@solarapp.local`
biçiminde saklanır.

Sunucunun ürettiği uyarılar: `uretim_durdu` (ışınım ≥ 200 W/m² iken güç, panel gücüne göre beklenenin %10'undan az),
`gerilim_dusuk` / `gerilim_yuksek` (panelde `esikler.gerilimMin/Max` tanımlıysa) ve
`baglanti` (30 dakikadır veri gelmiyorsa; 15 dakikada bir kontrol edilir).

## Geliştirme

Gereksinimler: Flutter (stable), Node.js 22, pnpm, Java 21 (Firestore emülatörü için), `firebase-tools`.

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

Cloud Functions testleri (birim + Firestore/Auth emülatörüyle uçtan uca kayıt akışı):

```bash
cd functions && npm install && npm test && cd ..
firebase emulators:exec --only firestore,auth --project demo-solar "cd functions && npm run test:emulator"
```

Her push ve pull request'te GitHub Actions bu adımları otomatik çalıştırır (`.github/workflows/ci.yml`).

### Bildirimler

Bir uyarı `paneller/{panelId}/bildirimler` altına (eski yapıda kökteki `bildirimler`
koleksiyonuna) eklendiğinde Cloud Function, push bildirimini **yalnızca o panelin
yetkili üyelerinin** cihazlarına gönderir. Her cihaz girişte token'ını
`kullanicilar/{uid}.fcmTokenlar` listesine ekler, çıkışta siler; geçersizleşen
token'lar gönderim sırasında otomatik temizlenir.

```bash
cd functions && npm test               # birim testleri
firebase deploy --only functions       # dağıtım (Blaze planı gerekir)
```

### Raporlar ve günlük özetler

`gunlukOzetleriGuncelle` Cloud Function'ı 6 saatte bir her panelin tamamlanmış
günleri için `paneller/{panelId}/gunluk/{YYYY-MM-DD}` özet belgesi yazar
(`enerjiKwh`, `blokGucToplami`, `blokSayisi`, `kayitSayisi`). İlk dağıtımdan sonra
geçmiş, her çalıştırmada 60 gün olmak üzere geriye doğru kendiliğinden doldurulur.

Uygulama raporları önce bu özetlerden, özeti olmayan günleri (bugün, henüz
doldurulmamış geçmiş) ham ölçümlerden hesaplar; sonuç tamamen ham veriyle yapılan
hesapla aynıdır. Yıllık rapor ~52.000 yerine en fazla ~366 belge okur.

### Beklenen üretim ve verim

`saatlikOzetle` her saat başından 5 dk sonra bir önceki saati `paneller/{id}/saatlik/{YYYY-MM-DD_HH}`
belgesine özetler (`ortGuc`, `ortIsinim`, `ortPanelSic`, `enerji_kwh`) ve beklenen güçle karşılaştırır:

```
G_etkin   = ışınım × (1 − 0,004 · (panel sıcaklığı − 25))
beklenen  = a · (G_etkin / 1000) ^ b
```

`a` ve `b` donanımdan bağımsız olarak panelin ilk ≥ 20 güneşli saatinden (son 14 gün, ışınım ≥ 150 W/m²)
log-log regresyonla **bir kez** öğrenilir ve sabit kalır; böylece yavaş gelişen kirlenme gizlenmez.
`b` sensör birimi/yeri ve yük tipinden (ör. sabit direnç) kaynaklanan doğrusal olmayan ilişkiyi karşılar.
Art arda 3 güneşli saat boyunca oran %70'in altında kalırsa "Verim düşük" (`toz_pisleme`) bildirimi
gider. Panel temizlendikten veya donanım değiştikten sonra uygulamadaki verim kartından
(`kalibrasyonuSifirla`) kalibrasyon yeniden başlatılır.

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
