/**
 * ESP32 cihazları, ölçüm doğrulama, uyarı kuralları ve kayıt için saf yardımcılar
 * (Firebase'e bağımlı değildir; birim testlenebilir).
 */
const crypto = require("crypto");

/** Cihaz kimliği: harf, rakam, "-" ve "_"; 4-40 karakter (ör. "SOLAR-A1B2C3"). */
const CIHAZ_ID_RE = /^[A-Za-z0-9_-]{4,40}$/;

/** Kullanıcı adı: küçük harf, rakam, ".", "_", "-"; 3-30 karakter. */
const KULLANICI_ADI_RE = /^[a-z0-9._-]{3,30}$/;

/** Kullanıcı adları Firebase Auth'ta bu alan adıyla e-posta olarak saklanır (uygulamadaki ile aynı). */
const KULLANICI_EMAIL_DOMAIN = "solarapp.local";

const MIN_ANAHTAR = 16;
const MIN_ESLESTIRME_KODU = 6;
const MIN_SIFRE = 6;

/** Tek istekte kabul edilen en fazla ölçüm (ESP32 çevrimdışıyken biriktirdikleri). */
const MAX_TOPLU_OLCUM = 200;

/** Cihaz saatine güvenilen aralık: en fazla 7 gün geçmiş, 5 dakika gelecek. */
const MAX_GECMIS_MS = 7 * 24 * 3600 * 1000;
const MAX_GELECEK_MS = 5 * 60 * 1000;

/** Aynı türden uyarı en fazla bu sıklıkta üretilir. */
const UYARI_BEKLEME_MS = 6 * 3600 * 1000;

/** Bu süre boyunca ölçüm gelmezse "veri kesintisi" uyarısı üretilir. */
const KESINTI_ESIGI_MS = 30 * 60 * 1000;

/**
 * Üretim durdu: ışınım bu değerin üstündeyken güç, beklenen gücün
 * (kapasiteW × ışınım / 1000) bu oranının altında. Kapasite bilinmiyorsa
 * mutlak alt sınır kullanılır (1-2 W'lık küçük paneller için de güvenli).
 */
const URETIM_DURDU_ISINIM = 200;
const URETIM_DURDU_ORAN = 0.1;
const URETIM_DURDU_GUC_KAPASITESIZ = 0.02;

/** Panel kapasitesi (W) için kabul edilen aralık. */
const KAPASITE_ARALIGI = [0.1, 1000000];

/** Kapasite geçerliyse sayı, değilse null. */
function kapasiteW(v) {
  return typeof v === "number" && Number.isFinite(v) && v >= KAPASITE_ARALIGI[0] && v <= KAPASITE_ARALIGI[1] ? v : null;
}

/** Işınıma göre "üretim durdu" sayılacak güç eşiği (W). */
function uretimDurduEsigi(isinim, kapasite) {
  const k = kapasiteW(kapasite);
  return k === null ? URETIM_DURDU_GUC_KAPASITESIZ : k * (isinim / 1000) * URETIM_DURDU_ORAN;
}

/** Eşleştirme kodu yanlış girilince kilitlenme. */
const MAX_HATALI_DENEME = 10;
const KILIT_SURESI_MS = 60 * 60 * 1000;

/**
 * Sayısal alan tanımları: [alt sınır, üst sınır, zorunlu mu].
 * Sınır dışı değerler sensör hatası kabul edilip ölçüm reddedilir.
 */
const OLCUM_ALANLARI = {
  akim: [-100, 100, true],
  gerilim: [0, 1000, true],
  guc: [-100, 100000, false],
  isinim: [0, 2000, false],
  panel_sicaklik: [-50, 120, false],
  ortam_sicaklik: [-50, 80, false],
  ortam_nem: [0, 100, false],
};

/** @param {string} s @return {string} SHA-256 (hex) */
function hash(s) {
  return crypto.createHash("sha256").update(String(s), "utf8").digest("hex");
}

/**
 * Zamanlama saldırılarına dayanıklı karşılaştırma: [secret]'ın özeti [expectedHash] ile aynı mı?
 * @param {string} secret
 * @param {string} expectedHash
 * @return {boolean}
 */
function matchesHash(secret, expectedHash) {
  if (typeof secret !== "string" || typeof expectedHash !== "string") return false;
  const a = Buffer.from(hash(secret), "hex");
  const b = Buffer.from(expectedHash, "hex");
  return a.length === b.length && crypto.timingSafeEqual(a, b);
}

/** @param {*} id @return {boolean} */
function isValidCihazId(id) {
  return typeof id === "string" && CIHAZ_ID_RE.test(id);
}

/**
 * Kullanıcı adını normalleştirir (boşluk kırpma, küçük harf). Geçersizse null.
 * @param {*} ad
 * @return {string|null}
 */
function normalizeKullaniciAdi(ad) {
  if (typeof ad !== "string") return null;
  const n = ad.trim().toLowerCase();
  return KULLANICI_ADI_RE.test(n) ? n : null;
}

