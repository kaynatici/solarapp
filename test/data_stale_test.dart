import 'package:flutter_test/flutter_test.dart';
import 'package:solar_app/models/report_constants.dart';
import 'package:solar_app/models/solar_data.dart';

SolarData makeData(
  DateTime time, {
  double isinim = 10.0,
  double akim = 0.5,
  double gerilim = 18.0,
}) {
  return SolarData(
    time: time,
    ortamSicaklik: 20.0,
    ortamNem: 50.0,
    panelSicaklik: 25.0,
    akim: akim,
    gerilim: gerilim,
    isinim: isinim,
  );
}

/// Panel sahası (Türkiye) duvar saatiyle bir an üretir; testler cihazın saat
/// diliminden bağımsız çalışsın diye `DateTime(...)` yerine kullanılır.
DateTime trt(int y, int m, [int d = 1, int h = 0, int min = 0, int s = 0]) =>
    DateTime.utc(y, m, d, h, min, s).subtract(kPanelUtcOffset).toLocal();

void main() {
  group('Astronomik Güneş Takvimi Doğrulaması (Aralık ve Haziran)', () {
    test('Aralık 21 gün doğumu ve gün batımı astronomik takvim aralığındadır (Kahramanmaraş: Sunrise 07:30-08:00, Sunset 17:00-17:30)', () {
      final decDate = trt(2026, 12, 21);
      final decRise = sunrise(decDate);
      final decSet = sunset(decDate);

      expect(panelWallClock(decRise).hour == 7 && panelWallClock(decRise).minute >= 30 && panelWallClock(decRise).minute <= 55, isTrue,
          reason: 'Aralık gün doğumu 07:30-07:55 arasında olmalı, gelen: :');
      expect(panelWallClock(decSet).hour == 17 && panelWallClock(decSet).minute >= 5 && panelWallClock(decSet).minute <= 30, isTrue,
          reason: 'Aralık gün batımı 17:05-17:30 arasında olmalı, gelen: :');

      final expectedRise = trt(2026, 12, 21, 7, 43);
      final expectedSet = trt(2026, 12, 21, 17, 17);
      expect((decRise.difference(expectedRise).inMinutes).abs() <= 3, isTrue);
      expect((decSet.difference(expectedSet).inMinutes).abs() <= 3, isTrue);
    });

    test('Haziran 21 gün doğumu ve gün batımı astronomik takvim aralığındadır (Kahramanmaraş: Sunrise 05:00-05:30, Sunset 19:45-20:15)', () {
      final junDate = trt(2026, 6, 21);
      final junRise = sunrise(junDate);
      final junSet = sunset(junDate);

      expect(panelWallClock(junRise).hour == 5 && panelWallClock(junRise).minute >= 0 && panelWallClock(junRise).minute <= 30, isTrue,
          reason: 'Haziran gün doğumu 05:00-05:30 arasında olmalı, gelen: :');
      expect((panelWallClock(junSet).hour == 19 && panelWallClock(junSet).minute >= 45) || (panelWallClock(junSet).hour == 20 && panelWallClock(junSet).minute <= 15), isTrue,
          reason: 'Haziran gün batımı 19:45-20:15 arasında olmalı, gelen: :');

      final expectedRise = trt(2026, 6, 21, 5, 11);
      final expectedSet = trt(2026, 6, 21, 19, 57);
      expect((junRise.difference(expectedRise).inMinutes).abs() <= 3, isTrue);
      expect((junSet.difference(expectedSet).inMinutes).abs() <= 3, isTrue);
    });
  });

  group('Yaz Mevsiminde Gündüz Gecikmesi ve FIX D / FIX D2 Ayrımı', () {
    test('Yazın 18:30 gündüz vaktidir; 18:00 yüksek ışınımlı kesintisi Gece Modu sayılmaz ve bayat uyarısı verilir (Senaryo a/FIX D)', () {
      final DateTime now = trt(2026, 6, 21, 18, 30);
      final SolarData lastData = makeData(trt(2026, 6, 21, 18, 0), isinim: 250.0);

      expect(isNightMode(lastData, now), isFalse);
      expect(isDataStale(lastData, now), isTrue);
    });

    test('Öğleden sonra 12:30 yüksek ışınımlı kesinti gündüz ve gece her iki durumda da bayattır (Senaryo a)', () {
      final SolarData lastData = makeData(trt(2026, 6, 21, 12, 10), isinim: 450.0);

      // Gündüz vakti 12:30 (20 dk gecikme) -> Bayat
      final DateTime nowDay = trt(2026, 6, 21, 12, 30);
      expect(isNightMode(lastData, nowDay), isFalse);
      expect(isDataStale(lastData, nowDay), isTrue);

      // Gece vakti 22:00 -> Öğle arızası devam ettiği için gece de bayat
      final DateTime nowNight = trt(2026, 6, 21, 22, 0);
      expect(isNightMode(lastData, nowNight), isFalse);
      expect(isDataStale(lastData, nowNight), isTrue);
    });
  });

  group('Normal Gün Sonu Kapanışı (Senaryo b: Sunset - 45 dk, Düşük Işınım)', () {
    test('Sunset - 45 dk düşük ışınımlı kapanış akşam aralığı ve gece boyunca bayat değildir (Senaryo b)', () {
      // 21 Aralık gün batımı 17:17. Sunset - 45 dk = 16:32.
      final SolarData lastData = makeData(trt(2026, 12, 21, 16, 32), isinim: 30.0);

      // 1. Akşam alacakaranlık aralığı (17:35 - gün batımı sonrası, gece başlangıcı 17:47 öncesi)
      // FIX D2: 27 dakikalık sahte akşam gecikme uyarısı kalkmalı
      final DateTime nowEvening = trt(2026, 12, 21, 17, 35);
      expect(isDataStale(lastData, nowEvening), isFalse);

      // 2. Gece vakti (21:00)
      final DateTime nowNight = trt(2026, 12, 21, 21, 0);
      expect(isNightMode(lastData, nowNight), isTrue);
      expect(isDataStale(lastData, nowNight), isFalse);

      // 3. Gece yarısından sonra (03:00)
      final DateTime nowLateNight = trt(2026, 12, 22, 3, 0);
      expect(isNightMode(lastData, nowLateNight), isTrue);
      expect(isDataStale(lastData, nowLateNight), isFalse);
    });
  });

  group('Gün Batımı Öncesi Yüksek Işınımlı Kesinti (Senaryo c: Sunset - 60 dk, Yüksek Işınım)', () {
    test('Sunset - 60 dk yüksek ışınımlı kesinti (arıza) hem akşam hem gece bayat sayılır (Senaryo c)', () {
      // 21 Aralık gün batımı 17:17. Sunset - 60 dk = 16:17. Işınım yüksek (150 W/m² > 50 W/m²).
      final SolarData lastData = makeData(trt(2026, 12, 21, 16, 17), isinim: 150.0);

      // 1. Akşam vakti 17:00 (43 dk gecikme) -> Normal kapanış değil, arıza: Bayat
      final DateTime nowEvening = trt(2026, 12, 21, 17, 0);
      expect(isNightMode(lastData, nowEvening), isFalse);
      expect(isDataStale(lastData, nowEvening), isTrue);

      // 2. Gece vakti 21:00 -> Arıza gece boyunca devam eder: Bayat
      final DateTime nowNight = trt(2026, 12, 21, 21, 0);
      expect(isNightMode(lastData, nowNight), isFalse);
      expect(isDataStale(lastData, nowNight), isTrue);
    });
  });

  group('Marj İçi Kapanış (Senaryo d: Sunset Civarı Düşük Işınım)', () {
    test('Marj içi (sunset - 15 dk) düşük ışınımlı kesinti normal gece modudur, bayat değildir (Senaryo d)', () {
      // 21 Aralık gün batımı 17:17. Sunset - 15 dk = 17:02. Işınım 15 W/m² (normal kapanış).
      final SolarData lastData = makeData(trt(2026, 12, 21, 17, 2), isinim: 15.0);
      final DateTime now = trt(2026, 12, 21, 20, 0);

      expect(isNightMode(lastData, now), isTrue);
      expect(isDataStale(lastData, now), isFalse);
    });
  });

  group('Sabah Tolerans Süresi (Senaryo e: Sunrise + Grace)', () {
    test('Sabah gün doğumu: Dünün normal kapanışı sunrise + grace süresine kadar bayat değildir, sonrasında bayat sayılır (Senaryo e / Güncellenen Test 13)', () {
      // 21 Aralık 17:10'da normal kapanış
      final SolarData lastNightData = makeData(trt(2026, 12, 21, 17, 10), isinim: 10.0);
      final DateTime dec22Sunrise = sunrise(trt(2026, 12, 22)); // ~07:43

      // 1. Gün doğumu gerçekleştiği an (07:43) -> Grace süresi devrede, bayat uyarısı YOK
      expect(isDataStale(lastNightData, dec22Sunrise), isFalse);

      // 2. Gün doğumu + 30 dk (08:13) -> Grace süresi (60 dk) içinde, bayat uyarısı YOK
      final DateTime inGrace = dec22Sunrise.add(const Duration(minutes: 30));
      expect(isDataStale(lastNightData, inGrace), isFalse);

      // 3. Gün doğumu + 65 dk (08:48) -> Grace süresi aşıldı ve hala yeni veri gelmedi: Bayat (inverter açılmadı uyarısı)
      final DateTime afterGrace = dec22Sunrise.add(const Duration(minutes: 65));
      expect(isNightMode(lastNightData, afterGrace), isFalse);
      expect(isDataStale(lastNightData, afterGrace), isTrue);
    });

    test('Dünkü kapanış bugün sunrise + 59 dk bayat değil, sunrise + 61 dk bayat (Senaryo b)', () {
      final SolarData lastNightData = makeData(trt(2026, 12, 21, 17, 10), isinim: 10.0);
      final DateTime dec22Sunrise = sunrise(trt(2026, 12, 22));

      // sunrise + 59 dk: tolerans süresi içinde, bayat değil
      final DateTime at59Min = dec22Sunrise.add(const Duration(minutes: 59));
      expect(isDataStale(lastNightData, at59Min), isFalse);

      // sunrise + 61 dk: tolerans süresi aşıldı, bayat
      final DateTime at61Min = dec22Sunrise.add(const Duration(minutes: 61));
      expect(isNightMode(lastNightData, at61Min), isFalse);
      expect(isDataStale(lastNightData, at61Min), isTrue);
    });

    test('Bugünün kapanışı yarın sunrise + 61 dk\'de bayat (Senaryo c)', () {
      // 21 Haziran gün batımı kapanışı (19:45)
      final SolarData todayData = makeData(trt(2026, 6, 21, 19, 45), isinim: 15.0);
      final DateTime jun22Sunrise = sunrise(trt(2026, 6, 22));

      // Yarın sabah sunrise + 61 dk\'de tolerans bittiği için bayat sayılır
      final DateTime jun22At61Min = jun22Sunrise.add(const Duration(minutes: 61));
      expect(isNightMode(todayData, jun22At61Min), isFalse);
      expect(isDataStale(todayData, jun22At61Min), isTrue);
    });
  });

  group('Geçiş Anları ve Akşam Sınırı (Güncellenen Test 11)', () {
    test('Yaz akşamı geçişi: Düşük ışınımlı gün sonu kapanışı akşam aralığında bayat uyarısı vermez, yüksek ışınımlı kesinti verir (Güncellenen Test 11)', () {
      final junSet = sunset(trt(2026, 6, 21)); // 19:57
      final dayEnd = junSet.add(const Duration(minutes: 30)); // 20:27
      final beforeNight = dayEnd.subtract(const Duration(minutes: 1)); // 20:26

      expect(isNightTime(beforeNight), isFalse);

      // 1. Düşük ışınımlı normal kapanış (19:45, isinim: 20 W/m²) -> 20:26'da sahte bayat uyarısı VERİLMEZ
      final normalShutdown = makeData(trt(2026, 6, 21, 19, 45), isinim: 20.0);
      expect(isDataStale(normalShutdown, beforeNight), isFalse);

      // 2. Yüksek ışınımlı erken kesinti (19:45, isinim: 180 W/m²) -> 20:26'da arıza bayat sayılır
      final daytimeFault = makeData(trt(2026, 6, 21, 19, 45), isinim: 180.0);
      expect(isNightMode(daytimeFault, beforeNight), isFalse);
      expect(isDataStale(daytimeFault, beforeNight), isTrue);
    });

    test('Yaz sabahı geçişi: Gün doğumu - 30 dk öncesi gece, sonrası gündüzdür (Test 12)', () {
      final junRise = sunrise(trt(2026, 6, 21));
      final dayStart = junRise.subtract(const Duration(minutes: 30));

      final beforeDawn = dayStart.subtract(const Duration(minutes: 1));
      final afterDawn = dayStart.add(const Duration(minutes: 1));

      expect(isNightTime(beforeDawn), isTrue);
      expect(isNightTime(afterDawn), isFalse);
    });
  });

  group('Taze Veri Her Durumda Bayat Değildir (Senaryo f)', () {
    test('Taze veri (< 15 dk) hem gündüz hem gece her koşulda tazedir (Senaryo f)', () {
      // Gündüz 8 dk gecikme
      final DateTime nowDay = trt(2026, 6, 21, 14, 0);
      final SolarData freshDay = makeData(trt(2026, 6, 21, 13, 52), isinim: 350.0);
      expect(isNightMode(freshDay, nowDay), isFalse);
      expect(isDataStale(freshDay, nowDay), isFalse);

      // Gece 5 dk gecikme (ör. gece test verisi)
      final DateTime nowNight = trt(2026, 6, 21, 23, 0);
      final SolarData freshNight = makeData(trt(2026, 6, 21, 22, 55), isinim: 0.0);
      expect(isDataStale(freshNight, nowNight), isFalse);
    });
  });

  group('Kenar Durumlar (Null ve Eski Veri - Senaryo g)', () {
    test('Null son veri hem gündüz hem gece bayattır ve gece modunda değildir (Senaryo g)', () {
      final DateTime nowDay = trt(2026, 6, 21, 12, 0);
      final DateTime nowNight = trt(2026, 6, 21, 23, 0);

      expect(isNightMode(null, nowDay), isFalse);
      expect(isDataStale(null, nowDay), isTrue);

      expect(isNightMode(null, nowNight), isFalse);
      expect(isDataStale(null, nowNight), isTrue);
    });

    test('İki gün önceki düşük ışınımlı kapanış bugün öğlen bayattır (Senaryo a)', () {
      // 21 Aralık 17:10\'daki kapanış verisi, 23 Aralık 12:00\'de (aradan 2 gece ve 2 sabah geçmiş) bayattır
      final SolarData twoDaysOldData = makeData(trt(2026, 12, 21, 17, 10), isinim: 10.0);
      final DateTime nowNoon = trt(2026, 12, 23, 12, 0);

      expect(isNightMode(twoDaysOldData, nowNoon), isFalse);
      expect(isDataStale(twoDaysOldData, nowNoon), isTrue);
    });

    test('3 gün öncesinden kalan veri gece saatinde olsa bile bayat sayılır', () {
      final DateTime now = trt(2026, 6, 24, 22, 0);
      final SolarData oldData = makeData(trt(2026, 6, 21, 19, 50), isinim: 10.0);

      expect(isNightMode(oldData, now), isFalse);
      expect(isDataStale(oldData, now), isTrue);
    });
  });

  group('FIX A.2: Bozuk son kayıt atlanması ve isDataStale doğrulaması', () {
    test('Canlı tampona bozuk/eksik zaman damgalı son kayıt geldiğinde atlanır; bir önceki geçerli kayıt esas alınarak isDataStale doğru hesaplanır', () {
      final buffer = <SolarData>[];
      final DateTime now = trt(2026, 6, 21, 14, 0);

      // 1. Geçerli kayıt: 30 dakika önce (13:30) gelmiş
      final validPrevious = makeData(trt(2026, 6, 21, 13, 30), isinim: 400.0);
      buffer.add(validPrevious);

      // 2. Canlı akış simülasyonu: Bozuk zaman damgalı bir veri geliyor
      final corruptRaw = {'zaman_damgasi': null, 'ortam_sicaklik': 28.0};
      final corruptParsed = SolarData.fromJsonOrNull(corruptRaw);

      // Bozuk kayıt null döndüğü için tampona eklenmez (atlanır)
      if (corruptParsed != null) {
        buffer.add(corruptParsed);
      }

      // Tampondaki en son kayıt bir önceki geçerli kayıt olarak kalır
      final SolarData? latestInSystem = buffer.isNotEmpty ? buffer.last : null;
      expect(latestInSystem, equals(validPrevious));

      // 30 dk fark > 15 dk eşiği -> isDataStale TRUE döner (bozuk veri taze gibi yanıltamaz!)
      expect(isDataStale(latestInSystem, now), isTrue);
    });
  });
}
