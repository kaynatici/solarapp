import 'package:cloud_firestore/cloud_firestore.dart';
import '../models/report_constants.dart';
import 'solar_repository.dart';

/// Rapor tarih aralığı modeli
class ReportDateRange {
  final DateTime start;
  final DateTime end;
  const ReportDateRange({required this.start, required this.end});
}

/// Firestore'dan çekilen rapor veri sonucu
class ReportFetchResult {
  final List<Map<String, dynamic>> docs;
  final bool limitReached;
  const ReportFetchResult({required this.docs, required this.limitReached});
}

/// UI'dan tamamen bağımsız, saf Dart raporlama iş mantığı servisi.
class ReportService {
  /// Verilen referans tarihe ([now]) göre mevcut mevsimi döndürür.
  static String getCurrentSeason(DateTime now) {
    final int month = now.month;
    if (month >= 3 && month <= 5) return SeasonType.ilkbahar;
    if (month >= 6 && month <= 8) return SeasonType.yaz;
    if (month >= 9 && month <= 11) return SeasonType.sonbahar;
    return SeasonType.kis;
  }

  /// Seçilen rapor döneminin referans tarihe ([now]) göre gelecekte olup olmadığını kontrol eder.
  /// Not: Mevcut sistem davranışını aynen belgeler.
  static bool isPeriodInFuture({
    required String reportType,
    required int year,
    required DateTime now,
    int? month,
    String? season,
  }) {
    if (reportType == ReportType.aylik) {
      final int m = month ?? now.month;
      if (year > now.year || (year == now.year && m > now.month)) {
        return true;
      }
    } else if (reportType == ReportType.yillik) {
      if (year > now.year) {
        return true;
      }
    } else if (reportType == ReportType.mevsimlik) {
      if (year > now.year) {
        return true;
      } else if (year == now.year) {
        final String s = season ?? SeasonType.ilkbahar;
        final seasons = SeasonType.values;
        if (seasons.indexOf(s) > seasons.indexOf(getCurrentSeason(now))) {
          return true;
        }
      }
    }
    return false;
  }

  /// Seçilen rapor türü ve dönemi için başlangıç ve bitiş tarih aralığını hesaplar.
  static ReportDateRange calculateDateRange({
    required String reportType,
    required int year,
    int? month,
    String? season,
  }) {
    if (reportType == ReportType.aylik) {
      final int m = month ?? 1;
      final DateTime start = DateTime(year, m, 1);
      final DateTime end = DateTime(year, m + 1, 0, 23, 59, 59);
      return ReportDateRange(start: start, end: end);
    } else if (reportType == ReportType.yillik) {
      final DateTime start = DateTime(year, 1, 1);
      final DateTime end = DateTime(year, 12, 31, 23, 59, 59);
      return ReportDateRange(start: start, end: end);
    } else {
      // Mevsimlik
      final String s = season ?? SeasonType.ilkbahar;

      if (s == SeasonType.kis) {
        final DateTime start = DateTime(year - 1, 12, 1);
        // Artık yıla duyarlı: Mart 1'den 1 saniye öncesi (Şubat 28 veya 29 23:59:59)
        final DateTime end = DateTime(year, 3, 1).subtract(const Duration(seconds: 1));
        return ReportDateRange(start: start, end: end);
      } else {
        int startMonth = 1;
        int endMonth = 1;
        if (s == SeasonType.ilkbahar) {
          startMonth = 3;
          endMonth = 5;
        } else if (s == SeasonType.yaz) {
          startMonth = 6;
          endMonth = 8;
        } else if (s == SeasonType.sonbahar) {
          startMonth = 9;
          endMonth = 11;
        } else {
          startMonth = 12;
          endMonth = 2;
        }
        final DateTime start = DateTime(year, startMonth, 1);
        final DateTime end = DateTime(year, endMonth + 1, 0, 23, 59, 59);
        return ReportDateRange(start: start, end: end);
      }
    }
  }

  /// Firestore'dan sayfalanmış olarak ham kayıtları çeker.
  static Future<ReportFetchResult> fetchReportData({
    FirebaseFirestore? firestore,
    SolarRepository? repository,
    required DateTime start,
    required DateTime end,
    int pageSize = 500,
    int maxRecords = kMaxReportRecords,
  }) async {
    final db = firestore ?? FirebaseFirestore.instance;
    final repo = repository ?? SolarRepository();

    if (repo.dbUsesIntTimestamp == null) {
      await repo.detectTimestampType();
    }

    DocumentSnapshot<Map<String, dynamic>>? lastDocument;
    final List<Map<String, dynamic>> allDocs = [];
    bool limitReached = false;

    while (true) {
      Query<Map<String, dynamic>> query = db
          .collection('sensorVerisi')
          .doc('olcumler')
          .collection('dakikalik')
          .where('zaman_damgasi', isGreaterThanOrEqualTo: repo.getZdQueryValue(start))
          .where('zaman_damgasi', isLessThanOrEqualTo: repo.getZdQueryValue(end))
          .orderBy('zaman_damgasi')
          .limit(pageSize);

      if (lastDocument != null) {
        query = query.startAfterDocument(lastDocument);
      }

      final QuerySnapshot<Map<String, dynamic>> pageSnapshot = await query.get();
      if (pageSnapshot.docs.isEmpty) break;

      allDocs.addAll(pageSnapshot.docs.map((doc) => doc.data()));
      lastDocument = pageSnapshot.docs.last;

      if (pageSnapshot.docs.length < pageSize) break;

      if (allDocs.length >= maxRecords) {
        limitReached = true;
        break;
      }
    }

    return ReportFetchResult(docs: allDocs, limitReached: limitReached);
  }

  /// Ham dokümanlardan ortalama güç, toplam enerji ve gelir özeti hesaplar.
  static Map<String, double> calculateSummary(
    Iterable<Map<String, dynamic>> rawDocs, {
    double birimFiyat = kBirimFiyat,
  }) {
    return SolarRepository.calculateSummaryEnergy(rawDocs, birimFiyat: birimFiyat);
  }
}
