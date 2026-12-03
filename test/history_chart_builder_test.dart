import 'package:fl_chart/fl_chart.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:solar_app/models/chart_config.dart';
import 'package:solar_app/models/solar_data.dart';
import 'package:solar_app/utils/history_chart_builder.dart';

final day = DateTime(2026, 1, 15);

SolarData o(int minute, {double guc = 0.7, double isinim = 450, double ortam = 5}) => SolarData(
      time: day.add(Duration(minutes: minute)),
      ortamSicaklik: ortam,
      ortamNem: 50,
      panelSicaklik: 10,
      akim: 0.1,
      gerilim: 5,
      isinim: isinim,
      rawGuc: guc,
    );

void main() {
  test('Farklı birimler sağda ikinci eksen alır, sol eksen gücü ezmez', () {
    final data = [for (int m = 600; m < 660; m += 10) o(m, guc: 0.6 + m / 6000, isinim: 400 + m / 10)];
    final d = buildHistoryChartData(
      data: data,
      config: ChartConfig(xParameter: 'Zaman', y1Parameter: 'Güç', y2Parameter: 'Işınım'),
      day: day,
      isDark: false,
    );
    expect(d.titlesData.rightTitles.sideTitles.showTitles, isTrue);
    expect(d.maxY, lessThan(5));
    expect(d.minX, 0);
    expect(d.maxX, 24);
    // Zaman ekseni günün saatidir
    expect(d.lineBarsData.last.spots.first.x, closeTo(10, 1e-9));
  });

  test('Eksi değerler kesilmez', () {
    final data = [o(60, ortam: -4), o(70, ortam: -2), o(80, ortam: 3)];
    final d = buildHistoryChartData(
      data: data,
      config: ChartConfig(xParameter: 'Zaman', y1Parameter: 'Ortam Sıcaklığı'),
      day: day,
      isDark: false,
    );
    expect(d.minY, lessThanOrEqualTo(-4));
    expect(d.extraLinesData.horizontalLines, isNotEmpty); // sıfır çizgisi
  });

  test('Veri kesintisinde çizgi kesilir', () {
    final data = [o(600), o(610), o(720), o(730)];
    final d = buildHistoryChartData(
      data: data,
      config: ChartConfig(xParameter: 'Zaman', y1Parameter: 'Güç'),
      day: day,
      isDark: false,
    );
    expect(d.lineBarsData.single.spots.where((s) => s == FlSpot.nullSpot), hasLength(1));
  });

  test('Yoğun veri seyreltilince kesinti korunur, sahte kesinti eklenmez', () {
    // 10 sn aralık, 06:00–18:00; 13:00–13:40 arası veri yok.
    final data = <SolarData>[
      for (int s = 6 * 3600; s < 18 * 3600; s += 10)
        if (s < 13 * 3600 || s >= 13 * 3600 + 40 * 60)
          SolarData(
            time: day.add(Duration(seconds: s)),
            ortamSicaklik: 5,
            ortamNem: 50,
            panelSicaklik: 10,
            akim: 0.1,
            gerilim: 5,
            isinim: 400,
            rawGuc: 0.7,
          ),
    ];
    final d = buildHistoryChartData(
      data: data,
      config: ChartConfig(xParameter: 'Zaman', y1Parameter: 'Güç'),
      day: day,
      isDark: false,
      expectedInterval: const Duration(seconds: 10),
    );
    final spots = d.lineBarsData.single.spots;
    expect(spots.length, lessThan(420));
    final gapIdx = spots.indexOf(FlSpot.nullSpot);
    expect(spots.where((s) => s == FlSpot.nullSpot), hasLength(1));
    expect(spots[gapIdx - 1].x, lessThanOrEqualTo(13));
    expect(spots[gapIdx + 1].x, greaterThanOrEqualTo(13 + 40 / 60));
  });

  test('Önceki gün soluk ve kesikli çizgi olarak eklenir', () {
    final prev = [for (final x in [o(600), o(610)]) SolarData.fromJsonOrNull({...x.toJson(), 'zaman_damgasi': x.time.subtract(const Duration(days: 1)).millisecondsSinceEpoch})!];
    final config = ChartConfig(xParameter: 'Zaman', y1Parameter: 'Güç', compareYesterday: true);
    final d = buildHistoryChartData(data: [o(600), o(610)], compare: prev, config: config, day: day, isDark: false);
    expect(d.lineBarsData, hasLength(2));
    expect(d.lineBarsData.first.dashArray, isNotNull);
    expect(d.lineBarsData.first.spots.first.x, closeTo(10, 1e-9)); // aynı saat hizasında
  });

  test('X zaman değilse nokta bulutu', () {
    final d = buildHistoryChartData(
      data: [o(600, guc: 0.5, isinim: 300), o(610, guc: 0.8, isinim: 500)],
      config: ChartConfig(xParameter: 'Işınım', y1Parameter: 'Güç'),
      day: day,
      isDark: false,
    );
    expect(d.lineBarsData.single.barWidth, 0);
    expect(d.lineBarsData.single.dotData.show, isTrue);
  });
}
