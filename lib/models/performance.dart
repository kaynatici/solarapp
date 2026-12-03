import 'report_constants.dart' show panelWallClock;
import 'solar_data.dart' show parseZdToDateTime;

/// Saatlik "gerçek / beklenen üretim" kaydı (Cloud Function `saatlikOzetle` yazar).
class HourlyPerformance {
  final DateTime time;
  final double? actualW;
  final double? expectedW;
  final double? irradiance;

  const HourlyPerformance({required this.time, this.actualW, this.expectedW, this.irradiance});

  double? get ratio =>
      (actualW != null && expectedW != null && expectedW! > 0) ? actualW! / expectedW! : null;

  static HourlyPerformance? fromJson(Map<String, dynamic> json) {
    final t = parseZdToDateTime(json['zaman_damgasi']);
    if (t == null) return null;
    double? n(Object? v) => v is num ? v.toDouble() : null;
    return HourlyPerformance(
      time: t,
      actualW: n(json['ortGuc']),
      expectedW: n(json['beklenenGuc']),
      irradiance: n(json['ortIsinim']),
    );
  }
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

  const PerformanceState({
    required this.status,
    this.calibrationHours = 0,
    this.calibrationRequired = 20,
    this.lastHour,
    this.todayRatio,
    this.hours = const [],
  });

  /// Oran bu değerin altındaysa "düşük" kabul edilir (sunucudaki uyarı eşiğiyle aynı).
  static const double lowRatio = 0.7;
  static const double minIrradiance = 200;

  /// [panel] panel belgesi, [hourly] saatlik belgeler (sıra önemsiz),
  /// [today] saha günü ([panelWallClock] ile).
  static PerformanceState from(
    Map<String, dynamic>? panel,
    List<Map<String, dynamic>> hourly, {
    required DateTime today,
  }) {
    final hours = hourly.map(HourlyPerformance.fromJson).whereType<HourlyPerformance>().toList()
      ..sort((a, b) => a.time.compareTo(b.time));
    final calibrated = panel?['kalibrasyon'] is Map;
    final progress = panel?['kalibrasyonIlerleme'];
    final done = progress is Map ? (progress['uygunSaat'] as num?)?.toInt() ?? 0 : 0;
    final required = progress is Map ? (progress['gerekli'] as num?)?.toInt() ?? 20 : 20;

    if (!calibrated) {
      return PerformanceState(
        status: hours.isEmpty && done == 0 ? PerformanceStatus.noData : PerformanceStatus.calibrating,
        calibrationHours: done,
        calibrationRequired: required,
        hours: hours,
      );
    }

    final withExpected = hours.where((h) => h.ratio != null).toList();
    double actual = 0, expected = 0;
    for (final h in withExpected) {
      final t = panelWallClock(h.time);
      final sameDay = t.year == today.year && t.month == today.month && t.day == today.day;
      if (sameDay && (h.irradiance ?? 0) >= minIrradiance) {
        actual += h.actualW!;
        expected += h.expectedW!;
      }
    }
    return PerformanceState(
      status: PerformanceStatus.ready,
      lastHour: withExpected.isEmpty ? null : withExpected.last,
      todayRatio: expected > 0 ? actual / expected : null,
      hours: hours,
    );
  }
}
