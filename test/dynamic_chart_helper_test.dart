import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:solar_app/models/chart_config.dart';
import 'package:solar_app/models/solar_data.dart';
import 'package:solar_app/utils/dynamic_chart_helper.dart';

void main() {
  group('dynamic_chart_helper Tests', () {
    test('formatTimeOnly saati ve dakikayı 2 haneli döndürür', () {
      final dt = DateTime(2026, 5, 10, 8, 5);
      expect(formatTimeOnly(dt), '08:05');
      final dt2 = DateTime(2026, 5, 10, 14, 45);
      expect(formatTimeOnly(dt2), '14:45');
    });

    test('buildDynamicChartData boş veri durumunda varsayılan aralıkları üretir', () {
      final config = ChartConfig(
        xParameter: 'Zaman',
        y1Parameter: 'Güç',
        y1Color: Colors.blue,
      );

      final chartData = buildDynamicChartData(
        dataList: [],
        config: config,
        isDark: false,
      );

      expect(chartData.minX, 0);
      expect(chartData.maxX, 1);
      expect(chartData.minY, 0);
      expect(chartData.maxY, 12);
      expect(chartData.lineBarsData.first.spots, isEmpty);
    });

    test('buildDynamicChartData null verileri atlar ve geçerli spotları ekler', () {
      final t1 = DateTime(2026, 5, 10, 10, 0);
      final t3 = DateTime(2026, 5, 10, 10, 20);

      final d1 = SolarData(
        time: t1,
        gerilim: 220,
        akim: 5,
        ortamSicaklik: 25,
        ortamNem: 40,
        panelSicaklik: 30,
        isinim: 500,
        rawGuc: 1100,
      );
      final d3 = SolarData(
        time: t3,
        gerilim: 220,
        akim: 10,
        ortamSicaklik: 26,
        ortamNem: 39,
        panelSicaklik: 32,
        isinim: 800,
        rawGuc: 2200,
      );

      final config = ChartConfig(
        xParameter: 'Zaman',
        y1Parameter: 'Güç',
        y1Color: Colors.teal,
      );

      final chartData = buildDynamicChartData(
        dataList: [d1, null, d3],
        config: config,
        isDark: true,
      );

      // Null atlandığı için 2 adet spot olmalı
      expect(chartData.lineBarsData.first.spots.length, 2);
      // X değerleri orijinal indekse göre (0 ve 2)
      expect(chartData.lineBarsData.first.spots[0].x, 0);
      expect(chartData.lineBarsData.first.spots[0].y, 1100);
      expect(chartData.lineBarsData.first.spots[1].x, 2);
      expect(chartData.lineBarsData.first.spots[1].y, 2200);
    });

    test('buildDynamicChartData Y2 parametresi seçildiğinde iki çizgi barı üretir', () {
      final t1 = DateTime(2026, 5, 10, 12, 0);
      final d1 = SolarData(
        time: t1,
        gerilim: 200,
        akim: 4,
        ortamSicaklik: 20,
        ortamNem: 50,
        panelSicaklik: 25,
        isinim: 400,
        rawGuc: 800,
      );

      final config = ChartConfig(
        xParameter: 'Zaman',
        y1Parameter: 'Güç',
        y2Parameter: 'Gerilim',
        y1Color: Colors.amber,
        y2Color: Colors.red,
      );

      final chartData = buildDynamicChartData(
        dataList: [d1],
        config: config,
        isDark: false,
      );

      expect(chartData.lineBarsData.length, 2);
      expect(chartData.lineBarsData[0].color, Colors.amber);
      expect(chartData.lineBarsData[1].color, Colors.red);
      expect(chartData.lineBarsData[0].spots.first.y, 800);
      expect(chartData.lineBarsData[1].spots.first.y, 200);
    });

    test('buildDynamicChartData normalizasyon açıkken maxY değerini 1.0 yapar', () {
      final t1 = DateTime(2026, 5, 10, 12, 0);
      final t2 = DateTime(2026, 5, 10, 12, 10);
      final d1 = SolarData(
        time: t1,
        gerilim: 200,
        akim: 4,
        ortamSicaklik: 20,
        ortamNem: 50,
        panelSicaklik: 25,
        isinim: 400,
        rawGuc: 800,
      );
      final d2 = SolarData(
        time: t2,
        gerilim: 220,
        akim: 5,
        ortamSicaklik: 22,
        ortamNem: 48,
        panelSicaklik: 27,
        isinim: 550,
        rawGuc: 1100,
      );

      final config = ChartConfig(
        xParameter: 'Zaman',
        y1Parameter: 'Güç',
        y1Color: Colors.green,
        isNormalized: true,
      );

      final chartData = buildDynamicChartData(
        dataList: [d1, d2],
        config: config,
        isDark: false,
      );

      expect(chartData.maxY, 1.0);
      // Normalized değerler 0.1 ile 0.9 arasında olmalı
      for (final spot in chartData.lineBarsData.first.spots) {
        expect(spot.y, inInclusiveRange(0.1, 0.9));
      }
    });

    test('buildDynamicChartData sayısal X parametresinde noktaları X değerine göre sıralar', () {
      final t1 = DateTime(2026, 5, 10, 12, 0);
      final t2 = DateTime(2026, 5, 10, 12, 10);
      // d1 ışınım 600, d2 ışınım 300
      final d1 = SolarData(
        time: t1,
        gerilim: 220,
        akim: 5,
        ortamSicaklik: 25,
        ortamNem: 40,
        panelSicaklik: 30,
        isinim: 600,
        rawGuc: 1100,
      );
      final d2 = SolarData(
        time: t2,
        gerilim: 200,
        akim: 4,
        ortamSicaklik: 20,
        ortamNem: 50,
        panelSicaklik: 25,
        isinim: 300,
        rawGuc: 800,
      );

      final config = ChartConfig(
        xParameter: 'Işınım',
        y1Parameter: 'Güç',
        y1Color: Colors.orange,
      );

      final chartData = buildDynamicChartData(
        dataList: [d1, d2],
        config: config,
        isDark: false,
      );

      // Sıralandığı için ilk spot d2 (x=300), ikinci spot d1 (x=600) olmalı
      expect(chartData.lineBarsData.first.spots[0].x, 300);
      expect(chartData.lineBarsData.first.spots[0].y, 800);
      expect(chartData.lineBarsData.first.spots[1].x, 600);
      expect(chartData.lineBarsData.first.spots[1].y, 1100);
    });
  });
}
