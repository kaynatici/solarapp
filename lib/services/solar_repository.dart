import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart' show debugPrint;
import '../models/panel.dart';
import '../models/report_constants.dart';
import '../models/solar_data.dart';
import 'panel_paths.dart';

/// Solar ölçüm verilerine erişim ve kümülatif enerji hesaplama servisi.
/// NOT: Firestore'daki alt koleksiyon adı 'dakikalik' olsa da, fiziksel donanım
/// ham veriyi 10 dakikada bir (kMeasurementIntervalMinutes) yazar.
class SolarRepository {
  final FirebaseFirestore? _customFirestore;
  final PanelPaths paths;

  FirebaseFirestore get _firestore =>
      _customFirestore ?? FirebaseFirestore.instance;

  static const Panel defaultLegacyPanel = Panel(
    id: Panel.legacyId,
    ad: 'Legacy',
    enlem: 0,
    boylam: 0,
    birimFiyat: kBirimFiyat,
    olcumAraligiDk: kMeasurementIntervalMinutes,
    uyeUidler: [],
    eskiYol: true,
  );

  SolarRepository({
    FirebaseFirestore? firestore,
    PanelPaths? paths,
    Panel? panel,
  })  : _customFirestore = firestore,
        paths = paths ??
            (panel != null
                ? PanelPaths(panel)
                : const PanelPaths(defaultLegacyPanel));

  bool? dbUsesIntTimestamp;
  bool dbUsesSecondsTimestamp = false;

  /// Firestore'dan bir örnek belge okuyarak zaman_damgasi alanının
  /// tipini tespit eder (Timestamp, int milisaniye veya int saniye).
  Future<void> detectTimestampType() async {
    try {
      final sample = await paths
          .dakikalikRef(_firestore)
          .limit(1)
          .get();
      if (sample.docs.isEmpty) return;

      final rawTs = sample.docs.first.data()['zaman_damgasi'];
      if (rawTs is int) {
        dbUsesIntTimestamp = true;
        // 1000000000000 ms = yıl 2001, milisaniye epoch değerleri tipik olarak 13 hane (> 10^12)
        dbUsesSecondsTimestamp = rawTs < 1000000000000;
      } else {
        dbUsesIntTimestamp = false;
        dbUsesSecondsTimestamp = false;
      }
    } catch (_) {}
  }

  /// Verilen [dt] tarihini veritabanındaki zaman_damgasi tipine uygun
  /// bir Firestore sorgu değerine dönüştürür.
  dynamic getZdQueryValue(DateTime dt) {
    if (dbUsesIntTimestamp == true) {
      return dbUsesSecondsTimestamp
          ? dt.millisecondsSinceEpoch ~/ 1000
          : dt.millisecondsSinceEpoch;
    }
    return Timestamp.fromDate(dt);
  }

  /// Panel belgesinin canlı akışı (kalibrasyon durumu için). Eski yapıda panel belgesi yoktur.
  Stream<Map<String, dynamic>?> panelDocStream() {
    if (paths.panel.eskiYol) return Stream.value(null);
    return _firestore.doc('paneller/${paths.panel.id}').snapshots().map((d) => d.data());
  }

  Stream<QuerySnapshot<Map<String, dynamic>>> getHourlyStream({int limit = 24}) {
    return paths
        .saatlikRef(_firestore)
        .orderBy('zaman_damgasi', descending: true)
        .limit(limit)
        .snapshots();
  }

  Stream<QuerySnapshot<Map<String, dynamic>>> getNotificationsStream({int limit = 50}) {
    return paths
        .bildirimlerRef(_firestore)
        .where('okundu', isEqualTo: false)
        .orderBy('zaman_damgasi', descending: true)
        .limit(limit)
        .snapshots();
  }

  /// Bildirimi okundu olarak işaretler.
  ///
  /// [panelId] verilirse ve bu deponun paneli değilse, bildirim o panelin
  /// koleksiyonunda aranır (başka bir panelden gelen push bildirimine
  /// tıklandığında doğru belge güncellenir).
  Future<void> markNotificationAsRead(String docId, {String? panelId}) async {
    if (docId.isEmpty) return;
    final String path = (panelId == null || panelId.isEmpty || panelId == paths.panel.id)
        ? paths.bildirimlerPath
        : PanelPaths.bildirimlerPathFor(panelId);
    try {
      await _firestore.collection(path).doc(docId).update({'okundu': true});
    } catch (e) {
      debugPrint('Bildirim okundu işaretlenemedi ($path/$docId): $e');
    }
  }

