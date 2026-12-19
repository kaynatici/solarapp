import 'package:firebase_core/firebase_core.dart' show FirebaseException;
import 'package:flutter/foundation.dart';

import '../models/report_constants.dart';
import '../services/export_service.dart';
import '../services/report_service.dart';

/// Rapor hesaplamasının sonucu; arayüz buna göre kullanıcıya mesaj gösterir.
enum ReportOutcome { ok, noData, futurePeriod, limitReached, error }

/// Excel dışa aktarma sonucu.
class ExcelExport {
  final List<int> bytes;
  final String fileName;

  /// Kayıt sınırına takılındıysa true (dosya eksik veri içerir).
  final bool limitReached;

  const ExcelExport({required this.bytes, required this.fileName, required this.limitReached});
}

/// Raporlar sekmesinin durumunu ve iş mantığını yönetir (UI bağımlılığı yoktur).
///
/// Firestore erişimi dışarıdan verilen yükleyicilerle yapılır; böylece sınıf
/// Firebase olmadan birim testlenebilir.
class ReportController extends ChangeNotifier {
  /// Excel dışa aktarmada okunabilecek en fazla ham kayıt
  /// (10 dakikalık ölçümlerle ~3 ay). Kota taşmasını önler.
  static const int kMaxExcelRecords = 15000;

  final DailySummaryLoader loadSummaries;
  final RawRangeLoader Function({required int maxRecords}) rawLoaderFactory;
  final DailySummarySaver? saveSummary;

  /// Rapor dönemi ve Excel aralığı en fazla kaç takvim ayı olabilir (izleyici:
  /// [kIzleyiciMaxRaporAy]); null ise sınırsız.
  final int? maxReportMonths;
  double _birimFiyat;
  final DateTime Function() _clock;

  ReportController({
    required this.loadSummaries,
    required this.rawLoaderFactory,
    this.saveSummary,
    this.maxReportMonths,
    required double birimFiyat,
    DateTime Function()? clock,
  })  : assert(maxReportMonths == null || maxReportMonths >= 1),
        _birimFiyat = birimFiyat,
        _clock = clock ?? DateTime.now {
    final now = _clock();
    _year = now.year;
    _month = now.month;
    _season = ReportService.getCurrentSeason(now);
    _excelStart = now;
    _excelEnd = now;
  }

  double get birimFiyat => _birimFiyat;

  /// Fiyat değişince eski fiyatla hesaplanmış sonuç temizlenir.
  set birimFiyat(double value) {
    if (value == _birimFiyat) return;
    _birimFiyat = value;
    _clearResult();
    notifyListeners();
  }

  // ---- Dönem seçimi ----
  String _reportType = ReportType.aylik;
  late int _year;
  late int _month;
  late String _season;

  String get reportType => _reportType;
  int get year => _year;
  int get month => _month;
  String get season => _season;

  /// Ay sınırına sığan rapor türleri.
  List<String> get allowedReportTypes => ReportType.allowed(maxReportMonths);

  /// Sınırı aşan tür (ör. izleyici için yıllık) seçilemez.
  void setReportType(String type) {
    if (!allowedReportTypes.contains(type)) return;
    _reportType = type;
    _clampPeriod();
    _clearResult();
    notifyListeners();
  }

  void setYear(int year) {
    _year = year;
    _clampPeriod();
    _clearResult();
    notifyListeners();
  }

  /// Yıl, ay ve mevsimi açılır listelerde bulunan (başlamış) dönemlere kısar.
  void _clampPeriod() {
    final now = _clock();
    final latestYear = ReportService.availableYears(_reportType, now).first;
    if (_year > latestYear) _year = latestYear;
    if (_year == now.year && _month > now.month) _month = now.month;
    final seasons = ReportService.availableSeasons(_year, now);
    if (seasons.isNotEmpty && !seasons.contains(_season)) _season = seasons.last;
  }

  void setMonth(int month) {
    _month = month;
    _clearResult();
    notifyListeners();
  }

  void setSeason(String season) {
    _season = season;
    _clearResult();
    notifyListeners();
  }

