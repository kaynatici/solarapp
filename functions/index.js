const {setGlobalOptions} = require("firebase-functions");
const {onDocumentCreated} = require("firebase-functions/v2/firestore");
const {onSchedule} = require("firebase-functions/v2/scheduler");
const {onRequest, onCall, HttpsError} = require("firebase-functions/v2/https");
const {logger} = require("firebase-functions");
const {initializeApp} = require("firebase-admin/app");
const {getFirestore, FieldValue, FieldPath, Timestamp} = require("firebase-admin/firestore");
const {getMessaging} = require("firebase-admin/messaging");
const {getAuth} = require("firebase-admin/auth");

const {
  LEGACY_PANEL_ID,
  collectTokens,
  buildMessage,
  chunk,
  findInvalidTokens,
} = require("./bildirim");
const ozet = require("./ozet");
const cihaz = require("./cihaz");
const beklenen = require("./beklenen");

// Bölge Firestore veritabanıyla aynı olmalı (kurulumda europe-west1 seçilir).
// Konteyner limitleri maliyet kontrolü için belirlendi.
setGlobalOptions({region: "europe-west1", maxInstances: 10});

initializeApp();
const db = getFirestore();

/** Firestore `in` sorgusunun tek seferde kabul ettiği en fazla değer. */
const IN_QUERY_LIMIT = 30;

/**
 * Bildirimi alacak kullanıcı belgelerini döner.
 * - Yeni yapı: panelin `uyeUidler` listesindeki kullanıcılar.
 * - Eski yapı (kök `bildirimler`): tüm yetkili kullanıcılar (kurallardaki isAuthorized ile aynı).
 *
 * @param {string} panelId
 * @return {Promise<Array<{id: string, data: object}>>}
 */
async function recipientsFor(panelId) {
  if (panelId === LEGACY_PANEL_ID) {
    const snap = await db.collection("kullanicilar").where("yetkili", "==", true).get();
    return snap.docs.map((d) => ({id: d.id, data: d.data()}));
  }

  const panel = await db.collection("paneller").doc(panelId).get();
  const uids = panel.exists ? (panel.get("uyeUidler") || []) : [];
  const users = [];
  for (const part of chunk(uids, IN_QUERY_LIMIT)) {
    const snap = await db.collection("kullanicilar")
        .where(FieldPath.documentId(), "in", part)
        .get();
    users.push(...snap.docs.map((d) => ({id: d.id, data: d.data()})));
  }
  return users;
}

/**
 * Yeni bir bildirim belgesi için ilgili panelin yetkili üyelerine push gönderir
 * ve geçersizleşmiş token'ları kullanıcı belgelerinden temizler.
 *
 * @param {string} panelId
 * @param {string} docId
 * @param {object} data
 */
async function notify(panelId, docId, data) {
  const message = buildMessage(data, panelId, docId);
  if (!message) {
    logger.info("Bildirim okundu olarak oluşturulmuş, gönderilmiyor.", {panelId, docId});
    return;
  }

  const recipients = collectTokens(await recipientsFor(panelId));
  if (recipients.length === 0) {
    logger.info("Bildirim gönderilecek cihaz yok.", {panelId, docId});
    return;
  }

  let sent = 0;
  const invalid = [];
  for (const batch of chunk(recipients)) {
    const response = await getMessaging().sendEachForMulticast({
      ...message,
      tokens: batch.map((r) => r.token),
    });
    sent += response.successCount;
    invalid.push(...findInvalidTokens(batch, response));
  }

  await Promise.all(invalid.map(({uid, token}) =>
    db.collection("kullanicilar").doc(uid).update({
      fcmTokenlar: FieldValue.arrayRemove(token),
    }).catch((e) => logger.warn("Geçersiz token silinemedi", {uid, error: e.message})),
  ));

  logger.info("Bildirim gönderildi.", {
    panelId, docId, cihaz: recipients.length, basarili: sent, gecersiz: invalid.length,
  });
}

/** Panel bazlı uyarılar: paneller/{panelId}/bildirimler/{docId} */
exports.panelBildirimiGonder = onDocumentCreated(
    "paneller/{panelId}/bildirimler/{docId}",
    async (event) => {
      if (!event.data) return;
      await notify(event.params.panelId, event.params.docId, event.data.data());
    },
);

