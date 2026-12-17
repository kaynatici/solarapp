import '../models/report_constants.dart' show kDataDelayThresholdMinutes;
import '../models/solar_data.dart';
import '../services/live_series_service.dart';

/// Anlık sayfa için ham (ortalamasız) ölçümlerden türetilen değerler.
///
/// Tüm fonksiyonlar zamana göre artan sıralı ham seri bekler.
class LiveStats {
  LiveStats._();

  /// [from, to) aralığında üretilen enerjiyi (kWh) trapez yöntemiyle hesaplar.
  ///
  /// Ardışık iki ölçüm arasında kesinti varsa ([SolarSeriesBuffer.isGap]) o
  /// aralık sayılmaz; aralığın sınırını kesen parçalar orantılı olarak eklenir.
  static double energyKwhBetween(
    List<SolarData> series,
    DateTime from,
    DateTime to, {
    Duration expectedInterval = const Duration(minutes: 10),
  }) {
    double wh = 0;
    for (int i = 1; i < series.length; i++) {
      final a = series[i - 1];
      final b = series[i];
      if (!b.time.isAfter(from)) continue;
      if (!a.time.isBefore(to)) break;
      if (SolarSeriesBuffer.isGap(a.time, b.time, expectedInterval: expectedInterval)) continue;

      final spanMs = b.time.difference(a.time).inMilliseconds;
      if (spanMs <= 0) continue;
      double powerAt(DateTime t) =>
          a.guc + (b.guc - a.guc) * (t.difference(a.time).inMilliseconds / spanMs);

      final start = a.time.isBefore(from) ? from : a.time;
      final end = b.time.isAfter(to) ? to : b.time;
      final hours = end.difference(start).inMilliseconds / 3600000.0;
      if (hours <= 0) continue;
      wh += (powerAt(start) + powerAt(end)) / 2 * hours;
    }
    return wh / 1000.0;
  }

  /// [now] anından geriye [window] kadarlık ölçümler.
  static List<SolarData> lastWindow(List<SolarData> series, DateTime now, Duration window) {
    final cutoff = now.subtract(window);
    int lo = 0, hi = series.length;
    while (lo < hi) {
      final mid = (lo + hi) ~/ 2;
      if (series[mid].time.isBefore(cutoff)) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    return series.sublist(lo);
  }

  /// Üretim durdu sayılması için gereken en düşük ışınım (W/m²).
  static const double stoppedMinIrradiance = 200;

  /// Bu gücün (W) altı "üretim yok" sayılır; sensör sapması sıfırdan biraz farklı olabilir.
  static const double stoppedMaxWatts = 0.01;

  /// Güneş varken panel en az ~10 dakikadır güç üretmiyorsa son ışınımı, değilse
  /// null döner. Son 20 dakikadaki ölçümlerin tümüne bakar; böylece geçici tek
  /// bir ölçüm uyarı üretmez. Işınım sensörü veri göndermiyorsa karar verilemez.
  static double? stoppedIrradiance(List<SolarData> series, DateTime now) {
    if (series.isEmpty) return null;
    final latest = series.last;
    if (now.difference(latest.time).inMinutes >= kDataDelayThresholdMinutes) return null;
    final recent = lastWindow(series, latest.time, const Duration(minutes: 20));
    if (latest.time.difference(recent.first.time) < const Duration(minutes: 9)) return null;
    final stopped = recent.every((d) => (d.isinim ?? 0) >= stoppedMinIrradiance && d.guc.abs() <= stoppedMaxWatts);
    return stopped ? latest.isinim : null;
  }

  /// Son ölçümden yaklaşık [ago] önceki ölçüm. Ölçüm seyrekse ya da o civarda
  /// veri yoksa null döner (değişim gösterilmez).
  static SolarData? sampleAgo(
    List<SolarData> series, {
    Duration ago = const Duration(minutes: 10),
    Duration tolerance = const Duration(minutes: 15),
  }) {
    if (series.length < 2) return null;
    final latest = series.last;
    final target = latest.time.subtract(ago);
    for (int i = series.length - 2; i >= 0; i--) {
      final d = series[i];
      if (!d.time.isAfter(target)) {
        return target.difference(d.time) <= tolerance ? d : null;
      }
    }
    return null;
  }
}

/// Bir günün (veya günün bir kısmının) özeti.
class DaySummary {
  final double energyKwh;
  final SolarData? peak;
  final DateTime? firstProduction;
  final DateTime? lastProduction;
  final Duration productionTime;

  const DaySummary({
    required this.energyKwh,
    required this.peak,
    required this.firstProduction,
    required this.lastProduction,
    required this.productionTime,
  });

  static const empty =
      DaySummary(energyKwh: 0, peak: null, firstProduction: null, lastProduction: null, productionTime: Duration.zero);

  /// Ham ölçümlerden [from, to) aralığının özeti. Üretim, günün en yüksek
  /// gücünün %2'sini aşan ölçümler olarak sayılır.
  static DaySummary of(
    List<SolarData> series,
    DateTime from,
    DateTime to, {
    Duration expectedInterval = const Duration(minutes: 10),
  }) {
    final inRange = series.where((d) => !d.time.isBefore(from) && d.time.isBefore(to)).toList();
    if (inRange.isEmpty) return empty;

    SolarData peak = inRange.first;
    for (final d in inRange) {
      if (d.guc > peak.guc) peak = d;
    }
    final threshold = peak.guc * 0.02;
    DateTime? first, last;
    Duration produced = Duration.zero;
    for (int i = 0; i < inRange.length; i++) {
      final d = inRange[i];
      if (peak.guc > 0 && d.guc > threshold) {
        first ??= d.time;
        last = d.time;
        if (i > 0) {
          final p = inRange[i - 1];
          if (p.guc > threshold &&
              !SolarSeriesBuffer.isGap(p.time, d.time, expectedInterval: expectedInterval)) {
            produced += d.time.difference(p.time);
          }
        }
      }
    }
    return DaySummary(
      energyKwh: LiveStats.energyKwhBetween(series, from, to, expectedInterval: expectedInterval),
      peak: peak.guc > 0 ? peak : null,
      firstProduction: first,
      lastProduction: last,
      productionTime: produced,
    );
  }
}
