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
});
