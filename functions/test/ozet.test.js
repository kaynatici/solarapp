const test = require("node:test");
const assert = require("node:assert/strict");
const path = require("path");
const ozet = require("../ozet");

const fixture = require(path.resolve(__dirname, "../../test/fixtures/olcumler_ornek.json"));

test("parseZd Timestamp, epoch ms, epoch s ve ISO metni kabul eder", () => {
  const ms = Date.UTC(2025, 0, 1, 9, 0);
  assert.equal(ozet.parseZd(ms).getTime(), ms);
  assert.equal(ozet.parseZd(ms / 1000).getTime(), ms);
  assert.equal(ozet.parseZd({toMillis: () => ms}).getTime(), ms);
  assert.equal(ozet.parseZd("2025-01-01T09:00:00Z").getTime(), ms);
  for (const bad of [null, undefined, 0, -5, NaN, "", "bozuk", Date.UTC(2019, 0, 1), Date.UTC(2100, 0, 1)]) {
    assert.equal(ozet.parseZd(bad), null, String(bad));
  }
});

test("dayKey saha saatine (UTC+3) göre gün verir", () => {
  // 2025-01-01 21:30 UTC = 2025-01-02 00:30 Türkiye
  assert.equal(ozet.dayKey(new Date(Date.UTC(2025, 0, 1, 21, 30))), "2025-01-02");
  assert.equal(ozet.dayKey(new Date(Date.UTC(2025, 0, 1, 20, 59))), "2025-01-01");
});

test("dayRange saha gününün UTC sınırlarını verir", () => {
  const {start, end} = ozet.dayRange("2025-01-02");
  assert.equal(start.toISOString(), "2025-01-01T21:00:00.000Z");
  assert.equal(end.toISOString(), "2025-01-02T21:00:00.000Z");
});

test("addDays ay ve yıl sınırlarını doğru geçer", () => {
  assert.equal(ozet.addDays("2024-12-31", 1), "2025-01-01");
  assert.equal(ozet.addDays("2024-03-01", -1), "2024-02-29");
});

test("powerOf uygulamadaki SolarData ile aynı kuralları uygular", () => {
  assert.equal(ozet.powerOf({uretim: 50, guc: 10}), 50);
  assert.equal(ozet.powerOf({guc: "30.05"}), 30.05);
  assert.equal(ozet.powerOf({guc: "30,05"}), 30.05);
  assert.equal(ozet.powerOf({power_w: 7}), 7);
  assert.equal(ozet.powerOf({akim: 2, gerilim: "18"}), 36);
  assert.equal(ozet.powerOf({guc: "bozuk", akim: 2, gerilim: 18}), 0);
});

test("summarizeByDay uygulamanın rapor hesabıyla aynı sonucu verir (örnek veri)", () => {
  const days = ozet.summarizeByDay(fixture);
  let enerji = 0;
  let gucToplami = 0;
  let blok = 0;
  for (const d of days.values()) {
    enerji += d.enerjiKwh;
    gucToplami += d.blokGucToplami;
    blok += d.blokSayisi;
  }
  // Beklenen değerler Dart tarafındaki SolarRepository.calculateSummaryEnergy çıktısıdır
  // (test/report_summary_test.dart aynı değerleri doğrular).
  assert.ok(Math.abs(enerji - 0.99936833) < 1e-6, String(enerji));
  assert.ok(Math.abs(gucToplami / blok - 29.98105) < 1e-6);
});

test("summarizeByDay aynı 10 dakikalık bloktaki ölçümlerin ortalamasını alır", () => {
  const t = Date.UTC(2025, 5, 1, 9, 0); // 12:00 Türkiye
  const days = ozet.summarizeByDay([
    {zaman_damgasi: t, guc: 100},
    {zaman_damgasi: t + 5 * 60000, guc: 200}, // aynı blok
    {zaman_damgasi: t + 10 * 60000, guc: 600}, // sonraki blok
    {zaman_damgasi: null, guc: 999}, // atlanır
  ]);
  const d = days.get("2025-06-01");
  assert.equal(d.blokSayisi, 2);
  assert.equal(d.kayitSayisi, 3);
  assert.equal(d.blokGucToplami, 750);
  assert.ok(Math.abs(d.enerjiKwh - 0.125) < 1e-12);
});

test("planDays geçmişi en fazla maxBackfill gün doldurur ve son günleri yeniden hesaplar", () => {
  assert.deepEqual(ozet.planDays({today: "2025-01-10", firstDataDay: null, lastDone: null}), []);
  assert.deepEqual(ozet.planDays({today: "2025-01-10", firstDataDay: "2025-01-10", lastDone: null}), []);

  assert.deepEqual(
      ozet.planDays({today: "2025-01-10", firstDataDay: "2025-01-01", lastDone: null, maxBackfill: 3}),
      ["2025-01-01", "2025-01-02", "2025-01-03", "2025-01-08", "2025-01-09"],
  );
  assert.deepEqual(
      ozet.planDays({today: "2025-01-10", firstDataDay: "2025-01-01", lastDone: "2025-01-09"}),
      ["2025-01-08", "2025-01-09"],
  );
  // Bugün asla planlanmaz
  const all = ozet.planDays({today: "2025-01-10", firstDataDay: "2025-01-01", lastDone: null});
  assert.equal(all[all.length - 1], "2025-01-09");
  assert.equal(all.length, 9);
});

test("sourcesFor eski yolu bir kez ekler, eskiYol panellerini tekrar işlemez", () => {
  const s = ozet.sourcesFor([{id: "p1"}, {id: "legacy", eskiYol: true}, {id: "p2", eskiYol: false}]);
  assert.deepEqual(s.map((x) => x.rawPath), [
    "sensorVerisi/olcumler/dakikalik",
    "paneller/p1/dakikalik",
    "paneller/p2/dakikalik",
  ]);
  assert.equal(s[1].summaryPath, "paneller/p1/gunluk");
  assert.equal(s[1].statePath, "paneller/p1");
});
