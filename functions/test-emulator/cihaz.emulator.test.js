/**
 * ESP32 -> sunucu -> kayıt akışının uçtan uca testi (Firestore + Auth emülatörü):
 *   firebase emulators:exec --only firestore,auth --project demo-solar "cd functions && npm run test:emulator"
 */
const test = require("node:test");
const assert = require("node:assert/strict");

assert.ok(process.env.FIRESTORE_EMULATOR_HOST, "Bu test Firestore emülatörü gerektirir.");
assert.ok(process.env.FIREBASE_AUTH_EMULATOR_HOST, "Bu test Auth emülatörü gerektirir.");
process.env.GCLOUD_PROJECT = process.env.GCLOUD_PROJECT || "demo-solar";

const fns = require("../index.js");
const {getFirestore, Timestamp} = require("firebase-admin/firestore");
const {getAuth} = require("firebase-admin/auth");
const db = getFirestore();

const ANAHTAR = "esp32-gizli-anahtar-0001";
const KOD = "482915";

async function clear() {
  const p = process.env.GCLOUD_PROJECT;
  await fetch(`http://${process.env.FIRESTORE_EMULATOR_HOST}/emulator/v1/projects/${p}/databases/(default)/documents`, {method: "DELETE"});
  await fetch(`http://${process.env.FIREBASE_AUTH_EMULATOR_HOST}/emulator/v1/projects/${p}/accounts`, {method: "DELETE"});
}

/** onRequest fonksiyonunu sahte istek/yanıt nesneleriyle çağırır. */
function gonder(body, {cihazId = "SOLAR-TEST1", anahtar = ANAHTAR, method = "POST"} = {}) {
  const headers = {"x-cihaz-id": cihazId, "authorization": `Bearer ${anahtar}`};
  const req = {method, body, headers, get: (h) => headers[h.toLowerCase()]};
  return new Promise((resolve, reject) => {
    const res = {
      statusCode: 200,
      status(code) {
        this.statusCode = code;
        return this;
      },
      json(data) {
        resolve({status: this.statusCode, data});
      },
      send(data) {
        resolve({status: this.statusCode, data});
      },
      setHeader() {},
      getHeader() {},
      end() {
        resolve({status: this.statusCode});
      },
    };
    Promise.resolve(fns.olcumGonder(req, res)).catch(reject);
  });
}

async function hataKodu(promise) {
  try {
    await promise;
  } catch (e) {
    return e.code;
  }
  return null;
}