/** @param {string} kullaniciAdi normalleştirilmiş @return {string} */
function emailFor(kullaniciAdi) {
  return `${kullaniciAdi}@${KULLANICI_EMAIL_DOMAIN}`;
}

/**
 * İstek gövdesinden ölçüm listesini çıkarır: tekil ölçüm ya da {olcumler: [...]}.
 * @param {*} body
 * @return {{olcumler: object[]}|{hata: string}}
 */
function parseOlcumListesi(body) {
  if (!body || typeof body !== "object") return {hata: "Gövde JSON nesnesi olmalı."};
  const list = Array.isArray(body.olcumler) ? body.olcumler : [body];
  if (list.length === 0) return {hata: "Ölçüm yok."};
  if (list.length > MAX_TOPLU_OLCUM) return {hata: `Tek istekte en fazla ${MAX_TOPLU_OLCUM} ölçüm gönderilebilir.`};
  return {olcumler: list};
}

/**
 * Tek bir ölçümü doğrular ve Firestore'a yazılacak biçime getirir.
 * Cihaz saati ([zaman], epoch saniye veya ms) makul aralıktaysa kullanılır;
 * yoksa veya saat ayarlı değilse sunucu zamanı kullanılır.
 *
 * @param {object} raw
 * @param {number} nowMs
 * @return {{olcum: object}|{hata: string}}
 */
function validateOlcum(raw, nowMs) {
  if (!raw || typeof raw !== "object") return {hata: "Ölçüm nesne olmalı."};
  const olcum = {};
  for (const [alan, [min, max, zorunlu]] of Object.entries(OLCUM_ALANLARI)) {
    const v = raw[alan];
    if (v === undefined || v === null) {
      if (zorunlu) return {hata: `'${alan}' alanı zorunlu.`};
      continue;
    }
    if (typeof v !== "number" || !Number.isFinite(v)) return {hata: `'${alan}' sayı olmalı.`};
    if (v < min || v > max) return {hata: `'${alan}' değeri (${v}) ${min}..${max} aralığı dışında.`};
    olcum[alan] = Math.round(v * 1000) / 1000;
  }
  if (olcum.guc === undefined) {
    olcum.guc = Math.round(olcum.akim * olcum.gerilim * 1000) / 1000;
  }

  let zamanMs = nowMs;
  if (typeof raw.zaman === "number" && Number.isFinite(raw.zaman) && raw.zaman > 0) {
    const ms = raw.zaman > 1e12 ? raw.zaman : raw.zaman * 1000;
    if (ms >= nowMs - MAX_GECMIS_MS && ms <= nowMs + MAX_GELECEK_MS) zamanMs = Math.round(ms);
  }
  olcum.zamanMs = zamanMs;
  return {olcum};
}

/**
 * Bir cihazın ilk ölçümüyle kendini kaydetmesi için gereken alanları doğrular.
 * @param {string} anahtar
 * @param {*} eslestirmeKodu
 * @return {string|null} hata mesajı ya da null
 */
function validateIlkKayit(anahtar, eslestirmeKodu) {
  if (typeof anahtar !== "string" || anahtar.length < MIN_ANAHTAR) {
    return `Cihaz anahtarı en az ${MIN_ANAHTAR} karakter olmalı.`;
  }
  if (typeof eslestirmeKodu !== "string" || eslestirmeKodu.length < MIN_ESLESTIRME_KODU) {
    return `İlk bağlantıda en az ${MIN_ESLESTIRME_KODU} karakterlik 'eslestirmeKodu' gönderilmeli.`;
  }
  return null;
}

/**
 * Son ölçüme göre üretilecek uyarıları belirler (bekleme süresine uyarak).
 *
 * @param {object} olcum validateOlcum çıktısı
 * @param {{kapasiteW?: number, esikler?: {gerilimMin?: number, gerilimMax?: number}, uyariDurumu?: object}} panel
 * @param {number} nowMs
 * @return {Array<{kategori: string, tip: string, baslik: string, mesaj: string}>}
 */
