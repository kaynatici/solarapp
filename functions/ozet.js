/**
 * Günlük enerji özetleri için saf yardımcılar (Firebase'e bağımlı değildir).
 *
 * Hesaplama uygulamadaki SolarRepository.calculateSummaryEnergy ile birebir aynıdır:
 * ölçümler 10 dakikalık bloklara gruplanır, her bloğun ortalama gücü 10 dakikalık
 * süreyle çarpılarak enerji (kWh) bulunur. Günlük özetler toplanarak aynı sonuç
 * herhangi bir dönem için tekrar elde edilebilir:
 *   toplam enerji  = Σ enerjiKwh
 *   ortalama güç   = Σ blokGucToplami / Σ blokSayisi
 */

/** Ham ölçüm aralığı (dakika); uygulamadaki kMeasurementIntervalMinutes ile aynı. */
const BLOCK_MINUTES = 10;

/** Panel sahasının UTC farkı (Türkiye: UTC+3); uygulamadaki kPanelUtcOffset ile aynı. */
const PANEL_UTC_OFFSET_MS = 3 * 60 * 60 * 1000;

const DAY_MS = 24 * 60 * 60 * 1000;
const MIN_VALID_MS = Date.UTC(2020, 0, 1);
const MAX_VALID_MS = Date.UTC(2100, 0, 1);

/**
 * `zaman_damgasi` değerini (Firestore Timestamp, epoch ms/s sayısı veya ISO string) Date'e çevirir.
 * @param {*} raw
 * @return {Date|null}
 */
function parseZd(raw) {
  if (raw === null || raw === undefined) return null;
  let ms = null;
  if (typeof raw.toMillis === "function") {
    ms = raw.toMillis();
  } else if (typeof raw === "number") {
    if (!Number.isFinite(raw) || raw <= 0) return null;
    const v = Math.trunc(raw);
    ms = v > 1e12 ? v : v * 1000;
  } else if (typeof raw === "string") {
    if (raw.trim() === "") return null;
    ms = Date.parse(raw);
  }
  if (ms === null || Number.isNaN(ms) || ms < MIN_VALID_MS || ms >= MAX_VALID_MS) return null;
  return new Date(ms);
}

/**
 * Bir anın saha takvimindeki gün anahtarı (YYYY-MM-DD).
 * @param {Date} date
 * @return {string}
 */
function dayKey(date) {
  return new Date(date.getTime() + PANEL_UTC_OFFSET_MS).toISOString().slice(0, 10);
}

/**
 * Gün anahtarının saha saatine göre [başlangıç, bitiş) aralığı.
 * @param {string} key YYYY-MM-DD
 * @return {{start: Date, end: Date}}
 */
function dayRange(key) {
  const startMs = Date.parse(`${key}T00:00:00Z`) - PANEL_UTC_OFFSET_MS;
  return {start: new Date(startMs), end: new Date(startMs + DAY_MS)};
}

/**
 * Bir gün anahtarına [n] gün ekler.
 * @param {string} key
 * @param {number} n
 * @return {string}
 */
function addDays(key, n) {
  return new Date(Date.parse(`${key}T00:00:00Z`) + n * DAY_MS).toISOString().slice(0, 10);
}

/**
 * Sayıyı güvenle okur; "30,05" gibi virgüllü metinleri de kabul eder.
 * Uygulamadaki SolarData._parseSafeDouble ile aynıdır.
 * @param {*} v
 * @return {number}
 */
function safeNumber(v) {
  if (typeof v === "number") return Number.isFinite(v) ? v : 0;
  if (typeof v === "string") {
    const n = Number(v.trim().replaceAll(",", "."));
    return Number.isFinite(n) && v.trim() !== "" ? n : 0;
  }
  return 0;
}

/** Güç değerinin aranacağı anahtarlar (SolarData._extractRawGuc ile aynı sırada). */
const POWER_KEYS = ["uretim", "üretim", "guc", "Güç", "power_w"];

/**
 * Ölçümün anlık gücü (W): ilk dolu güç anahtarı, yoksa akim * gerilim.
 * @param {object} d
 * @return {number}
 */
