import 'package:flutter_test/flutter_test.dart';
import 'package:solar_app/models/solar_data.dart';
import 'package:solar_app/utils/live_stats.dart';

SolarData p(DateTime t, double guc) =>
    SolarData(time: t, ortamSicaklik: 0, ortamNem: 0, panelSicaklik: 0, akim: 0, gerilim: 0, isinim: 0, rawGuc: guc);

void main() {
  final t0 = DateTime(2026, 6, 15, 10);

  group('LiveStats.energyKwhBetween', () {
    test('Sabit güçte enerji güç × süre olur', () {
      final s = [for (int i = 0; i <= 6; i++) p(t0.add(Duration(minutes: 10 * i)), 100)];
      expect(LiveStats.energyKwhBetween(s, t0, t0.add(const Duration(hours: 1))), closeTo(0.1, 1e-9));
    });

    test('Aralık sınırını kesen parça orantılı sayılır', () {
      final s = [p(t0, 100), p(t0.add(const Duration(minutes: 10)), 100)];
      final from = t0.add(const Duration(minutes: 5));
      expect(LiveStats.energyKwhBetween(s, from, from.add(const Duration(hours: 1))),
          closeTo(100 * 5 / 60 / 1000, 1e-9));
    });

    test('Veri kesintisi enerji sayılmaz', () {
      final s = [p(t0, 100), p(t0.add(const Duration(hours: 2)), 100)];
      expect(LiveStats.energyKwhBetween(s, t0, t0.add(const Duration(hours: 3))), 0);
    });

    test('Doğrusal artışta trapez ortalaması alınır', () {
      final s = [p(t0, 0), p(t0.add(const Duration(minutes: 10)), 60)];
      expect(LiveStats.energyKwhBetween(s, t0, t0.add(const Duration(hours: 1))), closeTo(30 * 10 / 60 / 1000, 1e-9));
    });
  });

  group('LiveStats.sampleAgo', () {
    test('Sık ölçümde 10 dk önceki nokta bulunur', () {
      final s = [for (int i = 0; i <= 120; i++) p(t0.add(Duration(seconds: 10 * i)), i.toDouble())];
      final ago = LiveStats.sampleAgo(s)!;
      expect(s.last.time.difference(ago.time), const Duration(minutes: 10));
    });

    test('10 dk önce civarında veri yoksa null döner', () {
      final s = [p(t0, 1), p(t0.add(const Duration(hours: 2)), 2)];
      expect(LiveStats.sampleAgo(s), isNull);
      expect(LiveStats.sampleAgo([p(t0, 1)]), isNull);
    });
  });

  test('LiveStats.lastWindow son pencereyi döner', () {
    final s = [for (int i = 0; i < 10; i++) p(t0.add(Duration(minutes: 10 * i)), 0)];
    final w = LiveStats.lastWindow(s, t0.add(const Duration(minutes: 90)), const Duration(minutes: 30));
    expect(w.length, 4);
  });

  test('DaySummary üretim süresi, en yüksek güç ve enerjiyi bulur', () {
    final s = [
      p(t0, 0),
      p(t0.add(const Duration(minutes: 10)), 50),
      p(t0.add(const Duration(minutes: 20)), 100),
      p(t0.add(const Duration(minutes: 30)), 50),
      p(t0.add(const Duration(minutes: 40)), 0),
    ];
    final sum = DaySummary.of(s, t0, t0.add(const Duration(hours: 1)));
    expect(sum.peak!.guc, 100);
    expect(sum.firstProduction, t0.add(const Duration(minutes: 10)));
    expect(sum.lastProduction, t0.add(const Duration(minutes: 30)));
    expect(sum.productionTime, const Duration(minutes: 20));
    expect(sum.energyKwh, closeTo(100 * 40 / 60 / 2 / 1000, 1e-9));
    expect(DaySummary.of(const [], t0, t0).peak, isNull);
  });

  group('stoppedIrradiance', () {
    final now = DateTime(2026, 6, 15, 12);
    SolarData olcum(int dkOnce, {double guc = 0, double? isinim = 600}) => SolarData(
          time: now.subtract(Duration(minutes: dkOnce)),
          ortamSicaklik: null,
          ortamNem: null,
          panelSicaklik: null,
          akim: 0,
          gerilim: 0,
          isinim: isinim,
          rawGuc: guc,
        );

    test('Güneş varken güç en az 10 dakikadır sıfırsa uyarır', () {
      expect(LiveStats.stoppedIrradiance([olcum(31, guc: 1), olcum(12), olcum(2)], now), 600);
      expect(LiveStats.stoppedIrradiance([for (var i = 15; i >= 0; i--) olcum(i)], now), 600);
    });

    test('Üretim, az ışık, kısa süre, eski veri veya eksik sensörde uyarmaz', () {
      expect(LiveStats.stoppedIrradiance([], now), isNull);
      expect(LiveStats.stoppedIrradiance([olcum(12, guc: 0.03), olcum(2)], now), isNull);
      expect(LiveStats.stoppedIrradiance([olcum(12, isinim: 80), olcum(2)], now), isNull);
      expect(LiveStats.stoppedIrradiance([olcum(5), olcum(2)], now), isNull);
      expect(LiveStats.stoppedIrradiance([olcum(40), olcum(30)], now), isNull);
      expect(LiveStats.stoppedIrradiance([olcum(12, isinim: null), olcum(2, isinim: null)], now), isNull);
    });
  });
}
