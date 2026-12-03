/**
 * Saatlik özet ve "beklenen üretim" hesapları (saf fonksiyonlar).
 *
 * Beklenen güç donanımdan bağımsız olarak panelin kendi verisinden öğrenilir:
 *
 *   G_etkin = ışınım × (1 + γ · (panelSıcaklığı − 25))      γ = −0,004 /°C
 *   beklenenW = a · (G_etkin / 1000) ^ b
 *
 * a ve b, panelin ilk günlerindeki saatlik verilerden log-log en küçük kareler
 * ile bir kez bulunur ve sabit kalır (yeniden hesaplansaydı yavaş gelişen
 * kirlenmeyi "öğrenip" gizlerdi). Panel temizlendikten veya donanım
 * değiştikten sonra kalibrasyon sıfırlanabilir.
 *
 * b, ışınım sensörünün birimi/yeri ve yük tipi (ör. sabit direnç) yüzünden
 * güç ile ışınım arasındaki doğrusal olmayan ilişkiyi kendiliğinden karşılar.
 */

const SICAKLIK_KATSAYISI = -0.004;

const KALIBRASYON = {
  minSaat: 20, // en az bu kadar uygun saat gerekir
  gunPenceresi: 14, // son kaç günün saatleri kullanılır
  minIsinim: 150, // W/m²; düşük ışınımda oran gürültülüdür
  minKayit: 3, // bir saatin kullanılabilmesi için en az ölçüm sayısı
  aykiriLog: -0.3, // ilk uyumdan ~%26 düşük saatler (gölge, kir) ikinci uyumda atılır
  bAraligi: [0.5, 2.5],
};

const VERIM = {
  oranEsigi: 0.7, // gerçek / beklenen bunun altında
  ardisikSaat: 3, // art arda bu kadar saat
  minIsinim: 200,
  beklemeMs: 24 * 3600 * 1000,
};

const sayi = (v) => (typeof v === "number" && Number.isFinite(v) ? v : null);

function ortalama(docs, alan) {
  let t = 0;
  let n = 0;
  for (const d of docs) {
    const v = sayi(d[alan]);
    if (v !== null) {
      t += v;
      n++;
    }
  }
  return n ? t / n : null;
}

/**
 * Bir saatin ölçümlerinden özet çıkarır.
 * @param {Array<object>} docs dakikalik belgeleri
 * @return {{kayit:number, ortGuc:?number, ortIsinim:?number, ortPanelSic:?number,
 *   ortOrtamSic:?number, ortNem:?number, enerjiKwh:?number}}
 */
function saatlikOzet(docs) {
  const ortGuc = ortalama(docs, "guc");
  return {
    kayit: docs.length,
    ortGuc,
    ortIsinim: ortalama(docs, "isinim"),
    ortPanelSic: ortalama(docs, "panel_sicaklik"),
    ortOrtamSic: ortalama(docs, "ortam_sicaklik"),
    ortNem: ortalama(docs, "ortam_nem"),
    // Saatin ortalama gücü × 1 saat
    enerjiKwh: ortGuc === null ? null : Math.max(0, ortGuc) / 1000,
  };
}

function etkinIsinim(isinim, panelSic) {
  const t = sayi(panelSic);
  const carpan = t === null ? 1 : 1 + SICAKLIK_KATSAYISI * (t - 25);
  return isinim * carpan;
}

/**
 * @param {{ortIsinim:?number, ortPanelSic:?number}} ozet
 * @param {{a:number, b:number}|undefined} kalibrasyon
 * @return {?number} beklenen ortalama güç (W); kalibrasyon veya ışınım yoksa null
 */
function beklenenGuc(ozet, kalibrasyon) {
  const g = sayi(ozet.ortIsinim);
  if (g === null || !kalibrasyon || sayi(kalibrasyon.a) === null || sayi(kalibrasyon.b) === null) return null;
  const ge = etkinIsinim(g, ozet.ortPanelSic);
  if (ge <= 0) return 0;
  return kalibrasyon.a * Math.pow(ge / 1000, kalibrasyon.b);
}

function uygunSaatler(saatler) {
  return saatler.filter((s) =>
    (s.kayit || 0) >= KALIBRASYON.minKayit &&
    sayi(s.ortIsinim) !== null && s.ortIsinim >= KALIBRASYON.minIsinim &&
    sayi(s.ortGuc) !== null && s.ortGuc > 0);
}

