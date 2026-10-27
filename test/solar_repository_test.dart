import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:solar_app/models/solar_data.dart';
import 'package:solar_app/services/solar_repository.dart';

void main() {
  group('parseZdToDateTime Tests', () {
    test('Timestamp türünü doğru DateTime nesnesine çevirir', () {
      final expected = DateTime(2026, 10, 27, 14, 30, 0);
      final timestamp = Timestamp.fromDate(expected);

      final result = parseZdToDateTime(timestamp);
      expect(result, equals(expected));
    });

    test('13 haneli epoch milisaniye (int) değerini doğru çevirir', () {
      final expected = DateTime(2026, 10, 27, 14, 30, 0);
      final ms = expected.millisecondsSinceEpoch; // 13 haneli

      final result = parseZdToDateTime(ms);
      expect(result, equals(expected));
    });

    test('10 haneli epoch saniye (int) değerini milisaniyeye genişleterek doğru çevirir', () {
      final expected = DateTime(2026, 10, 27, 14, 30, 0);
      final sec = expected.millisecondsSinceEpoch ~/ 1000; // 10 haneli

      final result = parseZdToDateTime(sec);
      expect(result, equals(expected));
    });

    test('ISO formatlı String değerini doğru çevirir', () {
      final expected = DateTime(2026, 10, 27, 14, 30, 0);
      final str = '2026-10-27 14:30:00';

      final result = parseZdToDateTime(str);
      expect(result, equals(expected));
    });

    test('Bilinmeyen veya null değerlerde DateTime.now() döner', () {
      final before = DateTime.now();
      final resultNull = parseZdToDateTime(null);
      final after = DateTime.now();

      expect(resultNull.isAfter(before.subtract(const Duration(seconds: 1))), isTrue);
      expect(resultNull.isBefore(after.add(const Duration(seconds: 1))), isTrue);
    });
  });

  group('SolarRepository.calculateSummaryEnergy Tests', () {
    test('Boş girdi durumunda sıfır değerler döndürür', () {
      final result = SolarRepository.calculateSummaryEnergy([]);
      expect(result['totalEnergy'], 0.0);
      expect(result['avgPower'], 0.0);
      expect(result['totalIncome'], 0.0);
    });

    test('Tek bir kayıt için 10 dakikalık enerji ve ortalama güç hesaplar', () {
      final base = DateTime(2026, 10, 27, 12, 5, 0);
      final singleDoc = [
        {
          'zaman_damgasi': base.millisecondsSinceEpoch,
          'guc': 600.0,
        }
      ];

      final result = SolarRepository.calculateSummaryEnergy(singleDoc, birimFiyat: 3.0);

      // 600 W * (10 / 60 saat) / 1000 = 0.1 kWh
      expect(result['totalEnergy'], closeTo(0.1, 0.0001));
      expect(result['avgPower'], closeTo(600.0, 0.0001));
      expect(result['totalIncome'], closeTo(0.3, 0.0001));
    });

    test('Aynı 10 dakikalık blokta çoklu kayıt olduğunda ortalama gücü alır', () {
      final base = DateTime(2026, 10, 27, 12, 0, 0);
      final multipleInSameBlock = [
        {
          'zaman_damgasi': base.add(const Duration(minutes: 2)).millisecondsSinceEpoch,
          'guc': 400.0,
        },
        {
          'zaman_damgasi': base.add(const Duration(minutes: 5)).millisecondsSinceEpoch,
          'guc': 800.0,
        },
        {
          'zaman_damgasi': base.add(const Duration(minutes: 8)).millisecondsSinceEpoch,
          'guc': 600.0,
        },
      ];

      final result = SolarRepository.calculateSummaryEnergy(multipleInSameBlock);

      // Blok ortalama gücü: (400 + 800 + 600) / 3 = 600 W
      // Tek bir 10 dakikalık blok enerjisi: 600 * (10 / 60) / 1000 = 0.1 kWh
      expect(result['avgPower'], closeTo(600.0, 0.0001));
      expect(result['totalEnergy'], closeTo(0.1, 0.0001));
    });

    test('10 dk ve 1 dk sıklıkta aynı güç profilinin aynı kWh değerini verdiğini doğrular', () {
      final base = DateTime(2026, 10, 27, 12, 0, 0);
      const double constantPower = 1200.0;

      // 1. 10 dakikalık sıklık (1 saatte 6 kayıt: 12:00, 12:10, 12:20, 12:30, 12:40, 12:50)
      final List<Map<String, dynamic>> records10m = [];
      for (int i = 0; i < 6; i++) {
        records10m.add({
          'zaman_damgasi': base.add(Duration(minutes: i * 10)).millisecondsSinceEpoch,
          'guc': constantPower,
        });
      }

      // 2. 1 dakikalık sıklık (1 saatte 60 kayıt: 12:00 - 12:59)
      final List<Map<String, dynamic>> records1m = [];
      for (int i = 0; i < 60; i++) {
        records1m.add({
          'zaman_damgasi': base.add(Duration(minutes: i)).millisecondsSinceEpoch,
          'guc': constantPower,
        });
      }

      final result10m = SolarRepository.calculateSummaryEnergy(records10m);
      final result1m = SolarRepository.calculateSummaryEnergy(records1m);

      // 1200 W * 1 saat = 1.2 kWh
      expect(result10m['totalEnergy'], closeTo(1.2, 0.0001));
      expect(result1m['totalEnergy'], closeTo(1.2, 0.0001));
      expect(result10m['totalEnergy'], equals(result1m['totalEnergy']));
      expect(result10m['avgPower'], closeTo(1200.0, 0.0001));
      expect(result1m['avgPower'], closeTo(1200.0, 0.0001));
    });

    test('Değişken güç profilinde 1 dk ve 10 dk blok ortalamalarının denkliği', () {
      final base = DateTime(2026, 10, 27, 12, 0, 0);

      // Her 10 dakikalık blokta simetrik değişen güçler
      // Örneğin Blok 0 (12:00 - 12:09): ortalama 500 W
      // 10 dk verisi: Blok 0 için 500 W
      final List<Map<String, dynamic>> records10m = [
        {'zaman_damgasi': base.millisecondsSinceEpoch, 'guc': 500.0},
        {'zaman_damgasi': base.add(const Duration(minutes: 10)).millisecondsSinceEpoch, 'guc': 1000.0},
      ];

      // 1 dk verisi:
      // Blok 0 (10 kayıt): 5 kayıt 400 W, 5 kayıt 600 W -> ortalama 500 W
      // Blok 1 (10 kayıt): 10 kayıt 1000 W -> ortalama 1000 W
      final List<Map<String, dynamic>> records1m = [];
      for (int i = 0; i < 5; i++) {
        records1m.add({'zaman_damgasi': base.add(Duration(minutes: i)).millisecondsSinceEpoch, 'guc': 400.0});
      }
      for (int i = 5; i < 10; i++) {
        records1m.add({'zaman_damgasi': base.add(Duration(minutes: i)).millisecondsSinceEpoch, 'guc': 600.0});
      }
      for (int i = 10; i < 20; i++) {
        records1m.add({'zaman_damgasi': base.add(Duration(minutes: i)).millisecondsSinceEpoch, 'guc': 1000.0});
      }

      final result10m = SolarRepository.calculateSummaryEnergy(records10m);
      final result1m = SolarRepository.calculateSummaryEnergy(records1m);

      expect(result1m['totalEnergy'], closeTo(result10m['totalEnergy']!, 0.0001));
      expect(result1m['avgPower'], closeTo(result10m['avgPower']!, 0.0001));
    });
  });
}
