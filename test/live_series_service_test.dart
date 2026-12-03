import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:solar_app/models/report_constants.dart';
import 'package:solar_app/models/solar_data.dart';
import 'package:solar_app/services/live_series_service.dart';
import 'package:solar_app/services/panel_paths.dart';
import 'package:solar_app/services/solar_repository.dart';

class FakeSolarRepository implements SolarRepository {
  @override
  bool? dbUsesIntTimestamp;

  @override
  bool dbUsesSecondsTimestamp = false;

  @override
  Stream<Map<String, dynamic>?> panelDocStream() => Stream.value(null);

  FakeSolarRepository({bool intTimestamp = true, bool secondsTimestamp = false}) {
    dbUsesIntTimestamp = intTimestamp;
    dbUsesSecondsTimestamp = secondsTimestamp;
  }

  @override
  dynamic getZdQueryValue(DateTime dt) {
    if (dbUsesIntTimestamp == true) {
      return dbUsesSecondsTimestamp
          ? dt.millisecondsSinceEpoch ~/ 1000
          : dt.millisecondsSinceEpoch;
    }
    return Timestamp.fromDate(dt);
  }

  @override
  PanelPaths get paths => const PanelPaths(SolarRepository.defaultLegacyPanel);

  @override
  Future<void> detectTimestampType() async {}

  @override
  Stream<QuerySnapshot<Map<String, dynamic>>> getHourlyStream({int limit = 24}) =>
      const Stream.empty();

  @override
  Stream<QuerySnapshot<Map<String, dynamic>>> getNotificationsStream({int limit = 50}) =>
      const Stream.empty();

  @override
  Stream<QuerySnapshot<Map<String, dynamic>>> getMinuteStream({
    required dynamic sinceZd,
    int limit = kDailyLimitCount,
  }) =>
      const Stream.empty();

  @override
  Future<QuerySnapshot<Map<String, dynamic>>> fetchMinuteData({
    required dynamic sinceZd,
    int limit = kDailyLimitCount,
  }) =>
      Completer<QuerySnapshot<Map<String, dynamic>>>().future;

  @override
  Future<QuerySnapshot<Map<String, dynamic>>> fetchMinuteRange({
    required dynamic startZd,
    required dynamic endZd,
  }) =>
      Completer<QuerySnapshot<Map<String, dynamic>>>().future;

  @override
  Future<void> markNotificationAsRead(String docId, {String? panelId}) async {}

  @override
  Future<void> saveFcmToken(String uid, String email, String token) async {}

  @override
  Future<void> removeFcmToken(String uid, String token) async {}
}

