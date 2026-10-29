import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:solar_app/models/solar_data.dart';
import 'package:solar_app/utils/energy_resolver.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  SolarData createSolarData(DateTime time, double powerWatts) {
    return SolarData(
      time: time,
      ortamSicaklik: 25.0,
      ortamNem: 50.0,
      panelSicaklik: 35.0,
      akim: powerWatts / 220.0,
      gerilim: 220.0,
      isinim: 600.0,
      rawGuc: powerWatts,
    );
  }

  group('hourBucketOf Tests', () {
    test('Varsayılan (saatin başı): zaman damgasının düştüğü saat başını döndürür', () {
      final t1 = DateTime(2026, 5, 10, 14, 25, 30);
      expect(hourBucketOf(t1), equals(DateTime(2026, 5, 10, 14, 0, 0)));

      final t2 = DateTime(2026, 5, 10, 14, 0, 0);
      expect(hourBucketOf(t2), equals(DateTime(2026, 5, 10, 14, 0, 0)));
    });

    test('endOfHour true ise: tam saat başı bir önceki saate yuvarlanır', () {
      final t1 = DateTime(2026, 5, 10, 14, 0, 0);
      expect(hourBucketOf(t1, endOfHour: true), equals(DateTime(2026, 5, 10, 13, 0, 0)));

      final t2 = DateTime(2026, 5, 10, 14, 0, 1);
      expect(hourBucketOf(t2, endOfHour: true), equals(DateTime(2026, 5, 10, 14, 0, 0)));
    });
  });

  group('resolveHourlyEnergy Tests (Zamandan bağımsız, sahte now)', () {
    test('Aynı saat: geçerli saatin Firestore docValue değeri döner', () {
      final now = DateTime(2026, 5, 10, 14, 30, 0);
      final docBucket = DateTime(2026, 5, 10, 14, 0, 0);

      final result = resolveHourlyEnergy(
        docValue: 3.45,
        docBucket: docBucket,
        history: [],
        now: now,
      );

      expect(result, equals(3.45));
    });

    test('Önceki saat: doc değeri önceki saate aitse history kayıtlarından hesap kullanılır', () {
      final now = DateTime(2026, 5, 10, 15, 20, 0);
      final docBucket = DateTime(2026, 5, 10, 14, 0, 0); // 1 saat eski doc

      // 15:xx saatine ait ölçümler
      final history = [
        createSolarData(DateTime(2026, 5, 10, 15, 0, 0), 1000.0),
        createSolarData(DateTime(2026, 5, 10, 15, 10, 0), 1000.0),
      ];

      final result = resolveHourlyEnergy(
        docValue: 5.0, // Eski doc değeri kullanılmamalı
        docBucket: docBucket,
        history: history,
        now: now,
      );

      expect(result, isNotNull);
      expect(result, isNot(equals(5.0)));
      expect(result, greaterThan(0.0));
    });

    test('Hem doc hem history yoksa: null döner (0.0 değil)', () {
      final now = DateTime(2026, 5, 10, 14, 15, 0);

      final result = resolveHourlyEnergy(
        docValue: null,
        docBucket: null,
        history: [],
        now: now,
      );

      expect(result, isNull);
    });

    test('Gece (saat ilerlemiş, veri yok): null döner', () {
      final now = DateTime(2026, 5, 10, 23, 30, 0);
      final docBucket = DateTime(2026, 5, 10, 19, 0, 0); // Gün batımından kalma

      // History'de yalnızca gündüz saatleri var
      final history = [
        createSolarData(DateTime(2026, 5, 10, 18, 50, 0), 50.0),
      ];

      final result = resolveHourlyEnergy(
        docValue: 4.8,
        docBucket: docBucket,
        history: history,
        now: now,
      );

      expect(result, isNull);
    });

    test('Bucket null olduğunda: history hesabı kullanılır', () {
      final now = DateTime(2026, 5, 10, 14, 40, 0);
      final history = [
        createSolarData(DateTime(2026, 5, 10, 14, 10, 0), 1200.0),
      ];

      final result = resolveHourlyEnergy(
        docValue: 9.9,
        docBucket: null, // Zaman damgası çözülememiş/null
        history: history,
        now: now,
      );

      expect(result, isNotNull);
      expect(result, isNot(equals(9.9)));
    });

    test('Saat geçişi sınırı: 14:59:59 da doc geçerli, 15:00:00 da önceki saat sayılır', () {
      final docBucket = DateTime(2026, 5, 10, 14, 0, 0);
      const docVal = 2.75;

      // 14:59:59 anı: 14:00 kovası geçerli
      final tBefore = DateTime(2026, 5, 10, 14, 59, 59);
      final resBefore = resolveHourlyEnergy(
        docValue: docVal,
        docBucket: docBucket,
        history: [],
        now: tBefore,
      );
      expect(resBefore, equals(docVal));

      // 15:00:00 anı: 14:00 kovası bayat sayılır, 15:00 kovasında history yoksa null
      final tAfter = DateTime(2026, 5, 10, 15, 0, 0);
      final resAfter = resolveHourlyEnergy(
        docValue: docVal,
        docBucket: docBucket,
        history: [],
        now: tAfter,
      );
      expect(resAfter, isNull);
    });
  });

  group('Önbellek Saati ve Temizleme Tests', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
    });

    test('Eski önbellek (cached_enerji_saat yok): değer yok sayılır (null)', () async {
      SharedPreferences.setMockInitialValues({
        'cached_enerji': 3.5,
        // 'cached_enerji_saat' anahtarı yok
      });

      final prefs = await SharedPreferences.getInstance();
      final cachedEnerji = prefs.getDouble('cached_enerji');
      final cachedEnerjiSaat = prefs.getInt('cached_enerji_saat');

      double? resolvedEnerji;
      if (cachedEnerji != null && cachedEnerjiSaat != null) {
        resolvedEnerji = cachedEnerji;
      }

      expect(resolvedEnerji, isNull);
    });

    test('Önbellek gidiş-dönüş: cached_enerji ve cached_enerji_saat başarıyla saklanır ve okunur', () async {
      final prefs = await SharedPreferences.getInstance();
      final bucket = DateTime(2026, 5, 10, 14, 0, 0);
      const val = 4.25;

      await prefs.setDouble('cached_enerji', val);
      await prefs.setInt('cached_enerji_saat', bucket.millisecondsSinceEpoch);

      final readVal = prefs.getDouble('cached_enerji');
      final readSaatMs = prefs.getInt('cached_enerji_saat');

      expect(readVal, equals(val));
      expect(readSaatMs, equals(bucket.millisecondsSinceEpoch));

      final restoredBucket = DateTime.fromMillisecondsSinceEpoch(readSaatMs!);
      expect(restoredBucket, equals(bucket));
    });

    test('_clearCache yeni cached_enerji_saat anahtarını da temizler', () async {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setDouble('cached_enerji', 4.25);
      await prefs.setInt('cached_enerji_saat', DateTime(2026, 5, 10, 14, 0, 0).millisecondsSinceEpoch);

      // Simüle edilen _clearCache mantığı
      await prefs.remove('cached_enerji');
      await prefs.remove('cached_enerji_saat');

      expect(prefs.containsKey('cached_enerji'), isFalse);
      expect(prefs.containsKey('cached_enerji_saat'), isFalse);
    });
  });
}