/** Eski tek-panel yapısı: kökteki bildirimler/{docId} (fonksiyon adı dağıtım uyumluluğu için korunur). */
exports.sendNotificationOnNewAlert = onDocumentCreated(
    "bildirimler/{docId}",
    async (event) => {
      if (!event.data) return;
      await notify(LEGACY_PANEL_ID, event.params.docId, event.data.data());
    },
);

// ---------------------------------------------------------------------------
// Günlük enerji özetleri
// ---------------------------------------------------------------------------

/**
 * Ham koleksiyondaki zaman damgası biçimini ve ilk verinin gününü bulur.
 * @param {string} rawPath
 * @return {Promise<{toQuery: function(Date): *, firstDay: string}|null>}
 */
async function inspectRaw(rawPath) {
  const snap = await db.collection(rawPath).orderBy("zaman_damgasi").limit(1).get();
  if (snap.empty) return null;
  const raw = snap.docs[0].get("zaman_damgasi");
  const first = ozet.parseZd(raw);
  if (!first) return null;

  let toQuery = (d) => Timestamp.fromDate(d);
  if (typeof raw === "number") {
    toQuery = raw > 1e12 ? (d) => d.getTime() : (d) => Math.floor(d.getTime() / 1000);
  }
  return {toQuery, firstDay: ozet.dayKey(first)};
}

/**
 * Tek bir ham koleksiyon için planlanan günlerin özetlerini yazar.
 * @param {{rawPath: string, summaryPath: string, statePath: string}} source
 * @param {string} today
 */
async function summarizeSource(source, today) {
  const info = await inspectRaw(source.rawPath);
  if (!info) return;

  const stateRef = db.doc(source.statePath);
  const state = await stateRef.get();
  const lastDone = state.exists ? (state.get("ozetSonGun") || null) : null;

  const days = ozet.planDays({today, firstDataDay: info.firstDay, lastDone});
  if (days.length === 0) return;

  const batch = db.batch();
  for (const key of days) {
    const {start, end} = ozet.dayRange(key);
    const snap = await db.collection(source.rawPath)
        .where("zaman_damgasi", ">=", info.toQuery(start))
        .where("zaman_damgasi", "<", info.toQuery(end))
        .get();
    const summary = ozet.summarizeByDay(snap.docs.map((d) => d.data())).get(key) ||
        {enerjiKwh: 0, blokGucToplami: 0, blokSayisi: 0, kayitSayisi: 0};
    batch.set(db.collection(source.summaryPath).doc(key), {
      ...summary,
      gun: key,
      guncellenme: FieldValue.serverTimestamp(),
    });
  }
  const newest = days[days.length - 1];
  if (!lastDone || newest > lastDone) {
    batch.set(stateRef, {ozetSonGun: newest}, {merge: true});
  }
  await batch.commit();
  logger.info("Günlük özetler yazıldı.", {kaynak: source.rawPath, gunler: days.length, ilk: days[0], son: newest});
}

/**
 * Her 6 saatte bir: tüm paneller için tamamlanmış günlerin özetlerini yazar.
 * İlk çalıştırmalarda geçmiş, her seferinde en fazla 60 gün olmak üzere geriye doğru doldurulur.
 */
exports.gunlukOzetleriGuncelle = onSchedule(
    {schedule: "every 6 hours", timeZone: "Europe/Istanbul", timeoutSeconds: 540},
    async () => {
      const panels = await db.collection("paneller").get();
      const sources = ozet.sourcesFor(panels.docs.map((d) => ({id: d.id, eskiYol: d.get("eskiYol") === true})));
      const today = ozet.dayKey(new Date());
      for (const source of sources) {
        try {
          await summarizeSource(source, today);
        } catch (e) {
          logger.error("Özet hesaplanamadı", {kaynak: source.rawPath, error: e.message});
        }
      }
    },
);

// ---------------------------------------------------------------------------
// ESP32 ölçüm alma
// ---------------------------------------------------------------------------

/**
 * Bir panel için uyarı bildirimleri yazar ve uyarı zamanlarını günceller (batch'e ekler).
 * @param {FirebaseFirestore.WriteBatch} batch
 * @param {string} panelId
 * @param {Array<{kategori: string, tip: string, baslik: string, mesaj: string}>} uyarilar
 * @param {number} nowMs
 */
