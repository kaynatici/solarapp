import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart' show debugPrint;
import '../models/report_constants.dart';
import '../models/solar_data.dart' show parseZdToDateTime;
import 'panel_paths.dart';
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

/// Özet tabanlı rapor sonucu.
class ReportSummaryResult {
  final EnergyTotals totals;

  /// Ham veriden hesaplanan günlerden biri kayıt sınırına takıldıysa true.
  final bool limitReached;

  /// Günlük özet belgesinden okunan gün sayısı.
  final int summaryDays;

  /// Özeti olmadığı için ham ölçümlerden hesaplanan gün sayısı.
  final int rawDays;

  const ReportSummaryResult({
    required this.totals,
    required this.limitReached,
    required this.summaryDays,
    required this.rawDays,
  });
}

/// Ham ölçümleri [start, end] (dahil) aralığında yükleyen fonksiyon.
typedef RawRangeLoader = Future<ReportFetchResult> Function(DateTime start, DateTime end);

/// [startKey]..[endKey] (YYYY-MM-DD, dahil) aralığındaki günlük özetleri yükleyen fonksiyon.
typedef DailySummaryLoader = Future<Map<String, Map<String, dynamic>>> Function(String startKey, String endKey);

/// Ham veriden hesaplanmış tamamlanmış bir günün özetini kaydeden fonksiyon.
typedef DailySummarySaver = Future<void> Function(String dayKey, EnergyTotals totals);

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

  /// Seçilen rapor döneminin referans tarihe ([now]) göre gelecekte olup olmadığını kronolojik olarak kontrol eder.
  /// Dönemin başlangıç tarihi şimdiki zamandan sonraysa (`range.start.isAfter(now)`), gelecek dönem kabul edilir.
  static bool isPeriodInFuture({
    required String reportType,
    required int year,
    required DateTime now,
    int? month,
    String? season,
  }) {
    final range = calculateDateRange(
      reportType: reportType,
      year: year,
      month: month,
      season: season,
    );
    return range.start.isAfter(now);
  }

  /// [year] için başlamış (raporlanabilir) mevsimler, liste sırasıyla.
  static List<String> availableSeasons(int year, DateTime now) => [
        for (final s in SeasonType.values)
          if (!isPeriodInFuture(reportType: ReportType.mevsimlik, year: year, season: s, now: now)) s,
      ];

  /// Seçilebilecek yıllar (yeniden eskiye). Kış, başladığı aralığın ertesi yılıyla
  /// anıldığından mevsimlik raporda aralık ayında gelecek yıl da listelenir.
  static List<int> availableYears(String reportType, DateTime now) {
    final hasNextYear =
        reportType == ReportType.mevsimlik && availableSeasons(now.year + 1, now).isNotEmpty;
    return [
      if (hasNextYear) now.year + 1,
      for (int i = 0; i < 5; i++) now.year - i,
    ];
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
  ///
  /// [serverOnly] true ise yalnızca sunucudan okunur; bağlantı yoksa hata fırlatır.
  /// Varsayılan okuma çevrimdışıyken önbellekteki eksik (hatta boş) sonucu hatasız
  /// döndürür; toplam hesaplayan veya kaydeden çağrılar bunu kullanmamalıdır.
  static Future<ReportFetchResult> fetchReportData({
    FirebaseFirestore? firestore,
    SolarRepository? repository,
    PanelPaths? paths,
    required DateTime start,
    required DateTime end,
    int pageSize = 500,
    int maxRecords = kMaxReportRecords,
    bool serverOnly = false,
  }) async {
    final db = firestore ?? FirebaseFirestore.instance;
    final repo = repository ?? SolarRepository(paths: paths);
    final effectivePaths = paths ?? repo.paths;

    if (repo.dbUsesIntTimestamp == null) {
      await repo.detectTimestampType();
    }

    DocumentSnapshot<Map<String, dynamic>>? lastDocument;
    final List<Map<String, dynamic>> allDocs = [];
    bool limitReached = false;

    while (true) {
      Query<Map<String, dynamic>> query = effectivePaths
          .dakikalikRef(db)
          .where('zaman_damgasi', isGreaterThanOrEqualTo: repo.getZdQueryValue(start))
          .where('zaman_damgasi', isLessThanOrEqualTo: repo.getZdQueryValue(end))
          .orderBy('zaman_damgasi')
          .limit(pageSize);

      if (lastDocument != null) {
        query = query.startAfterDocument(lastDocument);
      }

      final QuerySnapshot<Map<String, dynamic>> pageSnapshot = await query.get(
        GetOptions(source: serverOnly ? Source.server : Source.serverAndCache),
      );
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

  /// Panel sahası takviminde gün anahtarı (YYYY-MM-DD).
  static String dayKeyOf(DateTime day) =>
      '${day.year.toString().padLeft(4, '0')}-${day.month.toString().padLeft(2, '0')}-${day.day.toString().padLeft(2, '0')}';

  /// [range] içindeki takvim günlerini, bugünü (saha saatine göre) geçmeyecek şekilde
  /// UTC gece yarısı [DateTime] listesi olarak döner.
  static List<DateTime> daysInRange(ReportDateRange range, DateTime now) {
    final today = panelWallClock(now);
    final DateTime last = DateTime.utc(
      range.end.year, range.end.month, range.end.day,
    ).isAfter(DateTime.utc(today.year, today.month, today.day))
        ? DateTime.utc(today.year, today.month, today.day)
        : DateTime.utc(range.end.year, range.end.month, range.end.day);
    final days = <DateTime>[];
    for (var d = DateTime.utc(range.start.year, range.start.month, range.start.day);
        !d.isAfter(last);
        d = d.add(const Duration(days: 1))) {
      days.add(d);
    }
    return days;
  }

  /// Rapor toplamlarını önce günlük özetlerden, özeti
  /// olmayan günler (bugün, henüz doldurulmamış geçmiş) için ham ölçümlerden hesaplar.
  ///
  /// Yıllık bir rapor ham veriyle ~52.000 belge okurken, özetler hazır olduğunda
  /// en fazla ~366 belge okur. Sonuç tamamen ham veriyle yapılan hesapla aynıdır.
  static Future<ReportSummaryResult> fetchReportSummary({
    required ReportDateRange range,
    required DateTime now,
    required DailySummaryLoader loadSummaries,
    required RawRangeLoader loadRaw,
    DailySummarySaver? saveSummary,
  }) async {
    final days = daysInRange(range, now);
    if (days.isEmpty) {
      return const ReportSummaryResult(totals: EnergyTotals.zero, limitReached: false, summaryDays: 0, rawDays: 0);
    }

    Map<String, Map<String, dynamic>> summaries = const {};
    try {
      summaries = await loadSummaries(dayKeyOf(days.first), dayKeyOf(days.last));
    } catch (e) {
      // Özetler okunamazsa (ör. kurallar henüz dağıtılmadı) tamamen ham veriye düşülür.
      debugPrint('Günlük özetler okunamadı, ham veri kullanılacak: $e');
    }

    EnergyTotals totals = EnergyTotals.zero;
    bool limitReached = false;
    int summaryDays = 0;
    int rawDays = 0;

    // Özeti olmayan ardışık günler tek bir ham sorguda birleştirilir.
    final List<List<DateTime>> missingRuns = [];
    for (final day in days) {
      final doc = summaries[dayKeyOf(day)];
      if (doc != null && isSummaryTrusted(doc, day)) {
        totals = totals + EnergyTotals.fromSummaryDoc(doc);
        summaryDays++;
      } else if (missingRuns.isNotEmpty &&
          missingRuns.last.last.add(const Duration(days: 1)) == day) {
        missingRuns.last.add(day);
      } else {
        missingRuns.add([day]);
      }
    }

    // Ardışık günler en fazla [rawChunkDays] günlük parçalarla okunur. Böylece
    // bir parça kayıt sınırına takılsa bile diğer günlerin özeti kaydedilir ve
    // sonraki raporlarda bu günler bir daha ham veriden okunmaz.
    final List<List<DateTime>> chunks = [
      for (final run in missingRuns)
        for (int i = 0; i < run.length; i += rawChunkDays)
          run.sublist(i, i + rawChunkDays > run.length ? run.length : i + rawChunkDays),
    ];

    Future<void> loadChunk(List<DateTime> chunk) async {
      final result = await loadRaw(_dayStart(chunk.first), _dayEnd(chunk.last));
      if (result.limitReached && chunk.length > 1) {
        // Parça sınırı aştı: günler tek tek okunur ki her biri ayrı kaydedilebilsin.
        for (final day in chunk) {
          await loadChunk([day]);
        }
        return;
      }
      totals = totals + SolarRepository.summarizeBlocks(result.docs);
      limitReached = limitReached || result.limitReached;
      rawDays += chunk.length;
      if (saveSummary != null && !result.limitReached) {
        await _saveCompletedDays(chunk, result.docs, now, saveSummary);
      }
    }

    for (final chunk in chunks) {
      await loadChunk(chunk);
    }

    return ReportSummaryResult(
      totals: totals,
      limitReached: limitReached,
      summaryDays: summaryDays,
      rawDays: rawDays,
    );
  }

  /// Özeti olmayan günler ham veriden en fazla bu kadar günlük parçalarla okunur.
  static const int rawChunkDays = 7;

  /// Saha gününün (UTC+3) başlangıcı, mutlak zaman olarak.
  static DateTime _dayStart(DateTime day) => day.subtract(kPanelUtcOffset).toLocal();

  /// Saha gününün (UTC+3) son milisaniyesi, mutlak zaman olarak.
  static DateTime _dayEnd(DateTime day) => day
      .add(const Duration(days: 1))
      .subtract(kPanelUtcOffset)
      .subtract(const Duration(milliseconds: 1))
      .toLocal();

  /// Tamamlanmış günlerin özetleri bir sonraki rapor için saklanır (Spark planında
  /// sunucu kodu olmadığından önbelleği uygulama doldurur). Geç gelen
  /// (cihazda bekletilmiş) ölçümler için gün bittikten sonra [settleTime] beklenir.
  ///
  /// ESP32 tamponu önerilen aralıklarda en fazla 24 saat ölçüm tutar
  /// (144 × 10 dk); kalan süre yeniden deneme ve gecikme payıdır.
  static const Duration settleTime = Duration(hours: 48);

  /// Bu andan önce yazılan özetler, çevrimdışı önbellekten eksik hesaplanmış
  /// olabilir; bir kez ham veriden yeniden hesaplanıp üzerlerine yazılır.
  static final DateTime trustedSince = DateTime.utc(2026, 12, 18);

  /// Özeti kaydetmek için sunucu yanıtı en fazla bu kadar beklenir.
  static const Duration saveTimeout = Duration(seconds: 10);

  /// [day] gününün özet belgesi kullanılabilir mi? Gün kesinleşmeden veya
  /// [trustedSince] öncesinde yazılmış özetler eksik olabilir.
  static bool isSummaryTrusted(Map<String, dynamic> doc, DateTime day) {
    final written = parseZdToDateTime(doc['guncelleme']);
    if (written == null) return true;
    return !written.isBefore(trustedSince) && !written.isBefore(_settledAt(day));
  }

  /// [day] gününün geç gelen ölçümler dahil kesinleştiği an.
  static DateTime _settledAt(DateTime day) =>
      day.add(const Duration(days: 1)).subtract(kPanelUtcOffset).add(settleTime);

  static Future<void> _saveCompletedDays(
    List<DateTime> run,
    List<Map<String, dynamic>> docs,
    DateTime now,
    DailySummarySaver save,
  ) async {
    final byDay = <String, List<Map<String, dynamic>>>{};
    for (final d in docs) {
      final t = parseZdToDateTime(d['zaman_damgasi']);
      if (t == null) continue;
      byDay.putIfAbsent(dayKeyOf(panelWallClock(t)), () => []).add(d);
    }
    for (final day in run) {
      if (!_settledAt(day).isBefore(now)) continue;
      final key = dayKeyOf(day);
      final dayTotals = SolarRepository.summarizeBlocks(byDay[key] ?? const []);
      if (dayTotals.blockPowerSum < 0) continue;
      try {
        await save(key, dayTotals).timeout(saveTimeout);
      } on TimeoutException {
        // Firestore yazması bağlantı yokken tamamlanmaz; rapor bunu beklemez.
        debugPrint('Günlük özet kaydı zaman aşımına uğradı ($key).');
        return;
      } catch (e) {
        debugPrint('Günlük özet kaydedilemedi ($key): $e');
      }
    }
  }

  /// Günlük özet belgesini (`gunluk/{YYYY-MM-DD}`) yazar.
  static Future<void> saveDailySummary({
    required PanelPaths paths,
    FirebaseFirestore? firestore,
    required String dayKey,
    required EnergyTotals totals,
  }) {
    final db = firestore ?? FirebaseFirestore.instance;
    return paths.gunlukRef(db).doc(dayKey).set({
      'enerjiKwh': totals.totalEnergyKwh,
      'blokGucToplami': totals.blockPowerSum,
      'blokSayisi': totals.blockCount,
      'kayitSayisi': totals.recordCount,
      'guncelleme': FieldValue.serverTimestamp(),
    });
  }

  /// Firestore'daki günlük özet belgelerini (belge kimliği = YYYY-MM-DD) sunucudan okur.
  static Future<Map<String, Map<String, dynamic>>> loadDailySummaries({
    required PanelPaths paths,
    FirebaseFirestore? firestore,
    required String startKey,
    required String endKey,
  }) async {
    final db = firestore ?? FirebaseFirestore.instance;
    final snap = await paths
        .gunlukRef(db)
        .where(FieldPath.documentId, isGreaterThanOrEqualTo: startKey)
        .where(FieldPath.documentId, isLessThanOrEqualTo: endKey)
        .get(const GetOptions(source: Source.server));
    return {for (final d in snap.docs) d.id: d.data()};
  }

  /// Ham dokümanlardan ortalama güç, toplam enerji ve gelir özeti hesaplar.
  static Map<String, double> calculateSummary(
    Iterable<Map<String, dynamic>> rawDocs, {
    double birimFiyat = kBirimFiyat,
  }) {
    return SolarRepository.calculateSummaryEnergy(rawDocs, birimFiyat: birimFiyat);
  }
}
