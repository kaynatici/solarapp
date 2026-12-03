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
    if (rawDocs.isEmpty) {
      return {'avgPower': 0.0, 'totalEnergy': 0.0, 'totalIncome': 0.0};
    }

    int skippedCount = 0;
    final List<Map<String, dynamic>> validDocs = [];
    final List<DateTime> validDts = [];

    for (final data in rawDocs) {
      final DateTime? dt = parseZdToDateTime(data['zaman_damgasi']);
      if (dt != null) {
        validDocs.add(data);
        validDts.add(dt);
      } else {
        skippedCount++;
      }
    }

    if (skippedCount > 0) {
      debugPrint('SolarRepository.calculateSummaryEnergy: $skippedCount geçersiz zaman damgalı kayıt atlandı.');
    }

    if (validDocs.isEmpty) {
      return {'avgPower': 0.0, 'totalEnergy': 0.0, 'totalIncome': 0.0};
    }

    final Map<String, List<double>> groupedBlocks = {};

    for (int i = 0; i < validDocs.length; i++) {
      final data = validDocs[i];
      final dt = validDts[i];
      final double akim = (data['akim'] ?? 0).toDouble();
      final double gerilim = (data['gerilim'] ?? 0).toDouble();
      final double powerW = (data['uretim'] ?? data['guc'] ?? (akim * gerilim)).toDouble();

      final String blockKey = "${dt.year}-${dt.month}-${dt.day}_${dt.hour}_${dt.minute ~/ kMeasurementIntervalMinutes}";
      groupedBlocks.putIfAbsent(blockKey, () => []).add(powerW);
    }

    double sumBlockPower = 0.0;
    double totalEnergyKwh = 0.0;

    groupedBlocks.forEach((_, powers) {
      final double blockAvgPower = powers.reduce((a, b) => a + b) / powers.length;
      sumBlockPower += blockAvgPower;
      totalEnergyKwh += calculateSingleRecordEnergyKwh(blockAvgPower, kMeasurementIntervalMinutes.toDouble());
    });

    final double avgPower = groupedBlocks.isNotEmpty ? (sumBlockPower / groupedBlocks.length) : 0.0;

    return {
      'avgPower': avgPower,
      'totalEnergy': totalEnergyKwh,
      'totalIncome': totalEnergyKwh * birimFiyat,
    };
  }
}