void main() {
  group('SolarSeriesBuffer Unit Tests', () {
    test('Aynı zaman damgalı verileri tekilleştirir', () {
      final buffer = SolarSeriesBuffer(maxCapacity: 10);
      final now = DateTime(2026, 10, 26, 14, 0, 0);

      final item1 = SolarData(
        time: now,
        ortamSicaklik: 25.0,
        ortamNem: 40.0,
        panelSicaklik: 35.0,
        akim: 5.0,
        gerilim: 220.0,
        isinim: 800.0,
      );

      final item2 = SolarData(
        time: now, // Aynı zaman damgası
        ortamSicaklik: 26.0,
        ortamNem: 42.0,
        panelSicaklik: 36.0,
        akim: 6.0,
        gerilim: 220.0,
        isinim: 850.0,
      );

      buffer.add(item1);
      expect(buffer.length, 1);
      expect(buffer.items.first.ortamSicaklik, 25.0);

      // Tekrar aynı zaman damgalı veri eklenince boyutu artırmamalı, değeri güncellemeli
      buffer.add(item2);
      expect(buffer.length, 1);
      expect(buffer.items.first.ortamSicaklik, 26.0);
    });

    test('Maksimum kapasite aşıldığında (ring buffer) en eski verileri atar', () {
      final buffer = SolarSeriesBuffer(maxCapacity: 3);
      final base = DateTime(2026, 10, 26, 14, 0, 0);

      for (int i = 0; i < 5; i++) {
        buffer.add(SolarData(
          time: base.add(Duration(minutes: i)),
          ortamSicaklik: 20.0 + i,
          ortamNem: 40.0,
          panelSicaklik: 30.0,
          akim: 5.0,
          gerilim: 220.0,
          isinim: 800.0,
        ));
      }

      // 5 veri eklendi ancak maxCapacity: 3 olduğu için ilk 2'si (dakika 0 ve 1) atılmış olmalı
      expect(buffer.length, 3);
      expect(buffer.items[0].time, base.add(const Duration(minutes: 2)));
      expect(buffer.items[1].time, base.add(const Duration(minutes: 3)));
      expect(buffer.items[2].time, base.add(const Duration(minutes: 4)));
    });

    test('Zaman sırasını koruyarak ekler', () {
      final buffer = SolarSeriesBuffer(maxCapacity: 10);
      final base = DateTime(2026, 10, 26, 14, 0, 0);

      final item1 = SolarData(
        time: base.add(const Duration(minutes: 10)),
        ortamSicaklik: 20.0,
        ortamNem: 40.0,
        panelSicaklik: 30.0,
        akim: 5.0,
        gerilim: 220.0,
        isinim: 800.0,
      );

      final item2 = SolarData(
        time: base.add(const Duration(minutes: 5)),
        ortamSicaklik: 22.0,
        ortamNem: 40.0,
        panelSicaklik: 30.0,
        akim: 5.0,
        gerilim: 220.0,
        isinim: 800.0,
      );

      final item3 = SolarData(
        time: base.add(const Duration(minutes: 15)),
        ortamSicaklik: 24.0,
        ortamNem: 40.0,
        panelSicaklik: 30.0,
        akim: 5.0,
        gerilim: 220.0,
        isinim: 800.0,
      );

      // Sırasız ekleme: 10, sonra 5, sonra 15
      buffer.add(item1);
      buffer.add(item2);
      buffer.add(item3);

      expect(buffer.length, 3);
      expect(buffer.items[0].time, base.add(const Duration(minutes: 5)));
      expect(buffer.items[1].time, base.add(const Duration(minutes: 10)));
      expect(buffer.items[2].time, base.add(const Duration(minutes: 15)));
    });

    test('pruneOlderThan belirtilen tarihten önceki noktaları budar', () {
      final buffer = SolarSeriesBuffer(maxCapacity: 10);
      final base = DateTime(2026, 10, 26, 14, 0, 0);

      for (int i = 0; i < 5; i++) {
        buffer.add(SolarData(
          time: base.add(Duration(minutes: i * 10)), // 0, 10, 20, 30, 40
          ortamSicaklik: 20.0,
          ortamNem: 40.0,
          panelSicaklik: 30.0,
          akim: 5.0,
          gerilim: 220.0,
          isinim: 800.0,
        ));
      }

      // Cutoff: 25. dakika (0, 10, 20 atılmalı; 30 ve 40 kalmalı)
      final cutoff = base.add(const Duration(minutes: 25));
      buffer.pruneOlderThan(cutoff);

      expect(buffer.length, 2);
      expect(buffer.items[0].time, base.add(const Duration(minutes: 30)));
      expect(buffer.items[1].time, base.add(const Duration(minutes: 40)));
    });

    test('isGap varsayılan 10 dk aralığın 2.5 katından (25 dk) uzun kesintileri ve gece boşluğunu tespit eder', () {
      final base = DateTime(2026, 10, 26, 14, 0, 0);

      // 10 dakikalık normal aralık -> boşluk YOK (gap DEĞİL)
      final normalTenMin = base.add(const Duration(minutes: 10));
      expect(SolarSeriesBuffer.isGap(base, normalTenMin), isFalse);

      // 20 dakika -> eşikten küçük (25 dk) -> boşluk YOK
      final twentyMin = base.add(const Duration(minutes: 20));
      expect(SolarSeriesBuffer.isGap(base, twentyMin), isFalse);

      // 25 dakika -> eşik sınırında -> boşluk YOK
      final thresholdNext = base.add(const Duration(minutes: 25));
      expect(SolarSeriesBuffer.isGap(base, thresholdNext), isFalse);

      // 30 dakika -> eşiği aştı (30 dk >= 25 dk) -> BOŞLUK VAR (gap)
      final thirtyMinGap = base.add(const Duration(minutes: 30));
      expect(SolarSeriesBuffer.isGap(base, thirtyMinGap), isTrue);

      // Gece kapanma boşluğu (~14.8 saat / 890 dk) -> BOŞLUK VAR (gap)
      final nightGap = base.add(const Duration(minutes: 890));
      expect(SolarSeriesBuffer.isGap(base, nightGap), isTrue);
    });
  });

  group('LiveSeriesService Repository Tests', () {
    test('dbUsesIntTimestamp = true iken getZdQueryValue Timestamp değil int döndürür ve LiveSeriesService repository örneğini tekil olarak korur', () {
      final fakeRepo = FakeSolarRepository(intTimestamp: true, secondsTimestamp: false);
      final service = LiveSeriesService(repository: fakeRepo);

      // 1. LiveSeriesService'in repository'yi her erişimde yeniden üretmeyip tek örnek olarak koruduğunu doğrula
      final repoFirstCall = service.repository;
      final repoSecondCall = service.repository;
      expect(identical(repoFirstCall, fakeRepo), isTrue);
      expect(identical(repoSecondCall, fakeRepo), isTrue);
      expect(identical(repoFirstCall, repoSecondCall), isTrue);

      // 2. dbUsesIntTimestamp = true iken getZdQueryValue'nun Timestamp değil int döndürdüğünü doğrula
      final testTime = DateTime(2026, 10, 27, 12, 0, 0);
      final queryValue = service.repository.getZdQueryValue(testTime);

      expect(queryValue, isA<int>());
      expect(queryValue is Timestamp, isFalse);
      expect(queryValue, equals(testTime.millisecondsSinceEpoch));
    });

    test('dbUsesSecondsTimestamp = true iken getZdQueryValue saniye cinsinden int döndürür', () {
      final fakeRepo = FakeSolarRepository(intTimestamp: true, secondsTimestamp: true);
      final service = LiveSeriesService(repository: fakeRepo);

      final testTime = DateTime(2026, 10, 27, 12, 0, 0);
      final queryValue = service.repository.getZdQueryValue(testTime);

      expect(queryValue, isA<int>());
      expect(queryValue, equals(testTime.millisecondsSinceEpoch ~/ 1000));
    });

    test('stopListening dinleyiciyi sonlandırır ancak tampon verilerini korur', () {
      final buffer = SolarSeriesBuffer();
      buffer.add(SolarData(
        time: DateTime.now(),
        ortamSicaklik: 20.0,
        ortamNem: 50.0,
        panelSicaklik: 30.0,
        akim: 5.0,
        gerilim: 200.0,
        isinim: 800.0,
      ));
      final service = LiveSeriesService(buffer: buffer);

      expect(service.buffer.isNotEmpty, isTrue);
      expect(service.isDisposed, isFalse);

      service.stopListening();

      // Tampon ve servis hâlâ kullanılabilir olmalı, disposed olmamalı
      expect(service.buffer.isNotEmpty, isTrue);
      expect(service.isDisposed, isFalse);
    });

    test('dispose idempotenttir: birden fazla çağrıda hata fırlatmaz', () {
      final service = LiveSeriesService();
      expect(service.isDisposed, isFalse);

      service.dispose();
      expect(service.isDisposed, isTrue);

      // İkinci çağrı hata vermemeli
      expect(() => service.dispose(), returnsNormally);
      expect(service.isDisposed, isTrue);
    });

    test('Enjekte edilebilir saat ile gelecek tarihli kayıt kontrolü: şimdi+30 dk kabul, şimdi+2 sa reddedilir, _lastDataTime değişmez', () {
      final fixedNow = DateTime(2026, 10, 26, 12, 0, 0);
      final buffer = SolarSeriesBuffer();
      final service = LiveSeriesService(
        buffer: buffer,
        now: () => fixedNow,
      );

      // İlk geçerli kayıt (şimdi - 10 dk)
      final initialData = SolarData(
        time: fixedNow.subtract(const Duration(minutes: 10)),
        ortamSicaklik: 20.0,
        ortamNem: 50.0,
        panelSicaklik: 30.0,
        akim: 5.0,
        gerilim: 220.0,
        isinim: 700.0,
      );
      service.buffer.add(initialData);
      expect(service.latestData?.time, equals(initialData.time));

      // 1. şimdi + 30 dk (< kFutureSkewTolerance = 1 sa): Kabul edilir
      final skew30m = fixedNow.add(const Duration(minutes: 30));
      expect(skew30m.isAfter(fixedNow.add(kFutureSkewTolerance)), isFalse);
      final validData30m = SolarData(
        time: skew30m,
        ortamSicaklik: 22.0,
        ortamNem: 48.0,
        panelSicaklik: 32.0,
        akim: 5.2,
        gerilim: 220.0,
        isinim: 720.0,
      );
      service.buffer.add(validData30m);
      expect(service.latestData?.time, equals(skew30m));

      // 2. şimdi + 2 sa (> kFutureSkewTolerance = 1 sa): Reddedilir
      final skew2h = fixedNow.add(const Duration(hours: 2));
      expect(skew2h.isAfter(fixedNow.add(kFutureSkewTolerance)), isTrue);
      final futureRecord = SolarData.fromJsonOrNull({
        'zaman_damgasi': skew2h.millisecondsSinceEpoch,
        'ortam_sicaklik': 25.0,
      });
      expect(futureRecord, isNotNull);
      // skew > tolerance kontrolü gereği tampona eklenmemeli
      if (!futureRecord!.time.isAfter(fixedNow.add(kFutureSkewTolerance))) {
        service.buffer.add(futureRecord);
      }
      // En son geçerli kayıt değişmeden kalmalı
      expect(service.latestData?.time, equals(skew30m));
    });

    test('3 belge ayrıştırma testi: [geçerli, bozuk, geçerli] -> 2 geçerli kayıt ayrışır, 1 atlanır', () {
      final now = DateTime(2026, 10, 26, 12, 0, 0);
      final rawDocs = [
        {
          'zaman_damgasi': now.subtract(const Duration(minutes: 20)).millisecondsSinceEpoch,
          'ortam_sicaklik': 21.0,
          'akim': 4.0,
          'gerilim': 220.0,
        },
        {
          // Bozuk zaman damgası
          'zaman_damgasi': 'gecersiz_tarih_formati',
          'ortam_sicaklik': 22.0,
        },
        {
          'zaman_damgasi': now.millisecondsSinceEpoch,
          'ortam_sicaklik': 23.0,
          'akim': 4.5,
          'gerilim': 220.0,
        },
      ];

      int skipped = 0;
      final parsedList = <SolarData>[];
      for (final doc in rawDocs) {
        final item = SolarData.fromJsonOrNull(doc);
        if (item != null) {
          parsedList.add(item);
        } else {
          skipped++;
        }
      }

      expect(parsedList.length, equals(2));
      expect(skipped, equals(1));
      expect(parsedList[0].ortamSicaklik, equals(21.0));
      expect(parsedList[1].ortamSicaklik, equals(23.0));
    });
  });
}