function uyarilariYaz(batch, panelId, uyarilar, nowMs) {
  const panelRef = db.doc(`paneller/${panelId}`);
  for (const u of uyarilar) {
    batch.set(panelRef.collection("bildirimler").doc(), {
      ...u,
      okundu: false,
      zaman_damgasi: Timestamp.fromMillis(nowMs),
    });
    batch.update(panelRef, {[`uyariDurumu.${u.kategori}`]: nowMs});
  }
}

/**
 * ESP32'den ölçüm alır.
 *
 *   POST https://europe-west1-<proje>.cloudfunctions.net/olcumGonder
 *   X-Cihaz-Id: SOLAR-A1B2C3
 *   Authorization: Bearer <cihaz anahtarı>
 *   {"akim": 1.2, "gerilim": 18.4, "isinim": 640, ...}           tek ölçüm
 *   {"olcumler": [{..., "zaman": 1735462800}, ...]}              toplu (en fazla 200)
 *
 * Bilinmeyen bir cihaz ilk isteğinde gövdede "eslestirmeKodu" (ve isteğe bağlı
 * "ad", "enlem", "boylam", "aralikDk") göndererek kendini ve panelini kaydeder;
 * anahtar ve kod yalnızca özet (SHA-256) olarak saklanır.
 */
exports.olcumGonder = onRequest(async (req, res) => {
  if (req.method !== "POST") {
    res.status(405).json({hata: "Yalnızca POST."});
    return;
  }
  const cihazId = req.get("X-Cihaz-Id");
  const authHeader = req.get("Authorization") || "";
  const anahtar = authHeader.startsWith("Bearer ") ? authHeader.slice(7) : "";
  if (!cihaz.isValidCihazId(cihazId) || !anahtar) {
    res.status(401).json({hata: "X-Cihaz-Id ve Authorization: Bearer <anahtar> başlıkları gerekli."});
    return;
  }

  const body = req.body || {};
  const liste = cihaz.parseOlcumListesi(body);
  if (liste.hata) {
    res.status(400).json({hata: liste.hata});
    return;
  }

  const nowMs = Date.now();
  const gecerli = [];
  const red = [];
  liste.olcumler.forEach((raw, i) => {
    const r = cihaz.validateOlcum(raw, nowMs);
    if (r.hata) red.push({sira: i, hata: r.hata});
    else gecerli.push(r.olcum);
  });
  if (gecerli.length === 0) {
    res.status(400).json({hata: "Geçerli ölçüm yok.", red});
    return;
  }

  const cihazRef = db.doc(`cihazlar/${cihazId}`);
  let sonuc;
  try {
    sonuc = await db.runTransaction(async (tx) => {
      const c = await tx.get(cihazRef);
      if (c.exists) {
        if (!cihaz.matchesHash(anahtar, c.get("anahtarHash"))) return {durum: 401};
        const panelId = c.get("panelId");
        const panel = await tx.get(db.doc(`paneller/${panelId}`));
        return {durum: 200, panelId, panel: panel.data() || {}, yeni: false};
      }
      const hata = cihaz.validateIlkKayit(anahtar, body.eslestirmeKodu);
      if (hata) return {durum: 403, hata};
      const panelId = cihazId;
      const num = (v) => (typeof v === "number" && Number.isFinite(v) ? v : 0);
      tx.set(cihazRef, {
        anahtarHash: cihaz.hash(anahtar),
        eslestirmeKoduHash: cihaz.hash(String(body.eslestirmeKodu).trim()),
        panelId,
        olusturmaTarihi: FieldValue.serverTimestamp(),
      });
      tx.set(db.doc(`paneller/${panelId}`), {
        ad: typeof body.ad === "string" && body.ad.trim() ? body.ad.trim().slice(0, 60) : cihazId,
        enlem: num(body.enlem),
        boylam: num(body.boylam),
        birimFiyat: num(body.birimFiyat),
        olcumAraligiDk: Math.max(1, Math.min(60, Math.round(num(body.aralikDk)) || 10)),
        kapasiteW: cihaz.kapasiteW(body.kapasiteW),
        uyeUidler: [],
        cihazId,
        olusturmaTarihi: FieldValue.serverTimestamp(),
      });
      return {durum: 200, panelId, panel: {}, yeni: true};
    });
  } catch (e) {
    logger.error("Ölçüm işlemi başarısız", {cihazId, error: e.message});
    res.status(500).json({hata: "Sunucu hatası."});
    return;
  }

  if (sonuc.durum === 401) {
    logger.warn("Hatalı cihaz anahtarı", {cihazId});
    res.status(401).json({hata: "Cihaz anahtarı hatalı."});
    return;
  }
  if (sonuc.durum === 403) {
    res.status(403).json({hata: sonuc.hata});
    return;
  }

  const panelRef = db.doc(`paneller/${sonuc.panelId}`);
  const batch = db.batch();
  for (const o of gecerli) {
    const {zamanMs, ...alanlar} = o;
    batch.set(panelRef.collection("dakikalik").doc(), {
      ...alanlar,
      zaman_damgasi: Timestamp.fromMillis(zamanMs),
    });
  }
  // Kapasite ilk kayıttan sonra eklendiyse (veya değiştiyse) panele işlenir
  const yeniKapasite = cihaz.kapasiteW(body.kapasiteW);
  if (!sonuc.yeni && yeniKapasite !== null && sonuc.panel.kapasiteW !== yeniKapasite) {
    batch.update(panelRef, {kapasiteW: yeniKapasite});
    sonuc.panel.kapasiteW = yeniKapasite;
  }
  const enSon = gecerli.reduce((a, b) => (b.zamanMs >= a.zamanMs ? b : a));
  const oncekiSon = sonuc.panel.sonOlcumMs || 0;
  if (enSon.zamanMs > oncekiSon) {
    batch.update(panelRef, {sonOlcum: Timestamp.fromMillis(enSon.zamanMs), sonOlcumMs: enSon.zamanMs});
    // Uyarılar yalnızca gerçekten yeni olan ölçüm için değerlendirilir (eski toplu veriler için değil).
    if (nowMs - enSon.zamanMs < cihaz.KESINTI_ESIGI_MS) {
      uyarilariYaz(batch, sonuc.panelId, cihaz.uyarilariBelirle(enSon, sonuc.panel, nowMs), nowMs);
    }
  }
  await batch.commit();

  res.status(200).json({kabul: gecerli.length, red, panelId: sonuc.panelId, yeniCihaz: sonuc.yeni});
});

