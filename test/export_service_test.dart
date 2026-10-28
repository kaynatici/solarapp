import 'package:excel/excel.dart' hide Border;
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:solar_app/models/report_constants.dart';
import 'package:solar_app/services/export_service.dart';
import 'package:solar_app/services/solar_repository.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('ExportService calculateRowEnergyKwh Tests', () {
    test('Ardışık 10 dk kayıtlar için gerçek farkı (10 dk) kullanır', () {
      final current = {
        'zaman_damgasi': '2026-10-27 12:00:00',
        'akim': 5.0,
        'gerilim': 200.0, // 1000 W
      };
      final next = {
        'zaman_damgasi': '2026-10-27 12:10:00',
      };

      final energy = ExportService.calculateRowEnergyKwh(
        currentData: current,
        nextData: next,
      );

      final expected = SolarRepository.calculateSingleRecordEnergyKwh(1000.0, 10.0);
      expect(energy, closeTo(expected, 0.000001));
      expect(energy, closeTo(1000.0 * 10.0 / 60000.0, 0.000001));
    });

    test('Gece boşluğu / kesinti (> 25 dk) durumunda kMeasurementIntervalMinutes (10 dk) süresine düşer', () {
      final current = {
        'zaman_damgasi': '2026-10-27 17:00:00',
        'uretim': 600.0,
      };
      // 14 saat sonraki sonraki kayıt (gece boşluğu: 840 dakika > 25 dakika)
      final next = {
        'zaman_damgasi': '2026-10-28 07:00:00',
      };

      final energy = ExportService.calculateRowEnergyKwh(
        currentData: current,
        nextData: next,
      );

      // 840 dk değil, varsayılan kMeasurementIntervalMinutes (10 dk) kullanılmalı
      final expected = SolarRepository.calculateSingleRecordEnergyKwh(600.0, kMeasurementIntervalMinutes.toDouble());
      expect(energy, closeTo(expected, 0.000001));
      expect(energy, closeTo(600.0 * 10.0 / 60000.0, 0.000001));
    });

    test('Tek kayıt (nextData == null) durumunda kMeasurementIntervalMinutes (10 dk) kullanır', () {
      final current = {
        'zaman_damgasi': '2026-10-27 13:00:00',
        'guc': 1200.0,
      };

      final energy = ExportService.calculateRowEnergyKwh(
        currentData: current,
        nextData: null,
      );

      final expected = SolarRepository.calculateSingleRecordEnergyKwh(1200.0, kMeasurementIntervalMinutes.toDouble());
      expect(energy, closeTo(expected, 0.000001));
      expect(energy, closeTo(1200.0 * 10.0 / 60000.0, 0.000001));
    });

    test('enerji_kwh alanı mevcutsa hesaplama yapmadan doğrudan o değeri döndürür', () {
      final current = {
        'zaman_damgasi': '2026-10-27 14:00:00',
        'akim': 10.0,
        'gerilim': 220.0,
        'uretim': 2200.0,
        'enerji_kwh': 3.456,
      };
      final next = {
        'zaman_damgasi': '2026-10-27 14:10:00',
      };

      final energy = ExportService.calculateRowEnergyKwh(
        currentData: current,
        nextData: next,
      );

      expect(energy, equals(3.456));
    });

    test('25 dk altındaki ara süreler (ör. 15 dk) için gerçek süreyi kullanır', () {
      final current = {
        'zaman_damgasi': '2026-10-27 11:00:00',
        'uretim': 800.0,
      };
      final next = {
        'zaman_damgasi': '2026-10-27 11:15:00', // 15 dakika fark <= 25 dk
      };

      final energy = ExportService.calculateRowEnergyKwh(
        currentData: current,
        nextData: next,
      );

      final expected = SolarRepository.calculateSingleRecordEnergyKwh(800.0, 15.0);
      expect(energy, closeTo(expected, 0.000001));
      expect(energy, closeTo(800.0 * 15.0 / 60000.0, 0.000001));
    });
  });

  group('ExportService toPdfSafeString Tests', () {
    test('Türkçe karakterleri ASCII eşdeğerlerine dönüştürür', () {
      expect(ExportService.toPdfSafeString('ışüğöç'), equals('isugoc'));
      expect(ExportService.toPdfSafeString('IŞÜĞÖÇ'), equals('ISUGOC'));
      expect(ExportService.toPdfSafeString('Aylık'), equals('Aylik'));
      expect(ExportService.toPdfSafeString('Mevsimlik'), equals('Mevsimlik'));
      expect(ExportService.toPdfSafeString('Güneş Enerjisi'), equals('Gunes Enerjisi'));
    });
  });

  group('ExportService Excel Generation Tests', () {
    test('buildExcelDocument ve generateExcelBytes geçerli Excel verisi üretir', () {
      final records = [
        {
          'zaman_damgasi': '2026-10-27 10:00:00',
          'ortam_sicaklik': 22.5,
          'ortam_nem': 45.0,
          'panel_sicaklik': 35.0,
          'akim': 4.5,
          'gerilim': 220.0,
          'isinim': 750.0,
          'uretim': 990.0,
        },
        {
          'zaman_damgasi': '2026-10-27 10:10:00',
          'ortam_sicaklik': 23.0,
          'ortam_nem': 44.0,
          'panel_sicaklik': 36.5,
          'akim': 4.6,
          'gerilim': 220.0,
          'isinim': 760.0,
          'uretim': 1012.0,
        },
      ];

      final excel = ExportService.buildExcelDocument(records);
      expect(excel.tables.containsKey('Solar_Veriler'), isTrue);
      expect(excel.tables.containsKey('Sheet1'), isFalse);

      final bytes = ExportService.generateExcelBytes(records);
      expect(bytes, isNotNull);
      expect(bytes!.isNotEmpty, isTrue);
    });

    test('İki geçerli kaydın arasında bozuk kayıt olduğunda Excel bozuk kaydı eler ve diffMins doğru çiftten hesaplanır', () {
      final records = [
        {
          'zaman_damgasi': '2026-10-27 12:00:00',
          'akim': 5.0,
          'gerilim': 200.0, // 1000 W
        },
        {
          // Araya giren bozuk/null kayıt
          'zaman_damgasi': null,
          'akim': 2.0,
          'gerilim': 200.0,
        },
        {
          'zaman_damgasi': '2026-10-27 12:10:00',
          'akim': 5.0,
          'gerilim': 200.0, // 1000 W
        },
      ];

      final excel = ExportService.buildExcelDocument(records);
      final sheet = excel['Solar_Veriler'];

      // Başlık + 2 geçerli kayıt = 3 satır
      expect(sheet.maxRows, equals(3));

      // 1. veri satırında enerji hesabı ardışık sonraki geçerli kayıt (12:10) ile 10 dk üzerinden yapılmalıdır
      final expectedEnergy = SolarRepository.calculateSingleRecordEnergyKwh(1000.0, 10.0);
      final energyCell = sheet.cell(CellIndex.indexByColumnRow(columnIndex: 9, rowIndex: 1));
      expect((energyCell.value as DoubleCellValue).value, closeTo(expectedEnergy, 0.000001));
    });
  });

  group('ExportService PDF Generation Tests', () {
    test('generatePdfBytes geçerli PDF baytları üretir ve kMaxReportRecords uyarısını koşullu ekler', () async {
      final font = pw.Font.helvetica();
      final boldFont = pw.Font.helveticaBold();

      final bytesWithoutLimit = await ExportService.generatePdfBytes(
        reportType: 'Aylık',
        periodRange: 'Ekim 2026',
        avgPower: 1250.5,
        totalEnergy: 45.2,
        totalIncome: 113.0,
        reportLimitReached: false,
        now: DateTime(2026, 10, 27, 12, 0),
        font: font,
        boldFont: boldFont,
      );
      expect(bytesWithoutLimit, isNotNull);
      expect(bytesWithoutLimit.isNotEmpty, isTrue);

      final bytesWithLimit = await ExportService.generatePdfBytes(
        reportType: 'Aylık',
        periodRange: 'Ekim 2026',
        avgPower: 1250.5,
        totalEnergy: 45.2,
        totalIncome: 113.0,
        reportLimitReached: true,
        now: DateTime(2026, 10, 27, 12, 0),
        font: font,
        boldFont: boldFont,
      );
      expect(bytesWithLimit, isNotNull);
      expect(bytesWithLimit.isNotEmpty, isTrue);
      // Limit uyarısı içeren sayfa boyutu biraz daha büyüktür
      expect(bytesWithLimit.length, greaterThan(bytesWithoutLimit.length));
    });

    test('generatePdfBytes varsayılan Noto Sans fontu ile Türkçe karakterleri yükler ve PDF üretir', () async {
      final bytes = await ExportService.generatePdfBytes(
        reportType: 'Aylık',
        periodRange: 'Ekim 2026',
        avgPower: 1250.5,
        totalEnergy: 45.2,
        totalIncome: 113.0,
        reportLimitReached: false,
        now: DateTime(2026, 10, 27, 12, 0),
      );
      expect(bytes, isNotNull);
      expect(bytes.isNotEmpty, isTrue);
    });
  });
}