  /// Cihazın FCM token'ını kullanıcının token listesine ekler (çoklu cihaz desteği).
  Future<void> saveFcmToken(String uid, String email, String token) async {
    await _firestore.collection('kullanicilar').doc(uid).set({
      'fcmTokenlar': FieldValue.arrayUnion([token]),
      'email': email,
      'sonGuncelleme': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  /// Çıkışta bu cihazın token'ını kullanıcının listesinden siler; eski tekil
  /// `fcmToken` alanı da temizlenir.
  Future<void> removeFcmToken(String uid, String token) async {
    await _firestore.collection('kullanicilar').doc(uid).update({
      'fcmTokenlar': FieldValue.arrayRemove([token]),
      'fcmToken': FieldValue.delete(),
    });
  }

  Stream<QuerySnapshot<Map<String, dynamic>>> getMinuteStream({
    required dynamic sinceZd,
    int limit = kDailyLimitCount,
  }) {
    return paths
        .dakikalikRef(_firestore)
        .where('zaman_damgasi', isGreaterThanOrEqualTo: sinceZd)
        .orderBy('zaman_damgasi', descending: false)
        .limit(limit)
        .snapshots();
  }

  Future<QuerySnapshot<Map<String, dynamic>>> fetchMinuteData({
    required dynamic sinceZd,
    int limit = kDailyLimitCount,
  }) {
    return paths
        .dakikalikRef(_firestore)
        .where('zaman_damgasi', isGreaterThanOrEqualTo: sinceZd)
        .orderBy('zaman_damgasi', descending: false)
        .limit(limit)
        .get();
  }

  Future<QuerySnapshot<Map<String, dynamic>>> fetchMinuteRange({
    required dynamic startZd,
    required dynamic endZd,
  }) {
    return paths
        .dakikalikRef(_firestore)
        .where('zaman_damgasi', isGreaterThanOrEqualTo: startZd)
        .where('zaman_damgasi', isLessThanOrEqualTo: endZd)
        .orderBy('zaman_damgasi', descending: false)
        .get();
  }

  /// Tek bir ölçüm kaydının belirtilen süre (dakika) boyunca ürettiği enerjiyi kWh cinsinden hesaplar.
  static double calculateSingleRecordEnergyKwh(double powerW, [double durationMinutes = kMeasurementIntervalMinutesDouble]) {
    return (powerW * (durationMinutes / 60.0)) / 1000.0;
  }

  /// Çoklu ölçümler için blok tabanlı güç ve enerji hesaplayıcı.
  /// İster 1 dakikalık ister 10 dakikalık kayıtlar gelsin, ölçümleri 10 dakikalık
  /// bloklara gruplar; her bloğun ortalama gücünü 10 dakikalık süreyle (1/6 saat)
  /// çarparak toplar. Böylece veri sıklığından bağımsız doğru kWh ve ortalama W elde edilir.
  static Map<String, double> calculateSummaryEnergy(
    Iterable<Map<String, dynamic>> rawDocs, {
    double birimFiyat = kBirimFiyat,
  }) {
    return summarizeBlocks(rawDocs).toMap(birimFiyat: birimFiyat);
  }

  /// [calculateSummaryEnergy]'nin birleştirilebilir ara sonucu. Günlük özet
  /// belgeleri (Cloud Functions, `functions/ozet.js`) aynı alanları taşır.
  static EnergyTotals summarizeBlocks(Iterable<Map<String, dynamic>> rawDocs) {
    int skippedCount = 0;
    int recordCount = 0;
    final Map<String, List<double>> groupedBlocks = {};

    for (final data in rawDocs) {
      final DateTime? dt = parseZdToDateTime(data['zaman_damgasi']);
      if (dt == null) {
        skippedCount++;
        continue;
      }
      recordCount++;
      // Güç SolarData ile aynı kurallarla okunur: farklı anahtar adları ve
      // metin olarak saklanan sayılar ("30.05", "30,05") desteklenir.
      final double powerW = SolarData.fromJsonOrNull(data)?.guc ?? 0.0;

      final String blockKey = "${dt.year}-${dt.month}-${dt.day}_${dt.hour}_${dt.minute ~/ kMeasurementIntervalMinutes}";
      groupedBlocks.putIfAbsent(blockKey, () => []).add(powerW);
    }

    if (skippedCount > 0) {
      debugPrint('SolarRepository.summarizeBlocks: $skippedCount geçersiz zaman damgalı kayıt atlandı.');
    }

    double sumBlockPower = 0.0;
    groupedBlocks.forEach((_, powers) {
      sumBlockPower += powers.reduce((a, b) => a + b) / powers.length;
    });

    return EnergyTotals(
      blockPowerSum: sumBlockPower,
      blockCount: groupedBlocks.length,
      recordCount: recordCount,
    );
  }
}

/// Blok tabanlı enerji hesabının toplanabilir ara değerleri.
///
/// İki dönemin toplamı, her birinin ayrı ayrı hesaplanıp [operator +] ile
/// birleştirilmesiyle birebir aynıdır; bu sayede günlük özetler ve ham veriden
/// hesaplanan günler aynı rapor içinde karıştırılabilir.
class EnergyTotals {
  /// Blok ortalama güçlerinin toplamı (W).
  final double blockPowerSum;

  /// Veri içeren 10 dakikalık blok sayısı.
  final int blockCount;

  /// Geçerli zaman damgalı ham kayıt sayısı.
  final int recordCount;

  const EnergyTotals({
    required this.blockPowerSum,
    required this.blockCount,
    required this.recordCount,
  });

  static const EnergyTotals zero = EnergyTotals(blockPowerSum: 0, blockCount: 0, recordCount: 0);

  /// Günlük özet belgesinden (`gunluk/{YYYY-MM-DD}`) okur.
  factory EnergyTotals.fromSummaryDoc(Map<String, dynamic> data) {
    double n(dynamic v) => v is num ? v.toDouble() : 0.0;
    return EnergyTotals(
      blockPowerSum: n(data['blokGucToplami']),
      blockCount: n(data['blokSayisi']).toInt(),
      recordCount: n(data['kayitSayisi']).toInt(),
    );
  }

  double get totalEnergyKwh =>
      SolarRepository.calculateSingleRecordEnergyKwh(blockPowerSum, kMeasurementIntervalMinutes.toDouble());

  double get avgPower => blockCount > 0 ? blockPowerSum / blockCount : 0.0;

  bool get hasData => recordCount > 0;

  EnergyTotals operator +(EnergyTotals other) => EnergyTotals(
        blockPowerSum: blockPowerSum + other.blockPowerSum,
        blockCount: blockCount + other.blockCount,
        recordCount: recordCount + other.recordCount,
      );

  Map<String, double> toMap({double birimFiyat = kBirimFiyat}) => {
        'avgPower': avgPower,
        'totalEnergy': totalEnergyKwh,
        'totalIncome': totalEnergyKwh * birimFiyat,
      };
}
