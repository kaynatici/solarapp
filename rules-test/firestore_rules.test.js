const { describe, it, before, after, beforeEach } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('fs');
const path = require('path');
const {
  initializeTestEnvironment,
  assertFails,
  assertSucceeds,
} = require('@firebase/rules-unit-testing');

const PROJECT_ID = 'gunesproje2';

describe('Firestore Güvenlik Kuralları Testleri', () => {
  let testEnv;

  before(async () => {
    const rules = fs.readFileSync(path.resolve(__dirname, '../firestore.rules'), 'utf8');
    testEnv = await initializeTestEnvironment({
      projectId: PROJECT_ID,
      firestore: {
        rules: rules,
        host: '127.0.0.1',
        port: 8080,
      },
    });
  });

  after(async () => {
    if (testEnv) {
      await testEnv.cleanup();
    }
  });

  beforeEach(async () => {
    if (testEnv) {
      await testEnv.clearFirestore();
    }
  });

  describe('1. sensorVerisi ve bildirimler Koleksiyonu Okuma Yetkileri', () => {
    it('Giriş yapmamış misafir kullanıcı sensorVerisi veya bildirimler okuyamaz', async () => {
      const unauthedDb = testEnv.unauthenticatedContext().firestore();
      await assertFails(unauthedDb.collection('sensorVerisi').doc('olcumler').get());
      await assertFails(unauthedDb.collection('bildirimler').doc('bildirim1').get());
    });

    it('Giriş yapmış ancak yetkili olmayan (yetkili == false veya tanımsız) kullanıcı okuyamaz', async () => {
      await testEnv.withSecurityRulesDisabled(async (adminContext) => {
        const adminDb = adminContext.firestore();
        await adminDb.collection('kullanicilar').doc('user_yetkisiz').set({
          email: 'yetkisiz@test.com',
          yetkili: false,
        });
      });

      const userDb = testEnv.authenticatedContext('user_yetkisiz').firestore();
      await assertFails(userDb.collection('sensorVerisi').doc('olcumler').get());
      await assertFails(userDb.collection('bildirimler').doc('bildirim1').get());
    });

    it('Giriş yapmış VE yetkili == true olan kullanıcı sensorVerisi ve bildirimler okuyabilir', async () => {
      await testEnv.withSecurityRulesDisabled(async (adminContext) => {
        const adminDb = adminContext.firestore();
        await adminDb.collection('kullanicilar').doc('user_yetkili').set({
          email: 'yetkili@test.com',
          yetkili: true,
        });
        await adminDb.collection('sensorVerisi').doc('olcumler').collection('dakikalik').doc('doc1').set({
          guc: 1000,
        });
        await adminDb.collection('bildirimler').doc('bildirim1').set({
          baslik: 'Uyarı',
          okundu: false,
        });
      });

      const userDb = testEnv.authenticatedContext('user_yetkili').firestore();
      await assertSucceeds(userDb.collection('sensorVerisi').doc('olcumler').collection('dakikalik').doc('doc1').get());
      await assertSucceeds(userDb.collection('bildirimler').doc('bildirim1').get());
    });
  });

  describe('2. bildirimler Güncelleme Kuralı', () => {
    it('Yetkili kullanıcı SADECE okundu: true yapabilir', async () => {
      await testEnv.withSecurityRulesDisabled(async (adminContext) => {
        const adminDb = adminContext.firestore();
        await adminDb.collection('kullanicilar').doc('user_yetkili').set({ yetkili: true });
        await adminDb.collection('bildirimler').doc('bildirim1').set({
          baslik: 'Güneş Paneli Uyarısı',
          mesaj: 'Güç düşüşü',
          okundu: false,
        });
      });

      const userDb = testEnv.authenticatedContext('user_yetkili').firestore();

      // Başarılı: Yalnızca okundu: true yapma
      await assertSucceeds(
        userDb.collection('bildirimler').doc('bildirim1').update({ okundu: true })
      );

      // Başarısız: okundu: false yapmaya çalışma
      await assertFails(
        userDb.collection('bildirimler').doc('bildirim1').update({ okundu: false })
      );

      // Başarısız: Başka bir alanı (mesaj) değiştirmeye çalışma
      await assertFails(
        userDb.collection('bildirimler').doc('bildirim1').update({ okundu: true, mesaj: 'Hacked' })
      );
    });

    it('Yetkisiz kullanıcı bildirimleri güncelleyemez', async () => {
      await testEnv.withSecurityRulesDisabled(async (adminContext) => {
        const adminDb = adminContext.firestore();
        await adminDb.collection('kullanicilar').doc('user_yetkisiz').set({ yetkili: false });
        await adminDb.collection('bildirimler').doc('bildirim1').set({ okundu: false });
      });

      const userDb = testEnv.authenticatedContext('user_yetkisiz').firestore();
      await assertFails(
        userDb.collection('bildirimler').doc('bildirim1').update({ okundu: true })
      );
    });
  });

  describe('3. kullanicilar/{userId} Güvenlik ve Kendini Yetkilendirme Engeli', () => {
    it('Kullanıcı ilk kayıtta fcmToken, email, sonGuncelleme ile kendi belgesini oluşturabilir', async () => {
      const userDb = testEnv.authenticatedContext('user_new').firestore();
      await assertSucceeds(
        userDb.collection('kullanicilar').doc('user_new').set({
          fcmToken: 'token_abc_123',
          email: 'user_new@test.com',
          sonGuncelleme: new Date(),
        })
      );
    });

    it('AuthGate senaryosu: Belge yokken yetkisiz kullanıcı {email, olusturmaTarihi} ile create edebilir, {yetkili: true} ile edemez', async () => {
      const userDb = testEnv.authenticatedContext('user_pending').firestore();

      // Başarılı: Belge yokken email ve olusturmaTarihi ile create edebilmeli
      await assertSucceeds(
        userDb.collection('kullanicilar').doc('user_pending').set({
          email: 'pending@test.com',
          olusturmaTarihi: new Date(),
        })
      );

      // Başarısız: Yeni kullanıcı create ederken yetkili: true gönderirse kural engellemeli
      const hackerDb = testEnv.authenticatedContext('user_new_hacker').firestore();
      await assertFails(
        hackerDb.collection('kullanicilar').doc('user_new_hacker').set({
          email: 'hacker@test.com',
          olusturmaTarihi: new Date(),
          yetkili: true,
        })
      );
    });

    it('Kullanıcı oluşturma (create) sırasında yetkili alanını GÖNDEREMEZ (kendini yetkilendiremez)', async () => {
      const userDb = testEnv.authenticatedContext('user_hacker').firestore();
      await assertFails(
        userDb.collection('kullanicilar').doc('user_hacker').set({
          fcmToken: 'token_hacker',
          yetkili: true,
        })
      );
      await assertFails(
        userDb.collection('kullanicilar').doc('user_hacker').set({
          fcmToken: 'token_hacker',
          yetkili: false,
        })
      );
    });

    it('cihazlar koleksiyonu (anahtar özetleri) istemciye tamamen kapalıdır', async () => {
      await testEnv.withSecurityRulesDisabled(async (adminContext) => {
        await adminContext.firestore().collection('cihazlar').doc('SOLAR-1').set({ anahtarHash: 'x', panelId: 'SOLAR-1' });
        await adminContext.firestore().collection('kullanicilar').doc('sahip').set({ yetkili: true });
      });
      const db = testEnv.authenticatedContext('sahip').firestore();
      await assertFails(db.collection('cihazlar').doc('SOLAR-1').get());
      await assertFails(db.collection('cihazlar').doc('SOLAR-2').set({ anahtarHash: 'y' }));
      await assertFails(testEnv.unauthenticatedContext().firestore().collection('cihazlar').doc('SOLAR-1').get());
    });

    it('Günlük özetleri yalnızca panel üyeleri okuyabilir, kimse yazamaz', async () => {
      await testEnv.withSecurityRulesDisabled(async (adminContext) => {
        const adminDb = adminContext.firestore();
        await adminDb.collection('paneller').doc('panel_ozet').set({ ad: 'Ö', uyeUidler: ['uye'] });
        await adminDb.collection('paneller').doc('panel_ozet').collection('gunluk').doc('2025-01-01').set({ enerjiKwh: 1 });
        await adminDb.collection('sensorVerisi').doc('olcumler').collection('gunluk').doc('2025-01-01').set({ enerjiKwh: 1 });
        await adminDb.collection('kullanicilar').doc('uye').set({ yetkili: true });
      });
      const uye = testEnv.authenticatedContext('uye').firestore();
      const yabanci = testEnv.authenticatedContext('yabanci').firestore();
      const ozet = (db) => db.collection('paneller').doc('panel_ozet').collection('gunluk').doc('2025-01-01');

      await assertSucceeds(ozet(uye).get());
      await assertFails(ozet(yabanci).get());
      await assertFails(ozet(uye).set({ enerjiKwh: 999 }));
      // Eski yol: yetkili kullanıcı okuyabilir, yazamaz
      await assertSucceeds(uye.collection('sensorVerisi').doc('olcumler').collection('gunluk').doc('2025-01-01').get());
      await assertFails(uye.collection('sensorVerisi').doc('olcumler').collection('gunluk').doc('2025-01-01').set({ x: 1 }));
    });

    it('Kullanıcı fcmTokenlar listesine token ekleyip çıkarabilir, başkasının listesine dokunamaz (çoklu cihaz akışı)', async () => {
      const { arrayUnion, arrayRemove, deleteField } = require('firebase/firestore');
      await testEnv.withSecurityRulesDisabled(async (adminContext) => {
        const adminDb = adminContext.firestore();
        await adminDb.collection('kullanicilar').doc('user_cihaz').set({
          email: 'cihaz@test.com',
          yetkili: true,
          fcmToken: 'token_eski',
        });
        await adminDb.collection('kullanicilar').doc('user_baska').set({ yetkili: true });
      });

      const userDb = testEnv.authenticatedContext('user_cihaz').firestore();
      const ref = userDb.collection('kullanicilar').doc('user_cihaz');

      // Giriş: saveFcmToken akışı
      await assertSucceeds(ref.set({
        fcmTokenlar: arrayUnion('telefon_token'),
        email: 'cihaz@test.com',
        sonGuncelleme: new Date(),
      }, { merge: true }));

      // Çıkış: removeFcmToken akışı
      await assertSucceeds(ref.update({
        fcmTokenlar: arrayRemove('telefon_token'),
        fcmToken: deleteField(),
      }));

      // Başka kullanıcının token listesine yazamaz
      await assertFails(userDb.collection('kullanicilar').doc('user_baska').set({
        fcmTokenlar: arrayUnion('saldirgan_token'),
      }, { merge: true }));
    });

    it('Yetkili kullanıcı set(merge) ile fcmToken, email, sonGuncelleme alanlarını mevcut belgesine yazabilir (gerçek uygulama akışı)', async () => {
      await testEnv.withSecurityRulesDisabled(async (adminContext) => {
        const adminDb = adminContext.firestore();
        await adminDb.collection('kullanicilar').doc('user_yetkili').set({
          email: 'yetkili@test.com',
          yetkili: true,
          fcmToken: 'token_eski',
        });
      });

      const userDb = testEnv.authenticatedContext('user_yetkili').firestore();

      // Uygulamanın _saveTokenToFirestore akışı: set(..., { merge: true })
      await assertSucceeds(
        userDb.collection('kullanicilar').doc('user_yetkili').set({
          fcmToken: 'token_yeni_456',
          email: 'yetkili@test.com',
          sonGuncelleme: new Date(),
        }, { merge: true })
      );

      // Ancak yetkili alanını değiştirmeye çalışırsa reddedilmeli
      await assertFails(
        userDb.collection('kullanicilar').doc('user_yetkili').set({
          yetkili: false,
        }, { merge: true })
      );
    });

    it('Yetkisiz kullanıcı kendi belgesine fcmToken yazabilir ama sensorVerisi ve bildirimler okuyamaz', async () => {
      await testEnv.withSecurityRulesDisabled(async (adminContext) => {
        const adminDb = adminContext.firestore();
        await adminDb.collection('kullanicilar').doc('user_yetkisiz').set({
          email: 'yetkisiz@test.com',
          yetkili: false,
        });
        await adminDb.collection('sensorVerisi').doc('olcumler').collection('dakikalik').doc('doc1').set({
          guc: 800,
        });
        await adminDb.collection('bildirimler').doc('bildirim1').set({
          baslik: 'Uyarı',
          okundu: false,
        });
      });

      const userDb = testEnv.authenticatedContext('user_yetkisiz').firestore();

      // Kendi belgesine fcmToken yazabilmeli:
      await assertSucceeds(
        userDb.collection('kullanicilar').doc('user_yetkisiz').set({
          fcmToken: 'token_yetkisiz_abc',
          sonGuncelleme: new Date(),
        }, { merge: true })
      );

      // Ancak sensorVerisi ve bildirimler okuyamamalı:
      await assertFails(
        userDb.collection('sensorVerisi').doc('olcumler').collection('dakikalik').doc('doc1').get()
      );
      await assertFails(
        userDb.collection('bildirimler').doc('bildirim1').get()
      );
    });

    it('Kullanıcı kendi kullanicilar belgesini SİLEMEZ (allow delete: if false)', async () => {
      await testEnv.withSecurityRulesDisabled(async (adminContext) => {
        const adminDb = adminContext.firestore();
        await adminDb.collection('kullanicilar').doc('user_del').set({
          email: 'del@test.com',
          yetkili: false,
        });
      });

      const userDb = testEnv.authenticatedContext('user_del').firestore();
      await assertFails(
        userDb.collection('kullanicilar').doc('user_del').delete()
      );
    });

    it('Bir kullanıcı başka bir kullanıcının belgesini okuyamaz ve yazamaz/silemez', async () => {
      await testEnv.withSecurityRulesDisabled(async (adminContext) => {
        const adminDb = adminContext.firestore();
        await adminDb.collection('kullanicilar').doc('user_a').set({ email: 'a@test.com', yetkili: false });
        await adminDb.collection('kullanicilar').doc('user_b').set({ email: 'b@test.com', yetkili: true });
      });

      const userADb = testEnv.authenticatedContext('user_a').firestore();

      // user_a, user_b'nin belgesini OKUYAMAZ
      await assertFails(
        userADb.collection('kullanicilar').doc('user_b').get()
      );

      // user_a, user_b'nin belgesini GÜNCELLEYEMEZ
      await assertFails(
        userADb.collection('kullanicilar').doc('user_b').update({ fcmToken: 'hack_token' })
      );

      // user_a, user_b'nin belgesini SET EDEMEZ
      await assertFails(
        userADb.collection('kullanicilar').doc('user_b').set({ fcmToken: 'hack_token' }, { merge: true })
      );

      // user_a, user_b'nin belgesini SİLEMEZ
      await assertFails(
        userADb.collection('kullanicilar').doc('user_b').delete()
      );
    });
  });

  describe('4. paneller/{panelId} Çoklu Panel Güvenlik Kuralları', () => {
    beforeEach(async () => {
      // Test panellerini admin ortamında oluştur
      await testEnv.withSecurityRulesDisabled(async (adminContext) => {
        const adminDb = adminContext.firestore();

        // panel_1: user_uye ve user_AB üye
        await adminDb.collection('paneller').doc('panel_1').set({
          ad: 'Çatı Paneli 1',
          enlem: 37.58,
          boylam: 36.93,
          birimFiyat: 2.75,
          olcumAraligiDk: 10,
          uyeUidler: ['user_uye', 'user_AB'],
          olusturmaTarihi: new Date(),
          eskiYol: false,
        });

        // panel_1 alt koleksiyon belgeleri
        await adminDb.collection('paneller').doc('panel_1').collection('dakikalik').doc('d1').set({
          guc: 1500,
          zaman_damgasi: new Date(),
        });
        await adminDb.collection('paneller').doc('panel_1').collection('saatlik').doc('s1').set({
          enerji_kwh: 3.5,
          zaman_damgasi: new Date(),
        });
        await adminDb.collection('paneller').doc('panel_1').collection('bildirimler').doc('b1').set({
          baslik: 'Panel Uyarısı',
          okundu: false,
        });

        // panel_2: user_B ve user_AB üye
        await adminDb.collection('paneller').doc('panel_2').set({
          ad: 'Arazi Paneli 2',
          enlem: 37.60,
          boylam: 36.95,
          birimFiyat: 2.75,
          olcumAraligiDk: 10,
          uyeUidler: ['user_B', 'user_AB'],
          olusturmaTarihi: new Date(),
          eskiYol: false,
        });
      });
    });

    it('Üye kendi panelini okur; üye olmayan okuyamaz; giriş yapmamış okuyamaz', async () => {
      const uyeDb = testEnv.authenticatedContext('user_uye').firestore();
      const yabanciDb = testEnv.authenticatedContext('user_yabanci').firestore();
      const misafirDb = testEnv.unauthenticatedContext().firestore();

      // Üye kendi panelini okuyabilir
      await assertSucceeds(
        uyeDb.collection('paneller').doc('panel_1').get()
      );

      // Üye olmayan kullanıcı okuyamaz
      await assertFails(
        yabanciDb.collection('paneller').doc('panel_1').get()
      );

      // Giriş yapmamış misafir kullanıcı okuyamaz
      await assertFails(
        misafirDb.collection('paneller').doc('panel_1').get()
      );
    });

    it('Üye, array-contains sorgusuyla yalnızca kendi panellerini listeler; filtresiz liste sorgusu reddedilir', async () => {
      const uyeDb = testEnv.authenticatedContext('user_uye').firestore();

      // Başarılı: Kendi UID'si ile array-contains LİSTE sorgusu kurallardan geçer
      await assertSucceeds(
        uyeDb.collection('paneller').where('uyeUidler', 'array-contains', 'user_uye').get()
      );

      // Başarısız: Filtresiz tüm panelleri listeleme girişimi reddedilir
      await assertFails(
        uyeDb.collection('paneller').get()
      );

      // Başarısız: Başka bir kullanıcının UID'si ile listeleme girişimi reddedilir
      await assertFails(
        uyeDb.collection('paneller').where('uyeUidler', 'array-contains', 'user_yabanci').get()
      );
    });

    it('Üye olmayan başka panelin dakikalik/saatlik/bildirimler belgelerini okuyamaz', async () => {
      const uyeDb = testEnv.authenticatedContext('user_uye').firestore();
      const yabanciDb = testEnv.authenticatedContext('user_yabanci').firestore();
      const misafirDb = testEnv.unauthenticatedContext().firestore();

      // Üye alt koleksiyon belgelerini okuyabilir
      await assertSucceeds(
        uyeDb.collection('paneller').doc('panel_1').collection('dakikalik').doc('d1').get()
      );
      await assertSucceeds(
        uyeDb.collection('paneller').doc('panel_1').collection('saatlik').doc('s1').get()
      );
      await assertSucceeds(
        uyeDb.collection('paneller').doc('panel_1').collection('bildirimler').doc('b1').get()
      );

      // Üye olmayan alt koleksiyon belgelerini OKUYAMAZ
      await assertFails(
        yabanciDb.collection('paneller').doc('panel_1').collection('dakikalik').doc('d1').get()
      );
      await assertFails(
        yabanciDb.collection('paneller').doc('panel_1').collection('saatlik').doc('s1').get()
      );
      await assertFails(
        yabanciDb.collection('paneller').doc('panel_1').collection('bildirimler').doc('b1').get()
      );

      // Giriş yapmamış kullanıcı OKUYAMAZ
      await assertFails(
        misafirDb.collection('paneller').doc('panel_1').collection('dakikalik').doc('d1').get()
      );
    });

    it('Kullanıcı panel belgesini create/update/delete edemez (uyeUidler\'e kendini ekleyemez)', async () => {
      const userDb = testEnv.authenticatedContext('user_yabanci').firestore();

      // Panel oluşturamaz
      await assertFails(
        userDb.collection('paneller').doc('panel_yeni').set({
          ad: 'Yetkisiz Panel',
          uyeUidler: ['user_yabanci'],
        })
      );

      // Mevcut panelin uyeUidler listesine kendini ekleyemez / güncelleyemez
      await assertFails(
        userDb.collection('paneller').doc('panel_1').update({
          uyeUidler: ['user_uye', 'user_AB', 'user_yabanci'],
        })
      );

      // Paneli silemez
      await assertFails(
        userDb.collection('paneller').doc('panel_1').delete()
      );
    });

    it('Üye bildirimde yalnızca okundu:true yazabilir', async () => {
      const uyeDb = testEnv.authenticatedContext('user_uye').firestore();
      const yabanciDb = testEnv.authenticatedContext('user_yabanci').firestore();

      // Başarılı: Üye bildirimi okundu: true yapabilir
      await assertSucceeds(
        uyeDb.collection('paneller').doc('panel_1').collection('bildirimler').doc('b1').update({
          okundu: true,
        })
      );

      // Başarısız: okundu: false yapmaya çalışırsa reddedilir
      await assertFails(
        uyeDb.collection('paneller').doc('panel_1').collection('bildirimler').doc('b1').update({
          okundu: false,
        })
      );

      // Başarısız: Başka bir alanı (ör. baslik) değiştirmeye çalışırsa reddedilir
      await assertFails(
        uyeDb.collection('paneller').doc('panel_1').collection('bildirimler').doc('b1').update({
          okundu: true,
          baslik: 'Hacked',
        })
      );

      // Başarısız: Üye olmayan bildirim güncelleyemez
      await assertFails(
        yabanciDb.collection('paneller').doc('panel_1').collection('bildirimler').doc('b1').update({
          okundu: true,
        })
      );

      // Başarısız: İstemci yeni bildirim oluşturamaz veya silemez
      await assertFails(
        uyeDb.collection('paneller').doc('panel_1').collection('bildirimler').doc('b2').set({
          baslik: 'İstemci Bildirimi',
        })
      );
      await assertFails(
        uyeDb.collection('paneller').doc('panel_1').collection('bildirimler').doc('b1').delete()
      );
    });

    it('İki panelli kullanıcı ikisini de okur, A panelinin üyesi B\'yi okuyamaz', async () => {
      const userABDb = testEnv.authenticatedContext('user_AB').firestore();
      const userUyeDb = testEnv.authenticatedContext('user_uye').firestore();
      const userBDb = testEnv.authenticatedContext('user_B').firestore();

      // İki panelli kullanıcı (user_AB) hem panel_1 hem panel_2 okuyabilir
      await assertSucceeds(userABDb.collection('paneller').doc('panel_1').get());
      await assertSucceeds(userABDb.collection('paneller').doc('panel_2').get());

      // panel_1 üyesi olan user_uye panel_1'i okur, panel_2'yi OKUYAMAZ
      await assertSucceeds(userUyeDb.collection('paneller').doc('panel_1').get());
      await assertFails(userUyeDb.collection('paneller').doc('panel_2').get());

      // panel_2 üyesi olan user_B panel_2'yi okur, panel_1'i OKUYAMAZ
      await assertSucceeds(userBDb.collection('paneller').doc('panel_2').get());
      await assertFails(userBDb.collection('paneller').doc('panel_1').get());
    });
  });
});
