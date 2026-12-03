const test = require("node:test");
const assert = require("node:assert/strict");
const {
  collectTokens,
  buildMessage,
  chunk,
  findInvalidTokens,
} = require("../bildirim");

test("collectTokens yalnızca yetkili kullanıcıları alır ve tekrarları atar", () => {
  const tokens = collectTokens([
    {id: "a", data: {yetkili: true, fcmTokenlar: ["t1", "t2"], fcmToken: "t1"}},
    {id: "b", data: {yetkili: false, fcmTokenlar: ["t3"]}},
    {id: "c", data: {fcmToken: "t4"}},
    {id: "d", data: {yetkili: true, fcmToken: "t5"}},
    {id: "e", data: {yetkili: true, fcmTokenlar: ["", null, "t2"]}},
  ]);
  assert.deepEqual(tokens, [
    {uid: "a", token: "t1"},
    {uid: "a", token: "t2"},
    {uid: "d", token: "t5"},
  ]);
});

test("buildMessage panelId ve docId'yi data'ya ekler", () => {
  const msg = buildMessage({baslik: "Gerilim düşük", mesaj: "12 V", kategori: "gerilim"}, "p1", "doc9");
  assert.equal(msg.notification.title, "Gerilim düşük");
  assert.equal(msg.notification.body, "12 V");
  assert.deepEqual(msg.data, {tip: "uyari", kategori: "gerilim", docId: "doc9", panelId: "p1"});
  assert.equal(msg.android.notification.tag, "panel_p1");
});

test("buildMessage okundu olarak oluşturulmuş bildirim için null döner", () => {
  assert.equal(buildMessage({okundu: true}, "p1", "d"), null);
  assert.equal(buildMessage(undefined, "p1", "d"), null);
});

test("buildMessage eksik alanlarda varsayılanları kullanır, data değerleri string'dir", () => {
  const msg = buildMessage({}, "legacy", "x");
  assert.equal(msg.notification.title, "Bildirim");
  assert.equal(msg.notification.body, "");
  for (const v of Object.values(msg.data)) assert.equal(typeof v, "string");
});

test("chunk diziyi verilen boyutta böler", () => {
  assert.deepEqual(chunk([1, 2, 3, 4, 5], 2), [[1, 2], [3, 4], [5]]);
  assert.deepEqual(chunk([], 2), []);
  assert.equal(chunk(Array.from({length: 1001}, (_, i) => i)).length, 3);
});

test("findInvalidTokens yalnızca kalıcı hata kodlu token'ları döner", () => {
  const batch = [{uid: "a", token: "t1"}, {uid: "b", token: "t2"}, {uid: "c", token: "t3"}];
  const invalid = findInvalidTokens(batch, {
    responses: [
      {success: true},
      {success: false, error: {code: "messaging/registration-token-not-registered"}},
      {success: false, error: {code: "messaging/internal-error"}},
    ],
  });
  assert.deepEqual(invalid, [{uid: "b", token: "t2"}]);
});
