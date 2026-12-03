const test = require("node:test");
const assert = require("node:assert/strict");
const b = require("../beklenen");

/** Belirli bir a, b ilişkisine uyan saatlik özetler üretir. */
function saatler(a, us, n, {panelSic = 25, gurultu = 0} = {}) {
  const out = [];
  for (let i = 0; i < n; i++) {
    const g = 200 + (i * 700) / n;
    const guc = a * Math.pow(g / 1000, us) * (1 + gurultu * Math.sin(i));
    out.push({kayit: 6, ortIsinim: g, ortPanelSic: panelSic, ortGuc: guc});
  }
  return out;
}

test("saatlikOzet ortalamaları ve enerjiyi hesaplar, eksik alanları atlar", () => {
  const o = b.saatlikOzet([
    {guc: 1.0, isinim: 400, panel_sicaklik: 30},
    {guc: 2.0, isinim: 600},
    {guc: "x"},
  ]);
  assert.equal(o.kayit, 3);
  assert.equal(o.ortGuc, 1.5);
  assert.equal(o.ortIsinim, 500);
  assert.equal(o.ortPanelSic, 30);
  assert.equal(o.ortNem, null);
  assert.equal(o.enerjiKwh, 0.0015);
});

test("sıcaklık düzeltmesi: 35 °C'de %4 daha az etkin ışınım", () => {
  assert.equal(b.etkinIsinim(1000, 25), 1000);
  assert.ok(Math.abs(b.etkinIsinim(1000, 35) - 960) < 1e-9);
  assert.equal(b.etkinIsinim(1000, undefined), 1000);
});

test("kalibrasyon doğrusal (b=1) ve karesel (sabit direnç, b=2) ilişkileri bulur", () => {
  const dogrusal = b.kalibrasyonHesapla(saatler(1.5, 1, 30));
  assert.ok(Math.abs(dogrusal.a - 1.5) < 1e-6);
  assert.ok(Math.abs(dogrusal.b - 1) < 1e-6);
  const karesel = b.kalibrasyonHesapla(saatler(0.7, 2, 30));
  assert.ok(Math.abs(karesel.b - 2) < 1e-6);
  assert.ok(karesel.r2 > 0.999);
});

test("kalibrasyon gölgeli saatleri ayıklar ve yetersiz veride null döner", () => {
  const veri = saatler(1.5, 1, 30);
  veri[3].ortGuc *= 0.3;
  veri[10].ortGuc *= 0.4;
  const k = b.kalibrasyonHesapla(veri);
  assert.ok(Math.abs(k.a - 1.5) < 1e-6, String(k.a));
  assert.equal(k.n, 28);
  assert.equal(b.kalibrasyonHesapla(saatler(1.5, 1, 10)), null);
  // düşük ışınım ve az ölçümlü saatler sayılmaz
  const zayif = saatler(1.5, 1, 30).map((s) => ({...s, ortIsinim: 100}));
  assert.equal(b.uygunSaatSayisi(zayif), 0);
});

test("beklenenGuc kalibrasyon yoksa null, gece 0", () => {
  const kal = {a: 1.5, b: 1};
  assert.equal(b.beklenenGuc({ortIsinim: 500}, undefined), null);
  assert.equal(b.beklenenGuc({ortIsinim: null}, kal), null);
  assert.equal(b.beklenenGuc({ortIsinim: 0}, kal), 0);
  assert.ok(Math.abs(b.beklenenGuc({ortIsinim: 500, ortPanelSic: 25}, kal) - 0.75) < 1e-9);
});

test("verim uyarısı yalnızca art arda düşük ve güneşli saatlerde, beklemeye uyarak", () => {
  const NOW = Date.UTC(2026, 5, 1, 12);
  const dusuk = {oran: 0.5, ortIsinim: 600};
  const normal = {oran: 0.95, ortIsinim: 600};
  const u = b.verimUyarisi([dusuk, dusuk, dusuk], {}, NOW);
  assert.equal(u.kategori, "toz_pisleme");
  assert.match(u.mesaj, /%50/);
  assert.equal(b.verimUyarisi([dusuk, normal, dusuk], {}, NOW), null);
  assert.equal(b.verimUyarisi([dusuk, dusuk], {}, NOW), null);
  assert.equal(b.verimUyarisi([dusuk, dusuk, {oran: 0.5, ortIsinim: 50}], {}, NOW), null);
  assert.equal(b.verimUyarisi([dusuk, dusuk, dusuk], {uyariDurumu: {toz_pisleme: NOW - 3600e3}}, NOW), null);
});