function uyarilariBelirle(olcum, panel, nowMs) {
  const durum = (panel && panel.uyariDurumu) || {};
  const esikler = (panel && panel.esikler) || {};
  const uygun = (kategori) => !(typeof durum[kategori] === "number" && nowMs - durum[kategori] < UYARI_BEKLEME_MS);
  const out = [];

  if (typeof olcum.isinim === "number" && olcum.isinim >= URETIM_DURDU_ISINIM &&
      olcum.guc < uretimDurduEsigi(olcum.isinim, panel && panel.kapasiteW) && uygun("uretim_durdu")) {
    out.push({
      kategori: "uretim_durdu",
      tip: "kritik",
      baslik: "Üretim durdu",
      mesaj: `Işınım ${olcum.isinim} W/m² olmasına rağmen panel güç üretmiyor (${olcum.guc} W).`,
    });
  }
  if (typeof esikler.gerilimMin === "number" && olcum.gerilim < esikler.gerilimMin && uygun("gerilim_dusuk")) {
    out.push({
      kategori: "gerilim_dusuk",
      tip: "uyari",
      baslik: "Gerilim düşük",
      mesaj: `Gerilim ${olcum.gerilim} V (alt sınır ${esikler.gerilimMin} V).`,
    });
  }
  if (typeof esikler.gerilimMax === "number" && olcum.gerilim > esikler.gerilimMax && uygun("gerilim_yuksek")) {
    out.push({
      kategori: "gerilim_yuksek",
      tip: "uyari",
      baslik: "Gerilim yüksek",
      mesaj: `Gerilim ${olcum.gerilim} V (üst sınır ${esikler.gerilimMax} V).`,
    });
  }
  return out;
}

/**
 * Veri kesintisi uyarısı gerekip gerekmediği: son ölçüm eşikten eskiyse ve bu kesinti
 * için daha önce uyarı üretilmediyse (uyarı zamanı son ölçümden önceyse) true.
 *
 * @param {{sonOlcumMs?: number, uyariDurumu?: object}} panel
 * @param {number} nowMs
 * @return {boolean}
 */
function kesintiUyarisiGerekli(panel, nowMs) {
  const son = panel && panel.sonOlcumMs;
  if (typeof son !== "number") return false;
  if (nowMs - son < KESINTI_ESIGI_MS) return false;
  const onceki = panel.uyariDurumu && panel.uyariDurumu.baglanti;
  return !(typeof onceki === "number" && onceki >= son);
}

/**
 * Eşleştirme kodu denemesi için kilit durumu.
 * @param {{hataliDeneme?: number, kilitBitis?: number}} cihaz
 * @param {number} nowMs
 * @return {boolean}
 */
function kilitliMi(cihaz, nowMs) {
  return typeof cihaz.kilitBitis === "number" && cihaz.kilitBitis > nowMs;
}

/**
 * Hatalı denemeden sonra cihaz belgesine yazılacak alanlar.
 * @param {{hataliDeneme?: number}} cihaz
 * @param {number} nowMs
 * @return {{hataliDeneme: number, kilitBitis?: number}}
 */
function hataliDenemeGuncellemesi(cihaz, nowMs) {
  const sayi = (cihaz.hataliDeneme || 0) + 1;
  return sayi >= MAX_HATALI_DENEME ?
    {hataliDeneme: 0, kilitBitis: nowMs + KILIT_SURESI_MS} :
    {hataliDeneme: sayi};
}

/**
 * Kayıt formunu doğrular.
 * @param {*} data
 * @return {{kullaniciAdi: string, sifre: string, cihazId: string, eslestirmeKodu: string}|{hata: string}}
 */
function validateKayit(data) {
  const d = data || {};
  const kullaniciAdi = normalizeKullaniciAdi(d.kullaniciAdi);
  if (!kullaniciAdi) {
    return {hata: "Kullanıcı adı 3-30 karakter olmalı; yalnızca küçük harf, rakam, '.', '_' ve '-' içerebilir."};
  }
  if (typeof d.sifre !== "string" || d.sifre.length < MIN_SIFRE) return {hata: `Şifre en az ${MIN_SIFRE} karakter olmalı.`};
  const eslesme = validateEslesme(d);
  if (eslesme.hata) return eslesme;
  return {kullaniciAdi, sifre: d.sifre, ...eslesme};
}

/**
 * Cihaz ID ve eşleştirme kodunu doğrular.
 * @param {*} data
 * @return {{cihazId: string, eslestirmeKodu: string}|{hata: string}}
 */
function validateEslesme(data) {
  const d = data || {};
  const cihazId = typeof d.cihazId === "string" ? d.cihazId.trim() : d.cihazId;
  if (!isValidCihazId(cihazId)) return {hata: "Geçersiz cihaz ID."};
  if (typeof d.eslestirmeKodu !== "string" || d.eslestirmeKodu.trim().length < MIN_ESLESTIRME_KODU) {
    return {hata: "Geçersiz eşleştirme kodu."};
  }
  return {cihazId, eslestirmeKodu: d.eslestirmeKodu.trim()};
}

module.exports = {
  KULLANICI_EMAIL_DOMAIN,
  MAX_TOPLU_OLCUM,
  UYARI_BEKLEME_MS,
  KESINTI_ESIGI_MS,
  MAX_HATALI_DENEME,
  hash,
  matchesHash,
  isValidCihazId,
  normalizeKullaniciAdi,
  emailFor,
  kapasiteW,
  uretimDurduEsigi,
  parseOlcumListesi,
  validateOlcum,
  validateIlkKayit,
  uyarilariBelirle,
  kesintiUyarisiGerekli,
  kilitliMi,
  hataliDenemeGuncellemesi,
  validateKayit,
  validateEslesme,
};