  /// Seçili dönemin metni (ör. "Ocak 2025", "Yaz 2025", "2025 Yılı").
  String get periodLabel {
    if (_reportType == ReportType.aylik) return '${kMonths[_month - 1]} $_year';
    if (_reportType == ReportType.mevsimlik) return '$_season $_year';
    return '$_year Yılı';
  }

  // ---- Hesaplama sonucu ----
  double avgPower = 0;
  double totalEnergy = 0;
  double totalIncome = 0;
  bool isCalculating = false;
  bool hasData = true;
  bool limitReached = false;
  String? errorMessage;

  /// Ekrandaki sonucun hesaplandığı dönem ve rapor türü (PDF bunları kullanır;
  /// açılır listeden başka dönem seçilmiş olsa bile sonuçla uyumlu kalır).
  String? resultPeriodLabel;
  String? resultReportType;

  /// Dönem değişince önceki dönemin sonucu ekrandan kalkar.
  void _clearResult() {
    avgPower = totalEnergy = totalIncome = 0;
    hasData = true;
    limitReached = false;
    errorMessage = null;
    resultPeriodLabel = null;
    resultReportType = null;
  }

  Future<ReportOutcome> calculate() async {
    isCalculating = true;
    _clearResult();
    final label = periodLabel;
    final type = _reportType;
    notifyListeners();

    try {
      final now = _clock();
      if (ReportService.isPeriodInFuture(
        reportType: _reportType,
        year: _year,
        month: _month,
        season: _season,
        now: now,
      )) {
        return ReportOutcome.futurePeriod;
      }

      final result = await ReportService.fetchReportSummary(
        range: ReportService.calculateDateRange(
          reportType: _reportType,
          year: _year,
          month: _month,
          season: _season,
        ),
        now: now,
        loadSummaries: loadSummaries,
        loadRaw: rawLoaderFactory(maxRecords: kMaxReportRecords),
        saveSummary: saveSummary,
      );

      limitReached = result.limitReached;
      hasData = result.totals.hasData;
      if (hasData) {
        final summary = result.totals.toMap(birimFiyat: birimFiyat);
        avgPower = summary['avgPower'] ?? 0;
        totalEnergy = summary['totalEnergy'] ?? 0;
        totalIncome = summary['totalIncome'] ?? 0;
        resultPeriodLabel = label;
        resultReportType = type;
      }
      if (!hasData) return ReportOutcome.noData;
      return limitReached ? ReportOutcome.limitReached : ReportOutcome.ok;
    } catch (e) {
      errorMessage = _isOffline(e) ? _offlineMessage : 'Hata: $e';
      return ReportOutcome.error;
    } finally {
      isCalculating = false;
      notifyListeners();
    }
  }

  static const String _offlineMessage =
      'Sunucuya ulaşılamadı. Raporlar için internet bağlantısı gerekir.';

  static bool _isOffline(Object e) => e is FirebaseException && e.code == 'unavailable';

  // ---- Excel dışa aktarma ----
  late DateTime _excelStart;
  late DateTime _excelEnd;
  bool isExportingExcel = false;
  String? excelErrorMessage;

  /// Bilgilendirme (hata değil): aralık ay sınırına çekildiyse nedenini söyler.
  /// Tarihler yeniden seçilene kadar kalır.
  String? excelNotice;

  DateTime get excelStart => _excelStart;
  DateTime get excelEnd => _excelEnd;

  /// Başlangıç bitişten sonra olamaz; gerekirse diğer uç da kaydırılır.
  /// Aralık [maxReportMonths] ayı aşarsa bitiş sınıra çekilir ve [excelNotice] verilir.
  void setExcelStart(DateTime date) {
    _excelStart = date;
    excelErrorMessage = null;
    excelNotice = null;
    if (_excelEnd.isBefore(_excelStart)) _excelEnd = _excelStart;
    if (_excelRangeTooLong) {
      // Takvim günü olarak bir gün geri (Duration(days: 1) yaz saati geçişinde 23/25 saattir)
      final sinir = _addMonths(_dateOnly(_excelStart), maxReportMonths!);
      _excelEnd = DateTime(sinir.year, sinir.month, sinir.day - 1);
      excelNotice = _excelLimitMessage('bitiş', _excelEnd);
    }
    notifyListeners();
  }

