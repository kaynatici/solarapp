const test = require("node:test");
const assert = require("node:assert/strict");
const c = require("../cihaz");

const NOW = Date.UTC(2025, 5, 1, 9, 0);

test("hash/matchesHash anahtarı özetle karşılaştırır", () => {
  const h = c.hash("gizli-anahtar-123456");
  assert.equal(h.length, 64);
  assert.ok(c.matchesHash("gizli-anahtar-123456", h));
  assert.ok(!c.matchesHash("yanlis", h));
  assert.ok(!c.matchesHash(undefined, h));
  assert.ok(!c.matchesHash("x", undefined));
});

test("cihaz ID ve kullanıcı adı doğrulaması", () => {
  assert.ok(c.isValidCihazId("SOLAR-A1B2C3"));
  for (const bad of ["abc", "a/b/c/d", "x".repeat(41), "boşluk var", null]) {
    assert.ok(!c.isValidCihazId(bad), String(bad));
  }
  assert.equal(c.normalizeKullaniciAdi("  Ali.Veli "), "ali.veli");
  assert.equal(c.normalizeKullaniciAdi("ab"), null);
  assert.equal(c.normalizeKullaniciAdi("ali@x"), null);
  assert.equal(c.emailFor("ali"), "ali@solarapp.local");
});

test("parseOlcumListesi tekil ve toplu gövdeyi kabul eder, sınırı uygular", () => {
  assert.deepEqual(c.parseOlcumListesi({akim: 1}).olcumler, [{akim: 1}]);
  assert.equal(c.parseOlcumListesi({olcumler: [{}, {}]}).olcumler.length, 2);
  assert.ok(c.parseOlcumListesi(null).hata);
  assert.ok(c.parseOlcumListesi({olcumler: []}).hata);
  assert.ok(c.parseOlcumListesi({olcumler: new Array(c.MAX_TOPLU_OLCUM + 1).fill({})}).hata);
});

test("validateOlcum zorunlu alanları ve aralıkları denetler, gücü hesaplar", () => {
  const ok = c.validateOlcum({akim: 2, gerilim: 18.5, isinim: 500, ortam_nem: 40}, NOW);
  assert.deepEqual(ok.olcum, {akim: 2, gerilim: 18.5, isinim: 500, ortam_nem: 40, guc: 37, zamanMs: NOW});
  assert.match(c.validateOlcum({gerilim: 18}, NOW).hata, /akim/);
  assert.match(c.validateOlcum({akim: "1", gerilim: 18}, NOW).hata, /sayı/);
  assert.match(c.validateOlcum({akim: 1, gerilim: 18, ortam_nem: 150}, NOW).hata, /aralığı dışında/);
  assert.equal(c.validateOlcum({akim: 1, gerilim: 10, guc: 9.5}, NOW).olcum.guc, 9.5);
});

test("validateOlcum cihaz saatini yalnızca makul aralıktaysa kullanır", () => {
  const birSaatOnce = NOW - 3600 * 1000;
  assert.equal(c.validateOlcum({akim: 1, gerilim: 1, zaman: birSaatOnce / 1000}, NOW).olcum.zamanMs, birSaatOnce);
  assert.equal(c.validateOlcum({akim: 1, gerilim: 1, zaman: birSaatOnce}, NOW).olcum.zamanMs, birSaatOnce);
  // NTP ayarlanmamış ESP32 saati (1970) ve uzak gelecek -> sunucu zamanı
  assert.equal(c.validateOlcum({akim: 1, gerilim: 1, zaman: 120}, NOW).olcum.zamanMs, NOW);
  assert.equal(c.validateOlcum({akim: 1, gerilim: 1, zaman: NOW / 1000 + 3600}, NOW).olcum.zamanMs, NOW);
});

test("validateIlkKayit anahtar ve eşleştirme kodu uzunluğunu ister", () => {
  assert.equal(c.validateIlkKayit("a".repeat(16), "123456"), null);
  assert.match(c.validateIlkKayit("kisa", "123456"), /anahtar/);
  assert.match(c.validateIlkKayit("a".repeat(16), undefined), /eslestirmeKodu/);
});