test("ESP32 ilk ölçümle kendini kaydeder, sonra kullanıcı cihaz ID ile hesap açar", async () => {
  await clear();

  // Eşleştirme kodu olmadan bilinmeyen cihaz reddedilir
  assert.equal((await gonder({akim: 1, gerilim: 18})).status, 403);

  // İlk ölçüm: cihaz ve panel oluşur
  const ilk = await gonder({akim: 1.5, gerilim: 18, isinim: 400, eslestirmeKodu: KOD, ad: "Çatı", enlem: 39.9, boylam: 32.8, kapasiteW: 1.8});
  assert.equal(ilk.status, 200, JSON.stringify(ilk.data));
  assert.equal(ilk.data.yeniCihaz, true);
  const cihaz = (await db.doc("cihazlar/SOLAR-TEST1").get()).data();
  assert.ok(!JSON.stringify(cihaz).includes(ANAHTAR), "anahtar düz metin saklanmamalı");
  const panel = (await db.doc("paneller/SOLAR-TEST1").get()).data();
  assert.equal(panel.ad, "Çatı");
  assert.equal(panel.enlem, 39.9);
  assert.deepEqual(panel.uyeUidler, []);
  assert.equal(panel.kapasiteW, 1.8);
  assert.equal(typeof panel.sonOlcumMs, "number");

  // Yanlış anahtar reddedilir
  assert.equal((await gonder({akim: 1, gerilim: 18}, {anahtar: "baska-bir-anahtar-xyz"})).status, 401);

  // Toplu gönderim: geçersiz olanlar raporlanır, geçerliler yazılır
  const toplu = await gonder({olcumler: [
    {akim: 1, gerilim: 18, zaman: Math.floor(Date.now() / 1000) - 600},
    {akim: 1, gerilim: 5000},
    {akim: 0, gerilim: 0.1, isinim: 800},
  ]});
  assert.equal(toplu.status, 200);
  assert.equal(toplu.data.kabul, 2);
  assert.equal(toplu.data.red.length, 1);
  assert.equal((await db.collection("paneller/SOLAR-TEST1/dakikalik").get()).size, 3);

  // Son ölçüm "üretim durdu" -> bildirim oluştu
  const bildirimler = await db.collection("paneller/SOLAR-TEST1/bildirimler").get();
  assert.deepEqual(bildirimler.docs.map((d) => d.get("kategori")), ["uretim_durdu"]);
  assert.equal(bildirimler.docs[0].get("okundu"), false);

  // Kayıt: yanlış kod
  const form = {kullaniciAdi: "Kaynatici", sifre: "sifre123", cihazId: "SOLAR-TEST1", eslestirmeKodu: "000000"};
  assert.equal(await hataKodu(fns.kayitOl.run({data: form})), "permission-denied");
  assert.equal((await db.doc("cihazlar/SOLAR-TEST1").get()).get("hataliDeneme"), 1);

  // Kayıt: bilinmeyen cihaz
  assert.equal(await hataKodu(fns.kayitOl.run({data: {...form, cihazId: "YOK-1234", eslestirmeKodu: KOD}})), "not-found");

  // Kayıt: doğru kod
  const sonuc = await fns.kayitOl.run({data: {...form, eslestirmeKodu: KOD}});
  assert.equal(sonuc.kullaniciAdi, "kaynatici");
  const user = await getAuth().getUserByEmail("kaynatici@solarapp.local");
  const kullanici = (await db.doc(`kullanicilar/${user.uid}`).get()).data();
  assert.equal(kullanici.yetkili, true);
  assert.deepEqual((await db.doc("paneller/SOLAR-TEST1").get()).get("uyeUidler"), [user.uid]);
  assert.equal((await db.doc("cihazlar/SOLAR-TEST1").get()).get("hataliDeneme"), 0);

  // Aynı kullanıcı adı ikinci kez alınamaz
  assert.equal(await hataKodu(fns.kayitOl.run({data: {...form, eslestirmeKodu: KOD}})), "already-exists");

  // cihazEkle: giriş yapmadan olmaz; giriş yapmış ikinci kullanıcı eklenebilir
  assert.equal(await hataKodu(fns.cihazEkle.run({data: {cihazId: "SOLAR-TEST1", eslestirmeKodu: KOD}})), "unauthenticated");
  await fns.cihazEkle.run({data: {cihazId: "SOLAR-TEST1", eslestirmeKodu: KOD}, auth: {uid: "ikinci"}});
  assert.deepEqual((await db.doc("paneller/SOLAR-TEST1").get()).get("uyeUidler"), [user.uid, "ikinci"]);
});

test("veriKesintisiKontrol sessiz kalan panel için bir kez uyarı üretir", async () => {
  await clear();
  const eski = Date.now() - 45 * 60 * 1000;
  await db.doc("paneller/P1").set({ad: "Bahçe", uyeUidler: [], sonOlcumMs: eski});
  await db.doc("paneller/P2").set({ad: "Taze", uyeUidler: [], sonOlcumMs: Date.now()});

  await fns.veriKesintisiKontrol.run({});
  await fns.veriKesintisiKontrol.run({});

  const p1 = await db.collection("paneller/P1/bildirimler").get();
  assert.equal(p1.size, 1);
  assert.equal(p1.docs[0].get("kategori"), "baglanti");
  assert.match(p1.docs[0].get("mesaj"), /Bahçe/);
  assert.equal((await db.collection("paneller/P2/bildirimler").get()).size, 0);
});