  void setExcelEnd(DateTime date) {
    _excelEnd = date;
    excelErrorMessage = null;
    excelNotice = null;
    if (_excelStart.isAfter(_excelEnd)) _excelStart = _excelEnd;
    if (_excelRangeTooLong) {
      final sinir = _addMonths(_dateOnly(_excelEnd), -maxReportMonths!);
      _excelStart = DateTime(sinir.year, sinir.month, sinir.day + 1);
      // Ay sonu kısılması geri alınamaz (30 Nisan − 3 ay = 30 Ocak, ama 31 Ocak + 3 ay
      // = 30 Nisan): aday hâlâ uzunsa sınıra sığan ilk güne kadar ilerlenir. Kısılma en
      // fazla 3 gün kaybettirir (31 → 28); üst sınır olası bir mantık hatasında sonsuz
      // döngüyü önler, assert ise testlerde/debug'da hatayı görünür kılar.
      for (var adim = 0; adim < 3 && _excelRangeTooLong; adim++) {
        _excelStart = DateTime(_excelStart.year, _excelStart.month, _excelStart.day + 1);
      }
      assert(!_excelRangeTooLong, 'Excel başlangıcı sınıra sığdırılamadı');
      excelNotice = _excelLimitMessage('başlangıç', _excelStart);
    }
    notifyListeners();
  }

  /// Seçili gün aralığı (iki uç dahil) ay sınırını aşıyor mu? Ör. 3 ay için
  /// 1 Mart–31 Mayıs sığar, 1 Mart–1 Haziran sığmaz.
  bool get _excelRangeTooLong =>
      maxReportMonths != null &&
      !_dateOnly(_excelEnd).isBefore(_addMonths(_dateOnly(_excelStart), maxReportMonths!));

  String _excelLimitMessage(String uc, DateTime yeni) =>
      'İzleyiciler en fazla $maxReportMonths aylık aralık dışa aktarabilir; '
      '$uc tarihi ${_formatDate(yeni)} olarak ayarlandı.';

  static DateTime _dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

  /// [months] ay sonrası (negatifse öncesi); gün, hedef ayın son gününe kısılır
  /// (30 Kasım + 3 ay = 28/29 Şubat).
  static DateTime _addMonths(DateTime d, int months) {
    final first = DateTime(d.year, d.month + months, 1);
    final lastDay = DateTime(first.year, first.month + 1, 0).day;
    return DateTime(first.year, first.month, d.day > lastDay ? lastDay : d.day);
  }

  static String _formatDate(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')}.${d.month.toString().padLeft(2, '0')}.${d.year}';

  String get excelFileName =>
      'solar_veriler_${_excelStart.year}-${_excelStart.month}-${_excelStart.day}_'
      '${_excelEnd.year}-${_excelEnd.month}-${_excelEnd.day}.xlsx';

  /// Seçili aralığın ham verisinden Excel dosyası üretir. Veri yoksa ya da hata
  /// olursa null döner ve [excelErrorMessage] doldurulur.
  Future<ExcelExport?> buildExcel() async {
    isExportingExcel = true;
    excelErrorMessage = null;
    notifyListeners();
    try {
      final start = DateTime(_excelStart.year, _excelStart.month, _excelStart.day);
      final end = DateTime(_excelEnd.year, _excelEnd.month, _excelEnd.day, 23, 59, 59);
      final result = await rawLoaderFactory(maxRecords: kMaxExcelRecords)(start, end);
      if (result.docs.isEmpty) {
        excelErrorMessage = 'Seçilen tarih aralığında veri bulunamadı.';
        return null;
      }
      final bytes = ExportService.buildExcelDocument(result.docs).save();
      if (bytes == null) {
        excelErrorMessage = 'Excel dosyası oluşturulamadı.';
        return null;
      }
      return ExcelExport(bytes: bytes, fileName: excelFileName, limitReached: result.limitReached);
    } catch (e) {
      excelErrorMessage = _isOffline(e) ? _offlineMessage : 'Excel oluşturulurken hata: $e';
      return null;
    } finally {
      isExportingExcel = false;
      notifyListeners();
    }
  }
}
