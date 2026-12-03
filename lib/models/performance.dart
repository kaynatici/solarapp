import 'expected_production.dart';
import 'report_constants.dart' show panelWallClock;

/// Bir saatin gerçek ve beklenen ortalama gücü.
class HourlyPerformance {
  final DateTime time;
  final double? actualW;
  final double? expectedW;
  final double? irradiance;

  const HourlyPerformance({required this.time, this.actualW, this.expectedW, this.irradiance});

  double? get ratio =>
      (actualW != null && expectedW != null && expectedW! > 0) ? actualW! / expectedW! : null;
}

enum PerformanceStatus { noData, calibrating, ready }

/// Verim kartının gösterdiği durum.
class PerformanceState {
  final PerformanceStatus status;
  final int calibrationHours;
  final int calibrationRequired;
  final HourlyPerformance? lastHour;

  /// Bugün, yeterli ışınımlı saatlerde toplam gerçek / toplam beklenen.
  final double? todayRatio;
  final List<HourlyPerformance> hours;

  /// Son [ExpectedModel.ardisikSaat] tamamlanmış güneşli saatin hepsinde verim düşükse
  /// ortalama oran; değilse null.
  final double? lowEfficiencyRatio;

  const PerformanceState({
    required this.status,
    this.calibrationHours = 0,
    this.calibrationRequired = ExpectedModel.minSaat,
    this.lastHour,
    this.todayRatio,
    this.hours = const [],
    this.lowEfficiencyRatio,
  });

  static const double lowRatio = ExpectedModel.oranEsigi;
  static const double minIrradiance = ExpectedModel.uyariMinIsinim;

  /// [panel] panel belgesi, [summaries] saatlik özetler (sıra önemsiz; son öğe
  /// yarım kalmış içinde bulunulan saat olabilir), [today] saha günü
  /// ([panelWallClock] ile), [now] tamamlanmış saatleri ayırmak için.
  static PerformanceState from(
    Map<String, dynamic>? panel,
    List<HourSummary> summaries, {
    required DateTime today,
    DateTime? now,
  }) {
    final sorted = [...summaries]..sort((a, b) => a.start.compareTo(b.start));
    final calibration = Calibration.fromJson(panel?['kalibrasyon']);

    if (calibration == null) {
      final done = eligibleHourCount(sorted);
      return PerformanceState(
        status: sorted.isEmpty ? PerformanceStatus.noData : PerformanceStatus.calibrating,
        calibrationHours: done,
        hours: [for (final s in sorted) _toPerformance(s, null)],
      );
    }

    final hours = [for (final s in sorted) _toPerformance(s, calibration)];
    final withRatio = hours.where((h) => h.ratio != null).toList();
    double actual = 0, expected = 0;
    for (final h in withRatio) {
      final t = panelWallClock(h.time);
      final sameDay = t.year == today.year && t.month == today.month && t.day == today.day;
      if (sameDay && (h.irradiance ?? 0) >= minIrradiance) {
        actual += h.actualW!;
        expected += h.expectedW!;
      }
    }

    // Uyarı yalnızca tamamlanmış saatlere bakar
    final cutoff = HourSummary.hourStartOf(now ?? DateTime.now());
    final completed = withRatio.where((h) => h.time.isBefore(cutoff)).toList();
    double? low;
    if (completed.length >= ExpectedModel.ardisikSaat) {
      final window = completed.sublist(completed.length - ExpectedModel.ardisikSaat);
      final allLow = window.every((h) => h.ratio! < lowRatio && (h.irradiance ?? 0) >= minIrradiance);
      if (allLow) low = window.fold<double>(0, (t, h) => t + h.ratio!) / window.length;
    }

    return PerformanceState(
      status: PerformanceStatus.ready,
      lastHour: withRatio.isEmpty ? null : withRatio.last,
      todayRatio: expected > 0 ? actual / expected : null,
      hours: hours,
      lowEfficiencyRatio: low,
    );
  }

  static HourlyPerformance _toPerformance(HourSummary s, Calibration? c) => HourlyPerformance(
        time: s.start,
        actualW: s.ortGuc,
        expectedW: expectedPower(s, c),
        irradiance: s.ortIsinim,
      );
}