/** Her 15 dakikada bir: 30 dakikadır veri göndermeyen paneller için "veri kesintisi" uyarısı. */
exports.veriKesintisiKontrol = onSchedule(
    {schedule: "every 15 minutes", timeZone: "Europe/Istanbul"},
    async () => {
      const nowMs = Date.now();
      const snap = await db.collection("paneller")
          .where("sonOlcumMs", "<", nowMs - cihaz.KESINTI_ESIGI_MS)
          .get();
      const batch = db.batch();
      let sayi = 0;
      for (const doc of snap.docs) {
        const panel = doc.data();
        if (!cihaz.kesintiUyarisiGerekli(panel, nowMs)) continue;
        const dk = Math.round((nowMs - panel.sonOlcumMs) / 60000);
        uyarilariYaz(batch, doc.id, [{
          kategori: "baglanti",
          tip: "hata",
          baslik: "Veri gelmiyor",
          mesaj: `${panel.ad || doc.id} cihazından ${dk} dakikadır ölçüm gelmiyor.`,
        }], nowMs);
        sayi++;
      }
      if (sayi > 0) await batch.commit();
      logger.info("Veri kesintisi kontrolü", {incelenen: snap.size, uyari: sayi});
    },
);

// ---------------------------------------------------------------------------
// Kayıt ve cihaz eşleştirme
// ---------------------------------------------------------------------------

/**
 * Cihazın eşleştirme kodunu doğrular; hatalı denemeleri sayar ve gerekirse kilitler.
 * @param {string} cihazId
 * @param {string} kod
 * @return {Promise<string>} panelId
 */
async function eslesmeDogrula(cihazId, kod) {
  const ref = db.doc(`cihazlar/${cihazId}`);
  const sonuc = await db.runTransaction(async (tx) => {
    const c = await tx.get(ref);
    if (!c.exists) return {hata: "yok"};
    const data = c.data();
    const nowMs = Date.now();
    if (cihaz.kilitliMi(data, nowMs)) return {hata: "kilitli"};
    if (!cihaz.matchesHash(kod, data.eslestirmeKoduHash)) {
      tx.update(ref, cihaz.hataliDenemeGuncellemesi(data, nowMs));
      return {hata: "kod"};
    }
    if (data.hataliDeneme) tx.update(ref, {hataliDeneme: 0});
    return {panelId: data.panelId};
  });
  if (sonuc.hata === "yok") {
    throw new HttpsError("not-found",
        "Bu cihaz henüz tanımlı değil. ESP32'yi açın ve ilk ölçümü göndermesini bekleyin.");
  }
  if (sonuc.hata === "kilitli") {
    throw new HttpsError("resource-exhausted", "Çok fazla hatalı deneme. Bir saat sonra tekrar deneyin.");
  }
  if (sonuc.hata === "kod") throw new HttpsError("permission-denied", "Eşleştirme kodu hatalı.");
  return sonuc.panelId;
}