test("uyarilariBelirle: üretim durdu ve gerilim eşikleri, bekleme süresine uyar", () => {
  const durdu = {akim: 0, gerilim: 0.2, guc: 0, isinim: 700};
  assert.deepEqual(c.uyarilariBelirle(durdu, {}, NOW).map((u) => u.kategori), ["uretim_durdu"]);
  // Gece (ışınım düşük) güç sıfır olması normaldir
  assert.deepEqual(c.uyarilariBelirle({...durdu, isinim: 10}, {}, NOW), []);
  // Bekleme süresi içinde tekrar üretilmez, süre dolunca üretilir
  const yakin = {uyariDurumu: {uretim_durdu: NOW - 1000}};
  assert.deepEqual(c.uyarilariBelirle(durdu, yakin, NOW), []);
  const eski = {uyariDurumu: {uretim_durdu: NOW - c.UYARI_BEKLEME_MS - 1}};
  assert.equal(c.uyarilariBelirle(durdu, eski, NOW).length, 1);

  const esikli = {esikler: {gerilimMin: 12, gerilimMax: 24}};
  const normal = {akim: 2, gerilim: 18, guc: 36, isinim: 500};
  assert.deepEqual(c.uyarilariBelirle(normal, esikli, NOW), []);
  assert.deepEqual(c.uyarilariBelirle({...normal, gerilim: 11}, esikli, NOW).map((u) => u.kategori), ["gerilim_dusuk"]);
  assert.deepEqual(c.uyarilariBelirle({...normal, gerilim: 25}, esikli, NOW).map((u) => u.kategori), ["gerilim_yuksek"]);
});

test("kesintiUyarisiGerekli her kesinti için bir kez true döner", () => {
  const son = NOW - c.KESINTI_ESIGI_MS - 1;
  assert.ok(!c.kesintiUyarisiGerekli({}, NOW));
  assert.ok(!c.kesintiUyarisiGerekli({sonOlcumMs: NOW - 1000}, NOW));
  assert.ok(c.kesintiUyarisiGerekli({sonOlcumMs: son}, NOW));
  assert.ok(!c.kesintiUyarisiGerekli({sonOlcumMs: son, uyariDurumu: {baglanti: NOW - 5}}, NOW));
  // Veri geri geldi, sonra yine kesildi -> yeni uyarı
  assert.ok(c.kesintiUyarisiGerekli({sonOlcumMs: son, uyariDurumu: {baglanti: son - 1}}, NOW));
});

test("hatalı eşleştirme denemeleri sayılır ve sınırda kilitlenir", () => {
  let cihaz = {};
  for (let i = 1; i < c.MAX_HATALI_DENEME; i++) {
    cihaz = {...cihaz, ...c.hataliDenemeGuncellemesi(cihaz, NOW)};
    assert.equal(cihaz.hataliDeneme, i);
    assert.ok(!c.kilitliMi(cihaz, NOW));
  }
  cihaz = {...cihaz, ...c.hataliDenemeGuncellemesi(cihaz, NOW)};
  assert.ok(c.kilitliMi(cihaz, NOW));
  assert.ok(!c.kilitliMi(cihaz, NOW + 2 * 3600 * 1000));
});

test("validateKayit formu doğrular ve normalleştirir", () => {
  const ok = c.validateKayit({kullaniciAdi: " Ali ", sifre: "123456", cihazId: " SOLAR-1 ", eslestirmeKodu: " 482915 "});
  assert.deepEqual(ok, {kullaniciAdi: "ali", sifre: "123456", cihazId: "SOLAR-1", eslestirmeKodu: "482915"});
  assert.match(c.validateKayit({kullaniciAdi: "a", sifre: "123456", cihazId: "SOLAR-1", eslestirmeKodu: "482915"}).hata, /Kullanıcı adı/);
  assert.match(c.validateKayit({kullaniciAdi: "ali", sifre: "123", cihazId: "SOLAR-1", eslestirmeKodu: "482915"}).hata, /Şifre/);
  assert.match(c.validateKayit({kullaniciAdi: "ali", sifre: "123456", cihazId: "x", eslestirmeKodu: "482915"}).hata, /cihaz ID/);
  assert.match(c.validateKayit({kullaniciAdi: "ali", sifre: "123456", cihazId: "SOLAR-1", eslestirmeKodu: "12"}).hata, /eşleştirme/);
});

test("üretim durdu eşiği panel kapasitesine göre ölçeklenir", () => {
  // 1,8 W'lık küçük panel: 300 W/m²'de ~0,54 W beklenir, 0,3 W normaldir
  const kucuk = {kapasiteW: 1.8};
  assert.deepEqual(c.uyarilariBelirle({akim: 0.025, gerilim: 12, guc: 0.3, isinim: 300}, kucuk, NOW), []);
  assert.deepEqual(
    c.uyarilariBelirle({akim: 0, gerilim: 0.5, guc: 0.01, isinim: 300}, kucuk, NOW).map((u) => u.kategori),
    ["uretim_durdu"],
  );
  // 3 kW panel: 600 W/m²'de 100 W çok düşük
  assert.equal(c.uyarilariBelirle({akim: 1, gerilim: 100, guc: 100, isinim: 600}, {kapasiteW: 3000}, NOW).length, 1);
  // Kapasite bilinmiyorsa yalnızca neredeyse sıfır güç alarm verir
  assert.deepEqual(c.uyarilariBelirle({akim: 0.02, gerilim: 12, guc: 0.24, isinim: 700}, {}, NOW), []);
  assert.equal(c.kapasiteW(-1), null);
  assert.equal(c.kapasiteW("5"), null);
  assert.equal(c.kapasiteW(1.8), 1.8);
});
