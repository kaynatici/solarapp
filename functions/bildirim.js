/**
 * Push bildirimi için saf yardımcılar (Firebase'e bağımlı değildir; birim testlenebilir).
 */

/** Eski tek-panel yapısının panel kimliği (uygulamadaki Panel.legacyId ile aynı). */
const LEGACY_PANEL_ID = "legacy";

/** Tek bir multicast isteğindeki en fazla token sayısı (FCM sınırı). */
const MAX_TOKENS_PER_BATCH = 500;

/** Bu hata kodlarını alan token'lar artık geçersizdir ve kullanıcı belgesinden silinmelidir. */
const INVALID_TOKEN_CODES = new Set([
  "messaging/registration-token-not-registered",
  "messaging/invalid-registration-token",
  "messaging/invalid-argument",
]);

/**
 * Kullanıcı belgelerinden bildirim gönderilecek token'ları toplar.
 * Yalnızca `yetkili === true` kullanıcılar alınır; `fcmTokenlar` dizisi ve
 * geriye dönük `fcmToken` alanı birleştirilir, tekrarlar atılır.
 *
 * @param {Array<{id: string, data: object}>} users
 * @return {Array<{uid: string, token: string}>}
 */
function collectTokens(users) {
  const seen = new Set();
  const result = [];
  for (const {id, data} of users) {
    if (!data || data.yetkili !== true) continue;
    const tokens = [
      ...(Array.isArray(data.fcmTokenlar) ? data.fcmTokenlar : []),
      data.fcmToken,
    ];
    for (const token of tokens) {
      if (typeof token !== "string" || token.length === 0 || seen.has(token)) continue;
      seen.add(token);
      result.push({uid: id, token});
    }
  }
  return result;
}

/**
 * Bildirim belgesinden FCM mesaj gövdesini (token'lar hariç) üretir.
 *
 * @param {object} data bildirim belgesi
 * @param {string} panelId
 * @param {string} docId
 * @return {object|null} okundu olarak oluşturulmuşsa null
 */
function buildMessage(data, panelId, docId) {
  if (!data || data.okundu === true) return null;
  return {
    notification: {
      title: String(data.baslik || "Bildirim"),
      body: String(data.mesaj || ""),
    },
    data: {
      tip: String(data.tip || "uyari"),
      kategori: String(data.kategori || ""),
      docId: String(docId),
      panelId: String(panelId),
    },
    android: {
      // Aynı panelden gelen bildirimler cihazda gruplanır.
      notification: {tag: `panel_${panelId}`},
    },
  };
}

/**
 * Diziyi en fazla [size] elemanlı parçalara böler.
 * @template T
 * @param {T[]} items
 * @param {number} size
 * @return {T[][]}
 */
function chunk(items, size = MAX_TOKENS_PER_BATCH) {
  const out = [];
  for (let i = 0; i < items.length; i += size) out.push(items.slice(i, i + size));
  return out;
}

/**
 * sendEachForMulticast yanıtından geçersiz token'ları bulur.
 *
 * @param {Array<{uid: string, token: string}>} batch gönderilen sırayla
 * @param {{responses: Array<{success: boolean, error?: {code?: string}}>}} response
 * @return {Array<{uid: string, token: string}>}
 */
function findInvalidTokens(batch, response) {
  const invalid = [];
  response.responses.forEach((r, i) => {
    if (!r.success && r.error && INVALID_TOKEN_CODES.has(r.error.code)) {
      invalid.push(batch[i]);
    }
  });
  return invalid;
}

module.exports = {
  LEGACY_PANEL_ID,
  MAX_TOKENS_PER_BATCH,
  collectTokens,
  buildMessage,
  chunk,
  findInvalidTokens,
};