/**
 * Cihaz ID + eşleştirme kodu ile yeni hesap açar. Kod doğruysa hesap yetkili olarak
 * oluşturulur ve panel hesaba bağlanır; yönetici onayı gerekmez.
 * Giriş, uygulamada kullanıcı adından türetilen e-posta ile yapılır (bkz. cihaz.emailFor).
 */
exports.kayitOl = onCall(async (request) => {
  const v = cihaz.validateKayit(request.data);
  if (v.hata) throw new HttpsError("invalid-argument", v.hata);

  const panelId = await eslesmeDogrula(v.cihazId, v.eslestirmeKodu);

  let user;
  try {
    user = await getAuth().createUser({
      email: cihaz.emailFor(v.kullaniciAdi),
      password: v.sifre,
      displayName: v.kullaniciAdi,
    });
  } catch (e) {
    if (e.code === "auth/email-already-exists") {
      throw new HttpsError("already-exists", "Bu kullanıcı adı alınmış.");
    }
    if (e.code === "auth/invalid-password") {
      throw new HttpsError("invalid-argument", "Şifre en az 6 karakter olmalı.");
    }
    logger.error("Kullanıcı oluşturulamadı", {error: e.message});
    throw new HttpsError("internal", "Hesap oluşturulamadı.");
  }

  try {
    const batch = db.batch();
    batch.set(db.doc(`kullanicilar/${user.uid}`), {
      kullaniciAdi: v.kullaniciAdi,
      email: user.email,
      yetkili: true,
      olusturmaTarihi: FieldValue.serverTimestamp(),
    });
    batch.update(db.doc(`paneller/${panelId}`), {uyeUidler: FieldValue.arrayUnion(user.uid)});
    await batch.commit();
  } catch (e) {
    // Yarım kalan kayıt bırakılmaz: Firestore yazılamazsa hesap geri silinir.
    await getAuth().deleteUser(user.uid).catch(() => {});
    logger.error("Kayıt tamamlanamadı", {error: e.message});
    throw new HttpsError("internal", "Kayıt tamamlanamadı.");
  }

  logger.info("Yeni kullanıcı", {uid: user.uid, panelId});
  return {kullaniciAdi: v.kullaniciAdi, panelId};
});

/** Oturum açmış kullanıcının hesabına bir cihaz daha ekler. */
exports.cihazEkle = onCall(async (request) => {
  if (!request.auth) throw new HttpsError("unauthenticated", "Önce giriş yapın.");
  const v = cihaz.validateEslesme(request.data);
  if (v.hata) throw new HttpsError("invalid-argument", v.hata);

  const panelId = await eslesmeDogrula(v.cihazId, v.eslestirmeKodu);
  const batch = db.batch();
  batch.update(db.doc(`paneller/${panelId}`), {uyeUidler: FieldValue.arrayUnion(request.auth.uid)});
  batch.set(db.doc(`kullanicilar/${request.auth.uid}`), {yetkili: true}, {merge: true});
  await batch.commit();
  return {panelId};
});

// ---------------------------------------------------------------------------
// Saatlik özet ve beklenen üretim
// ---------------------------------------------------------------------------

const SAAT_MS = 3600 * 1000;

/** Saha saatine (UTC+3) göre "YYYY-MM-DD_HH" saat anahtarı. */
function saatAnahtari(baslangicMs) {
  return new Date(baslangicMs + 3 * SAAT_MS).toISOString().slice(0, 13).replace("T", "_");
}

/**
 * Bir panelin [baslangicMs, baslangicMs+1sa) saatini özetler, beklenen güçle
 * karşılaştırır, gerekirse kalibre eder ve verim uyarısı üretir.
 * @param {FirebaseFirestore.DocumentSnapshot} panelDoc
 * @param {number} baslangicMs
 * @param {number} nowMs
 */
