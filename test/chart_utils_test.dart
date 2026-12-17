import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:solar_app/models/solar_data.dart';
import 'package:solar_app/utils/chart_utils.dart';

void main() {
  group('ChartUtils Tests', () {
    test('getValue doğru parametre değerini döndürür', () {
      final data = SolarData(
        time: DateTime.now(),
        ortamSicaklik: 22.5,
        ortamNem: 45.0,
        panelSicaklik: 38.0,
        akim: 4.2,
        gerilim: 230.0,
        isinim: 750.0,
        rawGuc: 966.0,
      );

      expect(ChartUtils.getValue(data, 'Gerilim'), 230.0);
      expect(ChartUtils.getValue(data, 'Akım'), 4.2);
      expect(ChartUtils.getValue(data, 'Güç'), 966.0);
      expect(ChartUtils.getValue(data, 'Ortam Sıcaklığı'), 22.5);
      expect(ChartUtils.getValue(data, 'Ortam Nemi'), 45.0);
      expect(ChartUtils.getValue(data, 'Panel Sıcaklığı'), 38.0);
      expect(ChartUtils.getValue(data, 'Işınım'), 750.0);
    });

    test('getUnit doğru birimleri döndürür', () {
      expect(ChartUtils.getUnit('Gerilim'), 'V');
      expect(ChartUtils.getUnit('Akım'), 'A');
      expect(ChartUtils.getUnit('Güç'), 'W');
      expect(ChartUtils.getUnit('Ortam Sıcaklığı'), '°C');
      expect(ChartUtils.getUnit('Ortam Nemi'), '%');
      expect(ChartUtils.getUnit('Işınım'), 'W/m²');
    });

    test('colorOptions Turuncu içerir, getColorFromName ve getColorName tutarlıdır ve bilinmeyen renk Teal döner', () {
      expect(ChartUtils.colorOptions.contains('Turuncu'), isTrue);
      expect(ChartUtils.getColorFromName('Turuncu'), Colors.orange);
      expect(ChartUtils.getColorName(Colors.orange), 'Turuncu');

      // Bilinmeyen renk adında varsayılan Teal dönmeli
      expect(ChartUtils.getColorFromName('BilinmeyenRenk'), const Color(0xFF00897B));
      // Bilinmeyen Color nesnesinde varsayılan 'Teal' dönmeli
      expect(ChartUtils.getColorName(Colors.transparent), 'Teal');
    });

    test('downsampleSeries 300 üzeri noktayı hedef sayıya indirger', () {
      final List<SolarData> largeList = [];
      final base = DateTime(2026, 10, 26, 0, 0, 0);

      // 1440 dakikalık (24 saatlik) veri simüle et
      for (int i = 0; i < 1440; i++) {
        largeList.add(SolarData(
          time: base.add(Duration(minutes: i)),
          ortamSicaklik: 20.0 + (i % 10),
          ortamNem: 50.0,
          panelSicaklik: 35.0,
          akim: 5.0,
          gerilim: 220.0,
          isinim: 600.0,
          rawGuc: 1100.0,
        ));
      }

      final downsampled = ChartUtils.downsampleSeries(largeList, targetCount: 280);

      // İndirgenmiş listenin uzunluğu hedef sayı civarında olmalı
      expect(downsampled.length, 280);
      // Ortalama güç değeri korunmuş olmalı
      expect(downsampled.first.guc, closeTo(1100.0, 1.0));
      // İlk ve son zaman sınırları doğru olmalı
      expect(downsampled.first.time.isAfter(base.subtract(const Duration(minutes: 1))), isTrue);
      expect(downsampled.last.time.isBefore(base.add(const Duration(minutes: 1441))), isTrue);
    });

    test('normalizeValue 0.1 ile 0.9 arasına sıkıştırır', () {
      expect(ChartUtils.normalizeValue(10, 10, 100), 0.1);
      expect(ChartUtils.normalizeValue(100, 10, 100), 0.9);
      expect(ChartUtils.normalizeValue(55, 10, 100), closeTo(0.5, 0.01));
    });

    test('groupAndAverageBlocks boş girdi durumunda boş liste döndürür', () {
      final result = ChartUtils.groupAndAverageBlocks([]);
      expect(result, isEmpty);
    });

    test('groupAndAverageBlocks tek kayıt için veriyi ve rawGuc değerini korur', () {
      final t = DateTime(2026, 10, 27, 14, 5, 30);
      final single = SolarData(
        time: t,
        ortamSicaklik: 25.0,
        ortamNem: 40.0,
        panelSicaklik: 35.0,
        akim: 5.0,
        gerilim: 200.0,
        isinim: 800.0,
        rawGuc: 1050.0,
      );

      final result = ChartUtils.groupAndAverageBlocks([single]);
      expect(result.length, 1);
      final item = result.first;
      expect(item.time, DateTime(2026, 10, 27, 14, 0));
      expect(item.rawGuc, 1050.0);
      expect(item.guc, 1050.0);
      expect(item.ortamSicaklik, 25.0);
      expect(item.akim, 5.0);
      expect(item.gerilim, 200.0);
    });

    test('groupAndAverageBlocks aynı blokta çoklu kayıt olduğunda ortalama alır ve ortalama güç rawGuc ortalamasıdır (akim * gerilim değildir)', () {
      final base = DateTime(2026, 10, 27, 10, 0, 0);
      // 1. Kayıt: akim = 2, gerilim = 100 -> akim*gerilim = 200, rawGuc = 300
      final r1 = SolarData(
        time: base.add(const Duration(minutes: 2)),
        ortamSicaklik: 20.0,
        ortamNem: 50.0,
        panelSicaklik: 30.0,
        akim: 2.0,
        gerilim: 100.0,
        isinim: 400.0,
        rawGuc: 300.0,
      );

      // 2. Kayıt: akim = 8, gerilim = 200 -> akim*gerilim = 1600, rawGuc = 700
      final r2 = SolarData(
        time: base.add(const Duration(minutes: 7)),
        ortamSicaklik: 30.0,
        ortamNem: 60.0,
        panelSicaklik: 40.0,
        akim: 8.0,
        gerilim: 200.0,
        isinim: 600.0,
        rawGuc: 700.0,
      );

      final result = ChartUtils.groupAndAverageBlocks([r1, r2]);
      expect(result.length, 1);
      final block = result.first;

      // Ortalama akım = (2 + 8) / 2 = 5.0
      // Ortalama gerilim = (100 + 200) / 2 = 150.0
      // Eğer avgAkim * avgGerilim yapılsaydı 5.0 * 150.0 = 750.0 çıkardı.
      // Ancak kural gereği ortalama güç rawGuc ortalaması olmalıdır: (300 + 700) / 2 = 500.0!
      expect(block.akim, 5.0);
      expect(block.gerilim, 150.0);
      expect(block.rawGuc, 500.0);
      expect(block.guc, 500.0);
      expect(block.guc, isNot(equals(block.akim * block.gerilim)));
      expect(block.ortamSicaklik, 25.0);
      expect(block.ortamNem, 55.0);
      expect(block.panelSicaklik, 35.0);
      expect(block.isinim, 500.0);
    });

    test('groupAndAverageBlocks rawGuc bulunmayan kayıtlarda akim * gerilim hesabını rawGuc olarak taşır', () {
      final base = DateTime(2026, 10, 27, 11, 0, 0);
      final r1 = SolarData(
        time: base.add(const Duration(minutes: 1)),
        ortamSicaklik: 20.0,
        ortamNem: 50.0,
        panelSicaklik: 30.0,
        akim: 4.0,
        gerilim: 100.0, // guc = 400
        isinim: 400.0,
      );
      final r2 = SolarData(
        time: base.add(const Duration(minutes: 8)),
        ortamSicaklik: 20.0,
        ortamNem: 50.0,
        panelSicaklik: 30.0,
        akim: 6.0,
        gerilim: 100.0, // guc = 600
        isinim: 400.0,
      );

      final result = ChartUtils.groupAndAverageBlocks([r1, r2]);
      expect(result.length, 1);
      final block = result.first;

      // (400 + 600) / 2 = 500.0
      expect(block.rawGuc, 500.0);
      expect(block.guc, 500.0);
    });

    test('getNormalizedValues eski koddan türetilen beklenen değerleri üretir (boş, tek eleman, hepsi eşit, normal aralık, negatif)', () {
      // 1. Boş liste
      expect(ChartUtils.getNormalizedValues([]), isEmpty);

      // 2. Tek eleman (max == min -> 0.5)
      expect(ChartUtils.getNormalizedValues([42.0]), [0.5]);

      // 3. Hepsi eşit (max == min -> 0.5)
      expect(ChartUtils.getNormalizedValues([10.0, 10.0, 10.0]), [0.5, 0.5, 0.5]);

      // 4. Normal aralık ([0.0, 50.0, 100.0] -> [0.1, 0.5, 0.9])
      final normalResult = ChartUtils.getNormalizedValues([0.0, 50.0, 100.0]);
      expect(normalResult.length, 3);
      expect(normalResult[0], closeTo(0.1, 0.000001));
      expect(normalResult[1], closeTo(0.5, 0.000001));
      expect(normalResult[2], closeTo(0.9, 0.000001));

      // 5. Negatif değerler ([-100.0, -50.0, 0.0] -> [0.1, 0.5, 0.9])
      final negativeResult = ChartUtils.getNormalizedValues([-100.0, -50.0, 0.0]);
      expect(negativeResult.length, 3);
      expect(negativeResult[0], closeTo(0.1, 0.000001));
      expect(negativeResult[1], closeTo(0.5, 0.000001));
      expect(negativeResult[2], closeTo(0.9, 0.000001));
    });
  });

  mainEksen();
}

