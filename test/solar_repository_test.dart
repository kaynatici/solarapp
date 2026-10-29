import 'dart:convert';
import 'dart:io';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:solar_app/models/panel.dart';
import 'package:solar_app/models/solar_data.dart';
import 'package:solar_app/services/panel_paths.dart';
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

    // FIX A.1: parseZdToDateTime artık saf ve deterministiktir; DateTime.now() döndürmez.
    // Geçersiz, bozuk veya sınır dışı kayıtlarda null döndürür.
    test('Bilinmeyen, null, boş, bozuk veya negatif değerlerde null döner', () {
      expect(parseZdToDateTime(null), isNull);
      expect(parseZdToDateTime(''), isNull);
      expect(parseZdToDateTime('   '), isNull);
      expect(parseZdToDateTime('bozuk_tarih'), isNull);
      expect(parseZdToDateTime(0), isNull);
      expect(parseZdToDateTime(-1000), isNull);
      expect(parseZdToDateTime(-1), isNull);
      expect(parseZdToDateTime(999999999999999999), isNull);
      expect(parseZdToDateTime(true), isNull);
      expect(parseZdToDateTime([1, 2, 3]), isNull);
    });

    test('Mutlak aralık sınırları (2020-01-01 <= t < 2100-01-01 UTC) doğru uygulanır', () {
      // Tam sınır başlangıcı (2020-01-01 00:00:00 UTC) -> GEÇERLİ
      final minValidIso = '2020-01-01T00:00:00.000Z';
      expect(parseZdToDateTime(minValidIso), isNotNull);

      // Başlangıçtan 1 saniye öncesi (2019-12-31 23:59:59 UTC) -> GEÇERSİZ (null)
      final beforeMinIso = '2019-12-31T23:59:59.000Z';
      expect(parseZdToDateTime(beforeMinIso), isNull);

      // Tam sınır bitişi (2100-01-01 00:00:00 UTC) -> GEÇERSİZ (< 2100 kuralı, null)
      final maxValidIso = '2100-01-01T00:00:00.000Z';
      expect(parseZdToDateTime(maxValidIso), isNull);

      // Bitişten 1 saniye öncesi (2099-12-31 23:59:59 UTC) -> GEÇERLİ
      final beforeMaxIso = '2099-12-31T23:59:59.000Z';
      expect(parseZdToDateTime(beforeMaxIso), isNotNull);
    });

    test('10^12 sayısal eşik yöntemi ile 10 haneli sn ve 13 haneli ms ayrımı', () {
      // 2025-01-01 00:00:00 UTC
      const int epochSec = 1735689600; // 10 haneli (< 10^12)
      const int epochMs = 1735689600000; // 13 haneli (> 10^12)

      final dtFromSec = parseZdToDateTime(epochSec);
      final dtFromMs = parseZdToDateTime(epochMs);

      expect(dtFromSec, isNotNull);
      expect(dtFromMs, isNotNull);
      expect(dtFromSec!.millisecondsSinceEpoch, equals(dtFromMs!.millisecondsSinceEpoch));
      expect(dtFromSec.toUtc(), equals(DateTime.utc(2025, 1, 1, 0, 0, 0)));
    });

    test('num (double) desteği: 1.7e12, 1.7e9, NaN, Infinity ve -Infinity kontrolleri', () {
      // 1.7e12 double -> ms epoch (1700000000000 ms, 2023-11-14)
      final dtFromDoubleMs = parseZdToDateTime(1.7e12);
      expect(dtFromDoubleMs, isNotNull);
      expect(dtFromDoubleMs!.millisecondsSinceEpoch, equals(1700000000000));
      expect(dtFromDoubleMs.toUtc().year, equals(2023));

      // 1.7e9 double -> saniye epoch (1700000000 s -> 1700000000000 ms, 2023-11-14)
      final dtFromDoubleSec = parseZdToDateTime(1.7e9);
      expect(dtFromDoubleSec, isNotNull);
      expect(dtFromDoubleSec!.millisecondsSinceEpoch, equals(1700000000000));
      expect(dtFromDoubleSec.toUtc().year, equals(2023));

      // NaN -> null
      expect(parseZdToDateTime(double.nan), isNull);

      // Infinity -> null
      expect(parseZdToDateTime(double.infinity), isNull);

      // -Infinity -> null
      expect(parseZdToDateTime(double.negativeInfinity), isNull);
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

  group('SolarData.fromJsonOrNull Tests', () {
    test('Null veya zaman damgası bozuk kayıtlarda null döner', () {
      expect(SolarData.fromJsonOrNull(null), isNull);
      expect(SolarData.fromJsonOrNull({}), isNull);
      expect(SolarData.fromJsonOrNull({'zaman_damgasi': null, 'ortam_sicaklik': 25.0}), isNull);
      expect(SolarData.fromJsonOrNull({'zaman_damgasi': 'gecersiz', 'ortam_sicaklik': 25.0}), isNull);
      expect(SolarData.fromJsonOrNull({'zaman_damgasi': 0}), isNull);
      expect(SolarData.fromJsonOrNull({'zaman_damgasi': -500}), isNull);
    });

    test('Geçerli kayıtta eksiksiz SolarData nesnesi üretir', () {
      final validMap = {
        'zaman_damgasi': 1735689600000, // 2025-01-01 00:00:00 UTC
        'ortam_sicaklik': 22.5,
        'ortam_nem': 45.0,
        'panel_sicaklik': 35.0,
        'akim': 4.5,
        'gerilim': 220.0,
        'isinim': 750.0,
        'uretim': 990.0,
      };
      final data = SolarData.fromJsonOrNull(validMap);
      expect(data, isNotNull);
      expect(data!.ortamSicaklik, equals(22.5));
      expect(data.rawGuc, equals(990.0));
      expect(data.guc, equals(990.0));
      expect(data.time.toUtc(), equals(DateTime.utc(2025, 1, 1, 0, 0, 0)));
    });

    test('Gerçek veri regresyon testi: solar_veritabani.txt dosyasındaki tüm kayıtlar null olmadan ayrışır', () {
      final file = File('solar_veritabani.txt');
      expect(file.existsSync(), isTrue, reason: 'solar_veritabani.txt dosyası kök dizinde bulunmalıdır.');

      final text = file.readAsStringSync();
      final jsonStart = text.indexOf('[');
      final jsonEnd = text.lastIndexOf(']') + 1;
      expect(jsonStart != -1 && jsonEnd > jsonStart, isTrue, reason: 'Dosyada JSON dizisi bulunmalıdır.');

      final jsonStr = text.substring(jsonStart, jsonEnd);
      final List rawList = jsonDecode(jsonStr);

      // Beklenen sayı koddan elle sabit yazılmayıp doğrudan dosyadan türetilir
      final int expectedCount = rawList.length;
      expect(expectedCount, greaterThan(0));

      int parsedCount = 0;
      int skippedCount = 0;

      for (final item in rawList) {
        final data = SolarData.fromJsonOrNull(Map<String, dynamic>.from(item as Map));
        if (data != null) {
          parsedCount++;
        } else {
          skippedCount++;
        }
      }

      expect(parsedCount, equals(expectedCount));
      expect(skippedCount, equals(0));
    });
  });

  group('SolarRepository PanelPaths Tests', () {
    test('Varsayılan SolarRepository legacy paneli yollarını kullanır', () {
      final repo = SolarRepository();
      expect(repo.paths.dakikalikPath, equals('sensorVerisi/olcumler/dakikalik'));
      expect(repo.paths.saatlikPath, equals('sensorVerisi/olcumler/saatlik'));
      expect(repo.paths.bildirimlerPath, equals('bildirimler'));
    });

    test('Panel parametresi verildiğinde ilgili panel yollarını kullanır', () {
      const customPanel = Panel(
        id: 'panel_custom_99',
        ad: 'Özel Panel',
        enlem: 38.0,
        boylam: 35.0,
        birimFiyat: 3.1,
        olcumAraligiDk: 10,
        uyeUidler: [],
        eskiYol: false,
      );

      final repo = SolarRepository(panel: customPanel);
      expect(repo.paths.dakikalikPath, equals('paneller/panel_custom_99/dakikalik'));
      expect(repo.paths.saatlikPath, equals('paneller/panel_custom_99/saatlik'));
      expect(repo.paths.bildirimlerPath, equals('paneller/panel_custom_99/bildirimler'));
    });

    test('PanelPaths doğrudan enjekte edildiğinde o paths kullanılır', () {
      const p = Panel(
        id: 'p_direct',
        ad: 'Doğrudan',
        enlem: 0,
        boylam: 0,
        birimFiyat: 0,
        olcumAraligiDk: 10,
        uyeUidler: [],
        eskiYol: false,
      );
      final paths = PanelPaths(p);
      final repo = SolarRepository(paths: paths);
      expect(repo.paths, equals(paths));
    });
  });
}
