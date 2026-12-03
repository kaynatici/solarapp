/**
 * Firestore emülatöründe uçtan uca test:
 *   firebase emulators:exec --only firestore --project demo-solar "cd functions && npm run test:emulator"
 */
const test = require("node:test");
const assert = require("node:assert/strict");

assert.ok(process.env.FIRESTORE_EMULATOR_HOST, "Bu test Firestore emülatörü gerektirir.");
process.env.GCLOUD_PROJECT = process.env.GCLOUD_PROJECT || "demo-solar";

const fns = require("../index.js");
const {getFirestore, Timestamp} = require("firebase-admin/firestore");
const db = getFirestore();

const HOUR = 3600 * 1000;

/** Bugünden [daysAgo] gün önce, Türkiye saatiyle 12:00'deki an. */
function noonTrDaysAgo(daysAgo) {
  const now = new Date();
  const trToday = Date.UTC(now.getUTCFullYear(), now.getUTCMonth(), now.getUTCDate()) +
      (now.getUTCHours() + 3 >= 24 ? 24 * HOUR : 0);
  return trToday - daysAgo * 24 * HOUR + 9 * HOUR;
}

async function clear() {
  await fetch(
      `http://${process.env.FIRESTORE_EMULATOR_HOST}/emulator/v1/projects/${process.env.GCLOUD_PROJECT}/databases/(default)/documents`,
      {method: "DELETE"},
  );
}

test("gunlukOzetleriGuncelle panel ve eski yol için günlük özet yazar", async () => {
  await clear();
  await db.doc("paneller/p1").set({ad: "Test", uyeUidler: []});

  // p1: Timestamp, 3 gün önce ve dün; her gün 2 blok
  for (const daysAgo of [3, 1]) {
    const t = noonTrDaysAgo(daysAgo);
    await db.collection("paneller/p1/dakikalik").add({zaman_damgasi: Timestamp.fromMillis(t), guc: 120});
    await db.collection("paneller/p1/dakikalik").add({zaman_damgasi: Timestamp.fromMillis(t + 10 * 60000), guc: "60"});
  }
  // Bugünün verisi özetlenmemeli
  await db.collection("paneller/p1/dakikalik").add({zaman_damgasi: Timestamp.fromMillis(Date.now()), guc: 500});

  // Eski yol: epoch saniye
  await db.collection("sensorVerisi/olcumler/dakikalik").add({zaman_damgasi: Math.floor(noonTrDaysAgo(2) / 1000), akim: 2, gerilim: 30});

  await fns.gunlukOzetleriGuncelle.run({});

  const p1 = await db.collection("paneller/p1/gunluk").orderBy("gun").get();
  assert.equal(p1.size, 3, "3 gün önceden düne kadar 3 gün (veri olmayan gün sıfır özetle)");
  const [g3, g2, g1] = p1.docs.map((d) => d.data());
  assert.equal(g3.blokSayisi, 2);
  assert.ok(Math.abs(g3.enerjiKwh - 0.03) < 1e-12); // (120 + 60) W * 1/6 h / 1000
  assert.equal(g2.kayitSayisi, 0);
  assert.equal(g1.kayitSayisi, 2);
  assert.equal((await db.doc("paneller/p1").get()).get("ozetSonGun"), g1.gun);

  const legacy = await db.collection("sensorVerisi/olcumler/gunluk").get();
  assert.equal(legacy.size, 2);
  const withData = legacy.docs.map((d) => d.data()).find((d) => d.kayitSayisi === 1);
  assert.ok(Math.abs(withData.enerjiKwh - 0.01) < 1e-12); // 60 W * 1/6 h / 1000

  // İkinci çalıştırma yalnızca son 2 günü yeniden yazar, sonuç değişmez
  await fns.gunlukOzetleriGuncelle.run({});
  assert.equal((await db.collection("paneller/p1/gunluk").get()).size, 3);
});
