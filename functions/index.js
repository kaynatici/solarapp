const {setGlobalOptions} = require("firebase-functions");
const {onDocumentCreated} = require("firebase-functions/v2/firestore");
const {onSchedule} = require("firebase-functions/v2/scheduler");
const {logger} = require("firebase-functions");
const {initializeApp} = require("firebase-admin/app");
const {getFirestore, FieldValue, FieldPath, Timestamp} = require("firebase-admin/firestore");
const {getMessaging} = require("firebase-admin/messaging");

const {
  LEGACY_PANEL_ID,
  collectTokens,
  buildMessage,
  chunk,
  findInvalidTokens,
} = require("./bildirim");
const ozet = require("./ozet");

// Konteyner limitleri maliyet kontrolü için belirlendi
setGlobalOptions({maxInstances: 10});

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