function logUyum(noktalar) {
  const n = noktalar.length;
  const mx = noktalar.reduce((t, p) => t + p.x, 0) / n;
  const my = noktalar.reduce((t, p) => t + p.y, 0) / n;
  let sxx = 0;
  let sxy = 0;
  for (const p of noktalar) {
    sxx += (p.x - mx) ** 2;
    sxy += (p.x - mx) * (p.y - my);
  }
  // Işınım neredeyse sabitse eğim belirsizdir: doğrusal ilişki (b=1) varsayılır
  const b = sxx > 1e-6 ? sxy / sxx : 1;
  const [bMin, bMax] = KALIBRASYON.bAraligi;
  const bk = Math.min(bMax, Math.max(bMin, b));
  const loga = my - bk * mx;
  return {loga, b: bk};
}

/**
 * Saatlik özetlerden kalibrasyon katsayılarını bulur.
 * @param {Array<object>} saatler saatlikOzet çıktıları (+ ortPanelSic)
 * @return {?{a:number, b:number, n:number, r2:number}} yeterli veri yoksa null
 */
function kalibrasyonHesapla(saatler) {
  const uygun = uygunSaatler(saatler);
  if (uygun.length < KALIBRASYON.minSaat) return null;
  let noktalar = uygun.map((s) => ({
    x: Math.log(etkinIsinim(s.ortIsinim, s.ortPanelSic) / 1000),
    y: Math.log(s.ortGuc),
  })).filter((p) => Number.isFinite(p.x) && Number.isFinite(p.y));
  if (noktalar.length < KALIBRASYON.minSaat) return null;

  let uyum = logUyum(noktalar);
  const temiz = noktalar.filter((p) => p.y - (uyum.loga + uyum.b * p.x) >= KALIBRASYON.aykiriLog);
  if (temiz.length >= KALIBRASYON.minSaat) {
    noktalar = temiz;
    uyum = logUyum(noktalar);
  }
  const my = noktalar.reduce((t, p) => t + p.y, 0) / noktalar.length;
  let ssRes = 0;
  let ssTot = 0;
  for (const p of noktalar) {
    ssRes += (p.y - (uyum.loga + uyum.b * p.x)) ** 2;
    ssTot += (p.y - my) ** 2;
  }
  return {
    a: Math.exp(uyum.loga),
    b: uyum.b,
    n: noktalar.length,
    r2: ssTot > 0 ? 1 - ssRes / ssTot : 0,
  };
}

/** Kalibrasyon için kaç uygun saat toplandığı (uygulamada ilerleme göstermek için). */
function uygunSaatSayisi(saatler) {
  return uygunSaatler(saatler).length;
}

/**
 * Son saatlerde verim art arda düşük mü?
 * @param {Array<{oran:?number, ortIsinim:?number}>} sonSaatler yeniden eskiye sıralı
 * @param {{uyariDurumu?: object}} panel
 * @param {number} nowMs
 * @return {?{kategori:string, tip:string, baslik:string, mesaj:string}}
 */
function verimUyarisi(sonSaatler, panel, nowMs) {
  const son = (panel && panel.uyariDurumu && panel.uyariDurumu.toz_pisleme) || 0;
  if (nowMs - son < VERIM.beklemeMs) return null;
  const pencere = sonSaatler.slice(0, VERIM.ardisikSaat);
  if (pencere.length < VERIM.ardisikSaat) return null;
  const hepsiDusuk = pencere.every((s) =>
    sayi(s.oran) !== null && s.oran < VERIM.oranEsigi &&
    sayi(s.ortIsinim) !== null && s.ortIsinim >= VERIM.minIsinim);
  if (!hepsiDusuk) return null;
  const ort = pencere.reduce((t, s) => t + s.oran, 0) / pencere.length;
  return {
    kategori: "toz_pisleme",
    tip: "uyari",
    baslik: "Verim düşük",
    mesaj: `Son ${VERIM.ardisikSaat} saattir üretim beklenenin %${Math.round(ort * 100)}'i. ` +
      "Panel kirli, gölgede veya hizası bozuk olabilir.",
  };
}

module.exports = {
  SICAKLIK_KATSAYISI,
  KALIBRASYON,
  VERIM,
  saatlikOzet,
  etkinIsinim,
  beklenenGuc,
  kalibrasyonHesapla,
  uygunSaatSayisi,
  verimUyarisi,
};
