const {setGlobalOptions} = require("firebase-functions");
const {onDocumentCreated} = require("firebase-functions/v2/firestore");
const {logger} = require("firebase-functions");
const {initializeApp} = require("firebase-admin/app");
const {getFirestore, FieldValue, FieldPath} = require("firebase-admin/firestore");
const {getMessaging} = require("firebase-admin/messaging");

const {
  LEGACY_PANEL_ID,
  collectTokens,
  buildMessage,
  chunk,
  findInvalidTokens,
} = require("./bildirim");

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
