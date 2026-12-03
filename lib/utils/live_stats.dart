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
