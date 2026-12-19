/**
 * Spark planı güvenlik kuralları testleri (Firestore emülatörü, port 8080):
 *   firebase emulators:exec --only firestore "cd rules-test && npm test"
 */
const { describe, it, before, after, beforeEach } = require('node:test');
const fs = require('fs');
const path = require('path');
const {
  initializeTestEnvironment,
  assertFails,
  assertSucceeds,
} = require('@firebase/rules-unit-testing');
const {
  doc, getDoc, setDoc, updateDoc, addDoc, collection, writeBatch, getDocs, query, where,
  arrayUnion, serverTimestamp, Timestamp, deleteDoc, documentId, orderBy, limit,
} = require('firebase/firestore');

const PROJECT_ID = 'demo-solar';
const CIHAZ = 'SOLAR-AB12';
const KOD = 'Kod-48291537';

const cihazAuth = (id = CIHAZ) => ({ email: `cihaz-${id.toLowerCase()}@solarapp.local` });

describe('Firestore güvenlik kuralları (Spark)', () => {
  let env;

  before(async () => {
    env = await initializeTestEnvironment({
      projectId: PROJECT_ID,
      firestore: {
        rules: fs.readFileSync(path.resolve(__dirname, '../firestore.rules'), 'utf8'),
        host: '127.0.0.1',
        port: 8080,
      },
    });
  });

  after(async () => env && env.cleanup());
  beforeEach(async () => env.clearFirestore());

  const cihazDb = (id = CIHAZ) => env.authenticatedContext(`cihaz-uid-${id}`, cihazAuth(id)).firestore();
  const kullaniciDb = (uid) => env.authenticatedContext(uid, { email: `${uid}@solarapp.local` }).firestore();
  const misafirDb = () => env.unauthenticatedContext().firestore();

  const yeniPanel = (extra = {}) => ({
    ad: 'Çatı', enlem: 39.9, boylam: 32.8, olcumAraligiDk: 1, kapasiteW: 1.8,
    uyeUidler: [], cihazId: CIHAZ, olusturmaTarihi: serverTimestamp(), ...extra,
  });

  async function cihazKur() {
    const db = cihazDb();
    const b = writeBatch(db);
    b.set(doc(db, 'cihazlar', CIHAZ), { eslestirmeKodu: KOD, olusturma: serverTimestamp() });
    b.set(doc(db, 'paneller', CIHAZ), yeniPanel());
    await assertSucceeds(b.commit());
  }

  function katil(uid, kod = KOD, panelId = CIHAZ) {
    const db = kullaniciDb(uid);
    const b = writeBatch(db);
    b.set(doc(db, `paneller/${panelId}/uyelikler/${uid}`), { kod, zaman: serverTimestamp() });
    b.update(doc(db, 'paneller', panelId), { uyeUidler: [uid], roller: { [uid]: 'sahip' } });
    return b.commit();
  }

  // Sahibi olan panele katılma isteği
  const istek = (uid, extra = {}) =>
    setDoc(doc(kullaniciDb(uid), `paneller/${CIHAZ}/uyelikler/${uid}`), { kod: KOD, zaman: serverTimestamp(), ...extra });

  const panelRef = (uid) => doc(kullaniciDb(uid), 'paneller', CIHAZ);

  // u1 sahip, u2 yönetici, u3 izleyici
  async function ekipKur() {
    await cihazKur();
    await katil('u1');
    await istek('u2');
    await istek('u3');
    await assertSucceeds(updateDoc(panelRef('u1'), { uyeUidler: ['u1', 'u2'], roller: { u1: 'sahip', u2: 'yonetici' } }));
    await assertSucceeds(updateDoc(panelRef('u1'), {
      uyeUidler: ['u1', 'u2', 'u3'], roller: { u1: 'sahip', u2: 'yonetici', u3: 'izleyici' },
    }));
  }

  const olcum = (extra = {}) => ({
    akim: 0.12, gerilim: 11.8, guc: 1.4, isinim: 650, panel_sicaklik: 41,
    ortam_sicaklik: 27, ortam_nem: 45, zaman_damgasi: serverTimestamp(), ...extra,
  });

  describe('Cihaz kaydı', () => {
    it('cihaz kendi belgelerini oluşturur ve okur', async () => {
      await cihazKur();
      await assertSucceeds(getDoc(doc(cihazDb(), 'cihazlar', CIHAZ)));
      await assertSucceeds(getDoc(doc(cihazDb(), 'paneller', CIHAZ)));
    });

    it('başka bir cihaz ID için belge oluşturamaz', async () => {
      const db = cihazDb('BASKA-1');
      await assertFails(setDoc(doc(db, 'cihazlar', CIHAZ), { eslestirmeKodu: KOD }));
      await assertFails(setDoc(doc(db, 'paneller', CIHAZ), yeniPanel()));
    });

    it('kısa eşleştirme kodu ve önceden üyeli panel reddedilir', async () => {
      await assertFails(setDoc(doc(cihazDb(), 'cihazlar', CIHAZ), { eslestirmeKodu: '1234' }));
      await assertFails(setDoc(doc(cihazDb(), 'paneller', CIHAZ), yeniPanel({ uyeUidler: ['saldirgan'] })));
      await assertFails(setDoc(doc(cihazDb(), 'paneller', CIHAZ), yeniPanel({ kalibrasyon: { a: 1, b: 1 } })));
    });

    it('kullanıcı ve misafir eşleştirme kodunu okuyamaz', async () => {
      await cihazKur();
      await assertFails(getDoc(doc(kullaniciDb('u1'), 'cihazlar', CIHAZ)));
      await assertFails(getDoc(doc(misafirDb(), 'cihazlar', CIHAZ)));
      await katil('u1');
      await assertFails(getDoc(doc(kullaniciDb('u1'), 'cihazlar', CIHAZ)));
    });

    it('cihaz ID büyük/küçük harf duyarsız eşleşir', async () => {
      const db = env.authenticatedContext('x', { email: 'cihaz-solar-ab12@solarapp.local' }).firestore();
      await assertSucceeds(setDoc(doc(db, 'cihazlar', 'SOLAR-AB12'), { eslestirmeKodu: KOD }));
    });
  });

  describe('Eşleştirme (üyelik)', () => {
    it('doğru kodla katılan kullanıcı paneli ve ölçümleri okur', async () => {
      await cihazKur();
      await assertSucceeds(katil('u1'));
      const p = await assertSucceeds(getDoc(doc(kullaniciDb('u1'), 'paneller', CIHAZ)));
      if (JSON.stringify(p.data().uyeUidler) !== '["u1"]') throw new Error('uyeUidler yanlış');
      await assertSucceeds(getDocs(collection(kullaniciDb('u1'), `paneller/${CIHAZ}/dakikalik`)));
      await assertSucceeds(getDocs(query(collection(kullaniciDb('u1'), 'paneller'),
        where('uyeUidler', 'array-contains', 'u1'))));
    });

    it('yanlış kodla katılamaz, paneli okuyamaz', async () => {
      await cihazKur();
      await assertFails(katil('u1', 'yanlis-kod-123'));
      await assertFails(getDoc(doc(kullaniciDb('u1'), 'paneller', CIHAZ)));
      await assertFails(getDocs(collection(kullaniciDb('u1'), `paneller/${CIHAZ}/dakikalik`)));
    });

    it('üyelik belgesi olmadan kendini listeye ekleyemez', async () => {
      await cihazKur();
      await assertFails(updateDoc(doc(kullaniciDb('u1'), 'paneller', CIHAZ), { uyeUidler: arrayUnion('u1') }));
    });

    it('başkasını ekleyemez, başka adına üyelik açamaz', async () => {
      await cihazKur();
      const db = kullaniciDb('u1');
      const b = writeBatch(db);
      b.set(doc(db, `paneller/${CIHAZ}/uyelikler/u1`), { kod: KOD });
      b.update(doc(db, 'paneller', CIHAZ), { uyeUidler: arrayUnion('u1', 'u2') });
      await assertFails(b.commit());
      await assertFails(setDoc(doc(db, `paneller/${CIHAZ}/uyelikler/u2`), { kod: KOD }));
    });

    it('sahibi olan panele katılan onaylanana kadar hiçbir veri göremez', async () => {
      await cihazKur();
      await assertSucceeds(katil('u1'));
      await assertFails(katil('u2'));
      await assertFails(istek('u2', { kod: 'yanlis-kod-123' }));
      await assertSucceeds(istek('u2'));
      await assertFails(getDoc(panelRef('u2')));
      await assertFails(getDocs(collection(kullaniciDb('u2'), `paneller/${CIHAZ}/dakikalik`)));
      await assertFails(updateDoc(panelRef('u2'), { uyeUidler: arrayUnion('u2') }));
      await assertFails(updateDoc(panelRef('u2'), { uyeUidler: ['u1', 'u2'], roller: { u1: 'sahip', u2: 'sahip' } }));
      // Onaydan sonra görür
      await assertSucceeds(updateDoc(panelRef('u1'), { uyeUidler: ['u1', 'u2'], roller: { u1: 'sahip', u2: 'izleyici' } }));
      await assertSucceeds(getDoc(panelRef('u2')));
      await assertSucceeds(getDocs(collection(kullaniciDb('u2'), `paneller/${CIHAZ}/dakikalik`)));
    });

    it('ilk üye kendini yalnızca sahip olarak ekleyebilir', async () => {
      await cihazKur();
      const dene = (veri) => {
        const db = kullaniciDb('u1');
        const b = writeBatch(db);
        b.set(doc(db, `paneller/${CIHAZ}/uyelikler/u1`), { kod: KOD });
        b.update(doc(db, 'paneller', CIHAZ), veri);
        return b.commit();
      };
      await assertFails(dene({ uyeUidler: ['u1'], roller: { u1: 'sahip', u9: 'sahip' } }));
      await assertFails(dene({ uyeUidler: ['u1'], roller: { u1: 'sahip' }, birimFiyat: 1 }));
      await assertSucceeds(dene({ uyeUidler: ['u1'], roller: { u1: 'sahip' } }));
    });

    it('istekteki ad yalnızca kendi kullanıcı adı olabilir', async () => {
      await cihazKur();
      await katil('u1');
      await assertFails(istek('u2', { ad: 'u1' }));
      await assertSucceeds(istek('u2', { ad: 'u2' }));
    });

    it('olmayan cihaza katılınamaz', async () => {
      await assertFails(katil('u1', KOD, 'YOK-1'));
    });

    it('misafir katılamaz', async () => {
      await cihazKur();
      const db = misafirDb();
      await assertFails(setDoc(doc(db, `paneller/${CIHAZ}/uyelikler/x`), { kod: KOD }));
    });
  });

  describe('Roller', () => {
    it('istekleri yalnızca sahip görür, reddeder ve onaylar', async () => {
      await ekipKur();
      await istek('u4');
      const yol = `paneller/${CIHAZ}/uyelikler`;
      await assertSucceeds(getDocs(collection(kullaniciDb('u1'), yol)));
      await assertFails(getDocs(collection(kullaniciDb('u2'), yol)));
      await assertFails(getDocs(collection(kullaniciDb('u3'), yol)));
      await assertFails(deleteDoc(doc(kullaniciDb('u2'), `${yol}/u4`)));
      const yeni = { uyeUidler: ['u1', 'u2', 'u3', 'u4'], roller: { u1: 'sahip', u2: 'yonetici', u3: 'izleyici', u4: 'izleyici' } };
      await assertFails(updateDoc(panelRef('u2'), yeni));
      await assertFails(updateDoc(panelRef('u3'), yeni));
      await assertSucceeds(deleteDoc(doc(kullaniciDb('u1'), `${yol}/u4`)));
      // İsteği olmayan kişi eklenemez
      await assertFails(updateDoc(panelRef('u1'), yeni));
    });

    it('rolleri yalnızca sahip değiştirir; kendi sahipliğini bırakamaz', async () => {
      await ekipKur();
      const uyeUidler = ['u1', 'u2', 'u3'];
      await assertFails(updateDoc(panelRef('u2'), { roller: { u1: 'izleyici', u2: 'sahip', u3: 'izleyici' } }));
      await assertFails(updateDoc(panelRef('u3'), { roller: { u1: 'sahip', u2: 'yonetici', u3: 'yonetici' } }));
      await assertFails(updateDoc(panelRef('u1'), { uyeUidler, roller: { u1: 'izleyici', u2: 'sahip', u3: 'izleyici' } }));
      await assertFails(updateDoc(panelRef('u1'), { uyeUidler, roller: { u1: 'sahip', u2: 'kral', u3: 'izleyici' } }));
      await assertFails(updateDoc(panelRef('u1'), { uyeUidler: ['u2', 'u3'], roller: { u2: 'yonetici', u3: 'izleyici' } }));
      await assertSucceeds(updateDoc(panelRef('u1'), { uyeUidler, roller: { u1: 'sahip', u2: 'izleyici', u3: 'yonetici' } }));
    });

    it('sahip üyeyi çıkarır; çıkarılan veri göremez ve kendini geri ekleyemez', async () => {
      await ekipKur();
      const db = kullaniciDb('u1');
      const b = writeBatch(db);
      b.update(doc(db, 'paneller', CIHAZ), { uyeUidler: ['u1', 'u2'], roller: { u1: 'sahip', u2: 'yonetici' } });
      b.delete(doc(db, `paneller/${CIHAZ}/uyelikler/u3`));
      await assertSucceeds(b.commit());
      await assertFails(getDoc(panelRef('u3')));
      await assertFails(updateDoc(panelRef('u3'), { uyeUidler: arrayUnion('u3') }));
      await assertFails(updateDoc(panelRef('u2'), { uyeUidler: ['u1'], roller: { u1: 'sahip' } }));
    });

    it('yönetici ayarları ve özetleri yazar, izleyici yalnızca okur', async () => {
      await ekipKur();
      const ozet = { enerjiKwh: 1, blokGucToplami: 6000, blokSayisi: 72, kayitSayisi: 720, guncelleme: serverTimestamp() };
      const saat = { kayit: 60, ortGuc: 1.2, zaman_damgasi: Timestamp.fromMillis(Date.UTC(2026, 11, 1, 9)) };
      await assertSucceeds(updateDoc(panelRef('u2'), { birimFiyat: 3 }));
      await assertSucceeds(setDoc(doc(kullaniciDb('u2'), `paneller/${CIHAZ}/gunluk/2026-12-01`), ozet));
      await assertSucceeds(setDoc(doc(kullaniciDb('u2'), `paneller/${CIHAZ}/saatlik/2026-12-01T09`), saat));
      await assertSucceeds(getDoc(doc(kullaniciDb('u3'), `paneller/${CIHAZ}/gunluk/2026-12-01`)));
      await assertFails(updateDoc(panelRef('u3'), { birimFiyat: 9 }));
      await assertFails(updateDoc(panelRef('u3'), { kalibrasyon: { a: 1, b: 1 } }));
      await assertFails(setDoc(doc(kullaniciDb('u3'), `paneller/${CIHAZ}/gunluk/2026-12-01`), ozet));
      await assertFails(setDoc(doc(kullaniciDb('u3'), `paneller/${CIHAZ}/saatlik/2026-12-01T09`), saat));
    });

    // Rapor hesaplama arayüzde her role açıktır; kurallar izleyiciye okumayı verir, yazmayı vermez.
    it('izleyici rapor sorgularını çalıştırır ama özet yazamaz; onay bekleyen ve yabancı okuyamaz', async () => {
      await ekipKur();
      await istek('u4');
      const ozet = { enerjiKwh: 1, blokGucToplami: 6000, blokSayisi: 72, kayitSayisi: 720, guncelleme: serverTimestamp() };
      await env.withSecurityRulesDisabled(async (c) => {
        await setDoc(doc(c.firestore(), `paneller/${CIHAZ}/gunluk/2026-12-01`), ozet);
        await setDoc(doc(c.firestore(), `paneller/${CIHAZ}/dakikalik/o1`),
          olcum({ zaman_damgasi: Timestamp.fromMillis(Date.UTC(2026, 11, 2, 9)) }));
      });
      const basla = Timestamp.fromMillis(Date.UTC(2026, 11, 1));
      const bitir = Timestamp.fromMillis(Date.UTC(2026, 11, 31));
      // ReportService ile aynı sorgular: gunluk belge kimliği aralığı, dakikalik zaman aralığı
      const gunlukSorgu = (uid) => getDocs(query(collection(kullaniciDb(uid), `paneller/${CIHAZ}/gunluk`),
        where(documentId(), '>=', '2026-12-01'), where(documentId(), '<=', '2026-12-31')));
      const hamSorgu = (uid) => getDocs(query(collection(kullaniciDb(uid), `paneller/${CIHAZ}/dakikalik`),
        where('zaman_damgasi', '>=', basla), where('zaman_damgasi', '<=', bitir),
        orderBy('zaman_damgasi'), limit(500)));
      const g = await assertSucceeds(gunlukSorgu('u3'));
      const h = await assertSucceeds(hamSorgu('u3'));
      if (g.size !== 1 || h.size !== 1) throw new Error('izleyici rapor verisini eksik okudu');
      await assertSucceeds(getDoc(panelRef('u3')));
      // Hesap sonucu özet olarak kaydedilemez
      await assertFails(setDoc(doc(kullaniciDb('u3'), `paneller/${CIHAZ}/gunluk/2026-12-02`), ozet));
      await assertFails(updateDoc(doc(kullaniciDb('u3'), `paneller/${CIHAZ}/gunluk/2026-12-01`), { enerjiKwh: 2 }));
      // Onay bekleyen ve üye olmayan rapor verisi okuyamaz
      for (const uid of ['u4', 'u9']) {
        await assertFails(gunlukSorgu(uid));
        await assertFails(hamSorgu(uid));
      }
    });

    it('roller alanı olmayan eski panelde ilk üye sahip, diğerleri izleyicidir', async () => {
      await cihazKur();
      await env.withSecurityRulesDisabled((c) =>
        updateDoc(doc(c.firestore(), 'paneller', CIHAZ), { uyeUidler: ['u1', 'u2'] }));
      await assertSucceeds(updateDoc(panelRef('u1'), { birimFiyat: 3 }));
      await assertFails(updateDoc(panelRef('u2'), { birimFiyat: 4 }));
      await assertFails(updateDoc(panelRef('u2'), { roller: { u2: 'sahip' } }));
      await assertSucceeds(updateDoc(panelRef('u1'), { roller: { u1: 'sahip', u2: 'yonetici' } }));
      await assertSucceeds(updateDoc(panelRef('u2'), { birimFiyat: 4 }));
    });
  });

  describe('Panel güncelleme', () => {
    it('üye ad, birim fiyat ve kalibrasyonu değiştirir; uyeUidler/cihazId değiştiremez', async () => {
      await cihazKur();
      await katil('u1');
      const ref = doc(kullaniciDb('u1'), 'paneller', CIHAZ);
      await assertSucceeds(updateDoc(ref, { ad: 'Bahçe', birimFiyat: 2.5 }));
      await assertSucceeds(updateDoc(ref, { kalibrasyon: { a: 1.6, b: 1.1, n: 25, r2: 0.95 }, kalibrasyonBaslangicMs: 1 }));
      await assertFails(updateDoc(ref, { cihazId: 'X' }));
      await assertFails(updateDoc(ref, { sonOlcumMs: 5 }));
      await assertFails(updateDoc(ref, { birimFiyat: -1 }));
    });

    it('üye olmayan güncelleyemez', async () => {
      await cihazKur();
      await assertFails(updateDoc(doc(kullaniciDb('u9'), 'paneller', CIHAZ), { ad: 'X' }));
    });

    it('cihaz son ölçüm zamanını günceller ama üyeleri değiştiremez', async () => {
      await cihazKur();
      const ref = doc(cihazDb(), 'paneller', CIHAZ);
      await assertSucceeds(updateDoc(ref, { sonOlcum: serverTimestamp(), sonOlcumMs: Date.now() }));
      await assertFails(updateDoc(ref, { uyeUidler: ['cihaz'] }));
      await assertFails(updateDoc(ref, { kalibrasyon: { a: 1, b: 1 } }));
    });

    it('panel silinemez', async () => {
      await cihazKur();
      await katil('u1');
      await assertFails(deleteDoc(doc(kullaniciDb('u1'), 'paneller', CIHAZ)));
      await assertFails(deleteDoc(doc(cihazDb(), 'paneller', CIHAZ)));
    });
  });

  describe('Ölçümler (dakikalik)', () => {
    it('cihaz geçerli ölçüm yazar', async () => {
      await cihazKur();
      const col = collection(cihazDb(), `paneller/${CIHAZ}/dakikalik`);
      await assertSucceeds(addDoc(col, olcum()));
      await assertSucceeds(addDoc(col, { akim: 0, gerilim: 0, guc: 0, zaman_damgasi: Timestamp.fromMillis(Date.now() - 3600e3) }));
    });

    it('geçersiz değer, bilinmeyen alan ve zaman reddedilir', async () => {
      await cihazKur();
      const col = collection(cihazDb(), `paneller/${CIHAZ}/dakikalik`);
      await assertFails(addDoc(col, olcum({ gerilim: 5000 })));
      await assertFails(addDoc(col, olcum({ isinim: 'çok' })));
      await assertFails(addDoc(col, olcum({ fazla: 1 })));
      await assertFails(addDoc(col, olcum({ zaman_damgasi: Timestamp.fromMillis(Date.now() + 3600e3) })));
      await assertFails(addDoc(col, olcum({ zaman_damgasi: Timestamp.fromMillis(Date.now() - 8 * 86400e3) })));
      const { guc, ...gucsuz } = olcum();
      await assertFails(addDoc(col, gucsuz));
    });

    it('kullanıcı ve başka cihaz ölçüm yazamaz; ölçüm değiştirilemez', async () => {
      await cihazKur();
      await katil('u1');
      await assertFails(addDoc(collection(kullaniciDb('u1'), `paneller/${CIHAZ}/dakikalik`), olcum()));
      await assertFails(addDoc(collection(cihazDb('BASKA-1'), `paneller/${CIHAZ}/dakikalik`), olcum()));
      await env.withSecurityRulesDisabled((c) => setDoc(doc(c.firestore(), `paneller/${CIHAZ}/dakikalik/o1`), olcum()));
      await assertFails(updateDoc(doc(cihazDb(), `paneller/${CIHAZ}/dakikalik/o1`), { guc: 99 }));
      await assertFails(deleteDoc(doc(kullaniciDb('u1'), `paneller/${CIHAZ}/dakikalik/o1`)));
    });
  });

  describe('Günlük özetler ve bildirimler', () => {
    const ozet = { enerjiKwh: 0.0081, blokGucToplami: 48.6, blokSayisi: 72, kayitSayisi: 720, guncelleme: serverTimestamp() };

    it('üye günlük özet yazar; geçersiz anahtar/biçim reddedilir', async () => {
      await cihazKur();
      await katil('u1');
      const db = kullaniciDb('u1');
      await assertSucceeds(setDoc(doc(db, `paneller/${CIHAZ}/gunluk/2026-12-01`), ozet));
      await assertFails(setDoc(doc(db, `paneller/${CIHAZ}/gunluk/dun`), ozet));
      await assertFails(setDoc(doc(db, `paneller/${CIHAZ}/gunluk/2026-12-02`), { ...ozet, enerjiKwh: -1 }));
      await assertFails(setDoc(doc(kullaniciDb('u9'), `paneller/${CIHAZ}/gunluk/2026-12-01`), ozet));
    });

    it('üye saatlik özet yazar; üye olmayan ve geçersiz kimlik reddedilir', async () => {
      await cihazKur();
      await katil('u1');
      const s = { kayit: 60, ortGuc: 1.2, ortIsinim: 700, ortPanelSic: 40, enerji_kwh: 0.0012, zaman_damgasi: Timestamp.fromMillis(Date.UTC(2026, 11, 1, 9)) };
      await assertSucceeds(setDoc(doc(kullaniciDb('u1'), `paneller/${CIHAZ}/saatlik/2026-12-01T09`), s));
      await assertFails(setDoc(doc(kullaniciDb('u1'), `paneller/${CIHAZ}/saatlik/x`), s));
      await assertFails(setDoc(doc(kullaniciDb('u1'), `paneller/${CIHAZ}/saatlik/2026-12-01T10`), { ...s, beklenenGuc: 9 }));
      await assertFails(setDoc(doc(kullaniciDb('u9'), `paneller/${CIHAZ}/saatlik/2026-12-01T09`), s));
    });

    it('cihaz bildirim oluşturur, üye yalnızca okundu işaretler', async () => {
      await cihazKur();
      await katil('u1');
      const b = { kategori: 'uretim_durdu', tip: 'uyari', baslik: 'Üretim durdu', mesaj: 'x', okundu: false, zaman_damgasi: serverTimestamp() };
      await assertSucceeds(setDoc(doc(cihazDb(), `paneller/${CIHAZ}/bildirimler/b1`), b));
      await assertFails(setDoc(doc(kullaniciDb('u1'), `paneller/${CIHAZ}/bildirimler/b2`), b));
      const ref = doc(kullaniciDb('u1'), `paneller/${CIHAZ}/bildirimler/b1`);
      await assertSucceeds(getDoc(ref));
      await assertSucceeds(updateDoc(ref, { okundu: true }));
      await assertFails(updateDoc(ref, { baslik: 'değişti' }));
      await assertFails(getDoc(doc(kullaniciDb('u9'), `paneller/${CIHAZ}/bildirimler/b1`)));
    });
  });

  describe('Kullanıcı profili', () => {
    it('kullanıcı kendi profilini yazar ama yetkili alanını atayamaz', async () => {
      const db = kullaniciDb('u1');
      await assertSucceeds(setDoc(doc(db, 'kullanicilar', 'u1'), { kullaniciAdi: 'u1', fcmToken: 't' }));
      await assertFails(setDoc(doc(db, 'kullanicilar', 'u2'), { kullaniciAdi: 'u2' }));
      await assertFails(updateDoc(doc(db, 'kullanicilar', 'u1'), { yetkili: true }));
      await assertFails(getDoc(doc(kullaniciDb('u2'), 'kullanicilar', 'u1')));
    });
  });
});