async function paneliSaatlikOzetle(panelDoc, baslangicMs, nowMs) {
  const panelRef = panelDoc.ref;
  const panel = panelDoc.data();
  const olcumler = await panelRef.collection("dakikalik")
      .where("zaman_damgasi", ">=", Timestamp.fromMillis(baslangicMs))
      .where("zaman_damgasi", "<", Timestamp.fromMillis(baslangicMs + SAAT_MS))
      .get();
  if (olcumler.empty) return;

  const o = beklenen.saatlikOzet(olcumler.docs.map((d) => d.data()));
  const bekW = beklenen.beklenenGuc(o, panel.kalibrasyon);
  const oran = bekW !== null && bekW > 0 && o.ortGuc !== null ? o.ortGuc / bekW : null;
  await panelRef.collection("saatlik").doc(saatAnahtari(baslangicMs)).set({
    ...o,
    enerji_kwh: o.enerjiKwh,
    beklenenGuc: bekW,
    oran,
    zaman_damgasi: Timestamp.fromMillis(baslangicMs),
  });

  const son = await panelRef.collection("saatlik")
      .orderBy("zaman_damgasi", "desc")
      .limit(beklenen.KALIBRASYON.gunPenceresi * 24)
      .get();
  const saatler = son.docs.map((d) => d.data());

  const guncelle = {};
  if (!panel.kalibrasyon) {
    // Sıfırlamadan önceki (ör. kirli paneldeki) saatler kalibrasyona girmez
    const baslangic = panel.kalibrasyonBaslangicMs || 0;
    const kalSaatler = saatler.filter((s) => s.zaman_damgasi.toMillis() >= baslangic);
    const k = beklenen.kalibrasyonHesapla(kalSaatler);
    if (k) {
      guncelle.kalibrasyon = {...k, tarih: Timestamp.fromMillis(nowMs)};
      logger.info("Panel kalibre edildi", {panelId: panelDoc.id, ...k});
    } else {
      guncelle.kalibrasyonIlerleme = {
        uygunSaat: beklenen.uygunSaatSayisi(kalSaatler),
        gerekli: beklenen.KALIBRASYON.minSaat,
      };
    }
  }

  const batch = db.batch();
  const uyari = beklenen.verimUyarisi(saatler, panel, nowMs);
  if (uyari) uyarilariYaz(batch, panelDoc.id, [uyari], nowMs);
  if (Object.keys(guncelle).length) batch.update(panelRef, guncelle);
  await batch.commit();
}

/** Her saat başından 5 dk sonra, bir önceki saati özetler. */
exports.saatlikOzetle = onSchedule(
    {schedule: "5 * * * *", timeZone: "Europe/Istanbul", timeoutSeconds: 300},
    async () => {
      const nowMs = Date.now();
      const baslangicMs = Math.floor(nowMs / SAAT_MS) * SAAT_MS - SAAT_MS;
      // Yalnızca son iki saatte veri göndermiş paneller
      const paneller = await db.collection("paneller").where("sonOlcumMs", ">=", baslangicMs - SAAT_MS).get();
      for (const p of paneller.docs) {
        try {
          await paneliSaatlikOzetle(p, baslangicMs, nowMs);
        } catch (e) {
          logger.error("Saatlik özet hatası", {panelId: p.id, error: e.message});
        }
      }
    },
);

/** Panel temizlendikten veya donanım değiştikten sonra kalibrasyonu baştan başlatır. */
exports.kalibrasyonuSifirla = onCall(async (request) => {
  if (!request.auth) throw new HttpsError("unauthenticated", "Önce giriş yapın.");
  const panelId = request.data && request.data.panelId;
  if (typeof panelId !== "string" || !panelId) throw new HttpsError("invalid-argument", "panelId gerekli.");
  const ref = db.doc(`paneller/${panelId}`);
  const snap = await ref.get();
  if (!snap.exists || !(snap.get("uyeUidler") || []).includes(request.auth.uid)) {
    throw new HttpsError("permission-denied", "Bu panele erişiminiz yok.");
  }
  await ref.update({
    kalibrasyon: FieldValue.delete(),
    kalibrasyonIlerleme: {uygunSaat: 0, gerekli: beklenen.KALIBRASYON.minSaat},
    kalibrasyonBaslangicMs: Date.now(),
  });
  return {ok: true};
});

