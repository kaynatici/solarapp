const {setGlobalOptions} = require("firebase-functions");
const {onDocumentCreated} = require("firebase-functions/v2/firestore");
const {initializeApp} = require("firebase-admin/app");
const {getMessaging} = require("firebase-admin/messaging");

// Konteyner limitleri maliyet kontrolü için belirlendi
setGlobalOptions({ maxInstances: 10 });

// Firebase Admin SDK başlatılması
initializeApp();

/**
 * 'bildirimler' koleksiyonuna yeni belge eklendiğinde otomatik push bildirim gönderir.
 */
exports.sendNotificationOnNewAlert = onDocumentCreated("bildirimler/{docId}", async (event) => {
  const snap = event.data;
  if (!snap) {
    console.log("Veri bulunamadı, sonlandırılıyor.");
    return;
  }

  const data = snap.data();
  const docId = event.params.docId;

  const baslik = data.baslik || "Bildirim";
  const mesaj = data.mesaj || "";
  const tip = data.tip || "uyari";
  const kategori = data.kategori || "";
  const okundu = data.okundu || false;

  // Eğer zaten okunmuş olarak oluşturulduysa bildirim gönderme
  if (okundu === true) {
    console.log("Bildirim zaten okunmuş işaretli, iptal ediliyor.");
    return;
  }

  // ----------------------------------------------------
  // Topic ("solar_alerts") Üzerinden Gönderim
  // ----------------------------------------------------
  const topicPayload = {
    notification: {
      title: baslik,
      body: mesaj,
    },
    data: {
      tip: tip,
      kategori: kategori,
      docId: docId,
    },
    topic: "solar_alerts",
  };

  try {
    const topicResponse = await getMessaging().send(topicPayload);
    console.log("Topic ('solar_alerts') bildirimi başarıyla gönderildi:", topicResponse);
  } catch (error) {
    console.error("Topic bildirimi gönderilirken hata oluştu:", error);
  }
});
