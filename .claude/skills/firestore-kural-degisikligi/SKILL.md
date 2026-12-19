---
name: firestore-kural-degisikligi
description: firestore.rules dosyası değiştirildiğinde ya da değiştirilmesi gerektiğinde kullan (yetki, rol, üyelik veya veri doğrulama kuralı eklemek, kaldırmak, düzeltmek). Değişikliği kapsayan testi rules-test/firestore_rules.test.js'e ekletir, kural testlerini emülatörde çalıştırır, README'deki rol tablosunun kurallar ve UI yetki kontrolleriyle (PanelRole.canEdit vb.) uyumunu denetler. Asla firebase deploy çalıştırılmaz.
---

# Firestore kural değişikliği

Bu projede sunucu kodu yok; yetki ve veri doğrulamayı yalnızca `firestore.rules` sağlar. Bu yüzden kuraldaki her değişiklik test edilmeli, README ve UI ile uyumlu olmalı. Aşağıdaki adımları sırayla uygula, hiçbirini atlama.

## 1. Değişikliği anla

- `git diff firestore.rules` ile neyin değiştiğini gör (değişikliği henüz yapmadıysan önce yap).
- Hangi koleksiyonu/yolu, hangi işlemi (`read`, `create`, `update`, `delete`) ve hangi rolü (`sahip`, `yonetici`, `izleyici`, onay bekleyen üye, cihaz hesabı `cihaz-<id>@solarapp.local`, yabancı kullanıcı) etkilediğini not et.

## 2. Testi ekle: `rules-test/firestore_rules.test.js`

- Önce dosyadaki mevcut yardımcıları ve test düzenini oku; aynı yapıyı ve Türkçe test adlarını kullan.
- Değişiklik için **hem izin verilen hem reddedilen** durumu test et (`assertSucceeds` / `assertFails`). Örneğin yeni bir yetki yöneticiye verildiyse: yönetici başarılı, izleyici ve üye olmayan kullanıcı başarısız.
- Rol sınırlarını, alan doğrulamasını (izin verilmeyen alan, yanlış tip) ve başkasının verisine erişimi ayrıca dene.
- Kural kaldırıldıysa, artık izin verilmemesi gereken işlemin `assertFails` ile reddedildiğini test et; eski testleri buna göre güncelle.

## 3. Testleri emülatörde çalıştır

Java ve `firebase-tools` gerekir. Proje `demo-solar` emülatör projesidir, gerçek projeye dokunmaz:

```bash
cd rules-test && pnpm install && cd ..
firebase emulators:exec --only firestore --project demo-solar "cd rules-test && node --test firestore_rules.test.js"
```

- Tüm testler geçene kadar devam etme. Başarısız test varsa kuralı ya da testi düzelt ve yeniden çalıştır.
- Emülatör çalışmıyorsa (Java yok, port dolu vb.) bunu kullanıcıya açıkça bildir; testleri geçti diye raporlama.
- `--project` olarak asla `solar-6422e` verme.

## 4. Rol tablosu, kurallar ve UI uyumunu denetle

Üç kaynak aynı şeyi söylemeli:

1. **README.md** içindeki "Roller" tablosu (Sahip / Yönetici / İzleyici satırları).
2. **firestore.rules** içindeki rol kontrolleri (`paneller/{id}.roller`, üyelik ve onay kuralları).
3. **UI yetki kontrolleri**: `lib/models/panel.dart` içindeki `PanelRole` (`canEdit`, `maxReportMonths` vb.) ve bunların kullanıldığı yerler. Kullanımları bul:

   ```
   Grep: "canEdit|maxReportMonths|PanelRole\." (lib/)
   ```

Kontrol et:
- Kuralın izin verdiği her işlem için UI düğmesi/ekranı doğru role açık mı? Kuralın reddettiği işlem UI'da o role gizli ya da devre dışı mı?
- README tablosu yeni durumu doğru gösteriyor mu? Değilse tabloyu güncelle.
- Yeni bir yetki türü eklendiyse `PanelRole` içine karşılık gelen getter (ör. `canX`) eklenmeli ve UI onu kullanmalı.
- UI veya README'de değişiklik yaptıysan `flutter analyze --no-fatal-infos` ve ilgili `flutter test` dosyalarını çalıştır.

Uyumsuzluk bulursan düzelt ya da düzeltemiyorsan kullanıcıya hangi dosyada ne olduğunu listele.

## 5. Asla deploy etme

- `firebase deploy` (hiçbir `--only` biçimi dahil), Firebase MCP `firebase_deploy` aracı veya gerçek `solar-6422e` projesine yazan başka bir komut **çalıştırılmaz**, kullanıcı istese bile bu skill kapsamında çalıştırma; deploy kararını ve komutu kullanıcıya bırak.
- İşin sonunda kullanıcıya şunu raporla: neyin değiştiği, eklenen testler, test sonucu (geçen/kalan sayısı), README/UI uyum durumu ve deploy'un kendisi tarafından yapılması gerektiği.