void mainEksen() {
  group('Eksen ve değer biçimi', () {
    test('niceStep yuvarlak adım verir', () {
      expect(ChartUtils.niceStep(1.6), closeTo(0.5, 1e-12));
      expect(ChartUtils.niceStep(0.12), closeTo(0.02, 1e-12));
      expect(ChartUtils.niceStep(800), 200);
      expect(ChartUtils.decimalsForStep(0.02), 2);
      expect(ChartUtils.decimalsForStep(200), 0);
    });

    test('Küçük akım, gerilim ve güç grafikte mA, mV, mW yazılır', () {
      expect(ChartUtils.quantity(0.0002, 'Akım').toString(), '0.20 mA');
      expect(ChartUtils.quantity(4.77, 'Gerilim').toString(), '4.77 V');
      expect(ChartUtils.quantity(0.05, 'Işınım').toString(), '0.050 W/m²');
      expect(ChartUtils.axisLabel(0.0002, step: 0.0001, maxAbs: 0.0005, parameter: 'Akım'), '0.2 mA');
      expect(ChartUtils.axisLabel(0.04, step: 0.02, maxAbs: 0.06, parameter: 'Gerilim'), '40 mV');
      expect(ChartUtils.axisLabel(0, step: 0.5, maxAbs: 2, parameter: 'Güç'), '0.0');
      expect(ChartUtils.changeText(0.0001, 0.0003, 'Akım'), '+0.10');
      expect(ChartUtils.changeText(-0.1, 4.77, 'Gerilim'), '-0.10');
      expect(ChartUtils.changeText(0.001, 4.77, 'Gerilim'), isNull);
    });

    test('formatValue büyüklüğe göre ondalık seçer', () {
      expect(ChartUtils.formatValue(0.1234), '0.123');
      expect(ChartUtils.formatValue(1.234), '1.23');
      expect(ChartUtils.formatValue(12.34), '12.3');
      expect(ChartUtils.formatValue(1234.5), '1235');
    });

    test('relativeTime', () {
      final now = DateTime(2026, 1, 1, 12);
      expect(ChartUtils.relativeTime(now.subtract(const Duration(seconds: 2)), now), 'şimdi');
      expect(ChartUtils.relativeTime(now.subtract(const Duration(seconds: 42)), now), '42 sn önce');
      expect(ChartUtils.relativeTime(now.subtract(const Duration(minutes: 5)), now), '5 dk önce');
      expect(ChartUtils.relativeTime(now.subtract(const Duration(hours: 3)), now), '3 sa önce');
    });
  });

  group('İkinci eksen', () {
    test('niceCeil 1/2/5 katlarına yukarı yuvarlar', () {
      expect(ChartUtils.niceCeil(0.7), 1);
      expect(ChartUtils.niceCeil(1.2), 2);
      expect(ChartUtils.niceCeil(3), 5);
      expect(ChartUtils.niceCeil(51), 100);
      expect(ChartUtils.niceCeil(0), 1);
    });

    test('secondaryAxis aralığı aynı çizgi sayısıyla kapsar', () {
      for (final c in [(0.0, 750.0, 4), (120.0, 760.0, 5), (0.1, 1.6, 3), (-5.0, 12.0, 4), (300.0, 300.0, 4)]) {
        final ax = ChartUtils.secondaryAxis(c.$1, c.$2, c.$3);
        expect(ax.step, greaterThan(0));
        expect(ax.min, lessThanOrEqualTo(c.$1));
        expect(ax.min + c.$3 * ax.step, greaterThanOrEqualTo(c.$2));
        if (c.$1 >= 0) expect(ax.min, greaterThanOrEqualTo(0));
      }
    });
  });
}