function powerOf(d) {
  for (const k of POWER_KEYS) {
    if (d[k] !== null && d[k] !== undefined) return safeNumber(d[k]);
  }
  return safeNumber(d.akim) * safeNumber(d.gerilim);
}

/**
 * Ham ölçümleri gün anahtarına göre özetler.
 * @param {object[]} docs ham ölçüm belgeleri
 * @return {Map<string, {enerjiKwh: number, blokGucToplami: number, blokSayisi: number, kayitSayisi: number}>}
 */
function summarizeByDay(docs) {
  /** @type {Map<string, Map<string, number[]>>} */
  const days = new Map();
  const counts = new Map();
  for (const d of docs) {
    const t = parseZd(d.zaman_damgasi);
    if (!t) continue;
    const key = dayKey(t);
    const local = new Date(t.getTime() + PANEL_UTC_OFFSET_MS);
    const block = `${local.getUTCHours()}_${Math.floor(local.getUTCMinutes() / BLOCK_MINUTES)}`;
    if (!days.has(key)) days.set(key, new Map());
    const blocks = days.get(key);
    if (!blocks.has(block)) blocks.set(block, []);
    blocks.get(block).push(powerOf(d));
    counts.set(key, (counts.get(key) || 0) + 1);
  }

  const result = new Map();
  for (const [key, blocks] of days) {
    let blokGucToplami = 0;
    for (const powers of blocks.values()) {
      blokGucToplami += powers.reduce((a, b) => a + b, 0) / powers.length;
    }
    result.set(key, {
      enerjiKwh: (blokGucToplami * (BLOCK_MINUTES / 60)) / 1000,
      blokGucToplami,
      blokSayisi: blocks.size,
      kayitSayisi: counts.get(key),
    });
  }
  return result;
}

/**
 * Bu çalıştırmada (yeniden) hesaplanacak günleri seçer.
 * - Son [recomputeDays] tamamlanmış gün her zaman yeniden hesaplanır (geç gelen veriler için).
 * - Geçmiş doldurma: [lastDone]'dan sonraki günler, en fazla [maxBackfill] gün.
 * Bugün (henüz bitmemiş gün) asla özetlenmez; uygulama onu ham veriden hesaplar.
 *
 * @param {{today: string, firstDataDay: string|null, lastDone: string|null,
 *          recomputeDays?: number, maxBackfill?: number}} p
 * @return {string[]} artan sırada gün anahtarları
 */
function planDays({today, firstDataDay, lastDone, recomputeDays = 2, maxBackfill = 60}) {
  if (!firstDataDay) return [];
  const yesterday = addDays(today, -1);
  if (firstDataDay > yesterday) return [];

  const set = new Set();
  let cursor = lastDone ? addDays(lastDone, 1) : firstDataDay;
  if (cursor < firstDataDay) cursor = firstDataDay;
  for (let i = 0; i < maxBackfill && cursor <= yesterday; i++) {
    set.add(cursor);
    cursor = addDays(cursor, 1);
  }
  for (let i = 1; i <= recomputeDays; i++) {
    const k = addDays(today, -i);
    if (k >= firstDataDay) set.add(k);
  }
  return [...set].sort();
}

/**
 * Taranacak ham ölçüm koleksiyonlarını belirler (aynı yol iki kez işlenmez).
 * @param {Array<{id: string, eskiYol?: boolean}>} panels
 * @return {Array<{rawPath: string, summaryPath: string, statePath: string}>}
 */
function sourcesFor(panels) {
  const legacy = {
    rawPath: "sensorVerisi/olcumler/dakikalik",
    summaryPath: "sensorVerisi/olcumler/gunluk",
    statePath: "sensorVerisi/olcumler",
  };
  const out = new Map([[legacy.rawPath, legacy]]);
  for (const p of panels) {
    if (p.eskiYol) continue;
    const rawPath = `paneller/${p.id}/dakikalik`;
    out.set(rawPath, {
      rawPath,
      summaryPath: `paneller/${p.id}/gunluk`,
      statePath: `paneller/${p.id}`,
    });
  }
  return [...out.values()];
}

module.exports = {
  BLOCK_MINUTES,
  parseZd,
  dayKey,
  dayRange,
  addDays,
  powerOf,
  summarizeByDay,
  planDays,
  sourcesFor,
};
