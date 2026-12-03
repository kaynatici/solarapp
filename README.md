# Solar Panel Takip

Güneş paneli sahalarından gelen ölçümleri (akım, gerilim, güç, ışınım, sıcaklık, nem)
canlı izleyen; geçmiş verileri, dönemsel enerji/gelir raporlarını ve uyarıları gösteren
Flutter + Firebase uygulaması.

## Mimari

```
Sensör / veri toplayıcı ──► Firestore ──► Flutter uygulaması (Android / iOS / Web / Masaüstü)
                               │
                               └──► Cloud Functions ──► FCM push bildirimleri
```

| Klasör | İçerik |
| --- | --- |
| `lib/models/` | Veri modelleri (`SolarData`, `Panel`), sabitler, gün doğumu/batımı hesapları |
| `lib/services/` | Firestore erişimi (`SolarRepository`, `PanelRepository`), canlı seri, rapor, dışa aktarma, FCM |
| `lib/screens/` | Giriş, yetki kontrolü (`AuthGate`), ana panel ve sekmeleri |
| `lib/widgets/` | Tekrar kullanılan kartlar ve grafik bileşenleri |
| `lib/utils/` | Grafik, önbellek ve enerji hesaplama yardımcıları |
| `functions/` | Cloud Functions (yeni uyarıda push bildirimi) |
| `firestore.rules` | Güvenlik kuralları; testleri `rules-test/` altında |
| `test/` | Birim ve widget testleri (`test/fixtures/` örnek ölçümler) |

### Firestore veri modeli

```
kullanicilar/{uid}                 email, fcmToken, yetkili (yalnızca yönetici yazar)
paneller/{panelId}                 ad, enlem, boylam, birimFiyat, olcumAraligiDk, uyeUidler[]
  ├─ dakikalik/{doc}               ham ölçümler (zaman_damgasi, akim, gerilim, isinim, ...)
  ├─ saatlik/{doc}                 saatlik enerji özeti (enerji_kwh)
  └─ bildirimler/{doc}             uyarılar (okundu)
sensorVerisi/olcumler/...          eski tek-panel yolu (eskiYol: true paneller için)
```

Bir kullanıcının uygulamayı kullanabilmesi için yöneticinin `kullanicilar/{uid}.yetkili = true`
yapması ve kullanıcıyı en az bir panelin `uyeUidler` listesine eklemesi gerekir.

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

Her push ve pull request'te GitHub Actions bu üç adımı otomatik çalıştırır (`.github/workflows/ci.yml`).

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

### Saat dilimi

Gün doğumu/batımı ve "veri gecikti / gece modu" kararları panel sahasının yerel saatine
(`kPanelUtcOffset`, Türkiye için UTC+3) göre verilir; telefonun saat diliminden bağımsızdır.

## Güvenlik notları

- Gerçek veri dökümleri, `.env` dosyaları, keystore'lar ve `node_modules` repoya eklenmez
  (bkz. `.gitignore`).
- `lib/firebase_options.dart` ve `google-services.json` içindeki Firebase API anahtarları
  istemci tarafında herkese açık olacak şekilde tasarlanmıştır; erişim güvenliği
  `firestore.rules` ile sağlanır.