test("saatlikOzetle önceki saati özetler, panel kalibre olur, düşük verimde uyarır", async () => {
  await clear();
  const SAAT = 3600e3;
  const simdi = Date.now();
  const oncekiSaat = Math.floor(simdi / SAAT) * SAAT - SAAT;
  const panelRef = db.doc("paneller/P3");
  await panelRef.set({ad: "Test", uyeUidler: ["u1"], sonOlcumMs: simdi, kapasiteW: 1.8});

  // Kalibrasyon için geçmiş saatler: güç = 1,5 × G/1000
  const batch = db.batch();
  for (let i = 2; i < 30; i++) {
    const g = 250 + i * 20;
    batch.set(panelRef.collection("saatlik").doc(`gecmis-${i}`), {
      kayit: 6, ortIsinim: g, ortPanelSic: 25, ortGuc: 1.5 * g / 1000,
      zaman_damgasi: Timestamp.fromMillis(oncekiSaat - i * SAAT),
    });
  }
  // Önceki saatin ham ölçümleri
  for (let m = 0; m < 6; m++) {
    batch.set(panelRef.collection("dakikalik").doc(), {
      guc: 0.6, isinim: 800, panel_sicaklik: 25, zaman_damgasi: Timestamp.fromMillis(oncekiSaat + m * 600e3),
    });
  }
  await batch.commit();

  await fns.saatlikOzetle.run({});
  const panel = (await panelRef.get()).data();
  assert.ok(Math.abs(panel.kalibrasyon.a - 1.5) < 1e-6, JSON.stringify(panel.kalibrasyon));
  const ozetler = await panelRef.collection("saatlik").where("zaman_damgasi", "==", Timestamp.fromMillis(oncekiSaat)).get();
  assert.equal(ozetler.size, 1);
  const o = ozetler.docs[0].data();
  assert.equal(o.kayit, 6);
  assert.ok(Math.abs(o.enerji_kwh - 0.0006) < 1e-12);
  // İlk çalıştırmada kalibrasyon henüz yoktu, beklenen hesaplanamadı
  assert.equal(o.beklenenGuc, null);

  // Kalibrasyondan sonra: 3 saat boyunca beklenenin yarısı -> uyarı
  for (let i = 0; i < 3; i++) {
    await panelRef.collection("saatlik").doc(`dusuk-${i}`).set({
      kayit: 6, ortIsinim: 800, ortGuc: 0.6, oran: 0.5, zaman_damgasi: Timestamp.fromMillis(simdi + (i + 1) * 1000),
    });
  }
  await fns.saatlikOzetle.run({});
  const bildirimler = await panelRef.collection("bildirimler").get();
  assert.deepEqual(bildirimler.docs.map((d) => d.get("kategori")), ["toz_pisleme"]);
  const tekrar = (await panelRef.collection("saatlik").where("zaman_damgasi", "==", Timestamp.fromMillis(oncekiSaat)).get()).docs[0].data();
  assert.ok(Math.abs(tekrar.beklenenGuc - 1.2) < 1e-6);
  assert.ok(Math.abs(tekrar.oran - 0.5) < 1e-6);

  // Sıfırlama: üye olmayan yapamaz, üye yapınca kalibrasyon silinir
  assert.equal(await hataKodu(fns.kalibrasyonuSifirla.run({data: {panelId: "P3"}, auth: {uid: "yabanci"}})), "permission-denied");
  await fns.kalibrasyonuSifirla.run({data: {panelId: "P3"}, auth: {uid: "u1"}});
  const sifir = (await panelRef.get()).data();
  assert.equal(sifir.kalibrasyon, undefined);
  assert.equal(sifir.kalibrasyonIlerleme.uygunSaat, 0);
});
