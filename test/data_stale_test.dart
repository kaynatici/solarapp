import 'package:flutter_test/flutter_test.dart';
import 'package:solar_app/models/report_constants.dart';

void main() {
  group('Astronomik Güneş Takvimi Doğrulaması (Aralık ve Haziran)', () {
    test('Aralık 21 gün doğumu ve gün batımı astronomik takvim aralığındadır (Kahramanmaraş: Sunrise 07:30-08:00, Sunset 17:00-17:30)', () {
      final decDate = DateTime(2026, 12, 21);
      final decRise = sunrise(decDate);
      final decSet = sunset(decDate);

      // Beklenen astronomik almanak / WeatherSpark / NOAA değerleri (UTC+3):
      // Gün Doğumu: ~07:43, Gün Batımı: ~17:17
      expect(decRise.hour == 7 && decRise.minute >= 30 && decRise.minute <= 55, isTrue,
          reason: 'Aralık gün doğumu 07:30-07:55 arasında olmalı, gelen: :');
      expect(decSet.hour == 17 && decSet.minute >= 5 && decSet.minute <= 30, isTrue,
          reason: 'Aralık gün batımı 17:05-17:30 arasında olmalı, gelen: :');

      // NOAA referans zamanına 3 dakika toleransla doğruluk kontrolü
      final expectedRise = DateTime(2026, 12, 21, 7, 43);
      final expectedSet = DateTime(2026, 12, 21, 17, 17);
      expect((decRise.difference(expectedRise).inMinutes).abs() <= 3, isTrue);
      expect((decSet.difference(expectedSet).inMinutes).abs() <= 3, isTrue);
    });

    test('Haziran 21 gün doğumu ve gün batımı astronomik takvim aralığındadır (Kahramanmaraş: Sunrise 05:00-05:30, Sunset 19:45-20:15)', () {
      final junDate = DateTime(2026, 6, 21);
      final junRise = sunrise(junDate);
      final junSet = sunset(junDate);

      // Beklenen astronomik almanak / WeatherSpark / NOAA değerleri (UTC+3):
      // Gün Doğumu: ~05:11, Gün Batımı: ~19:57
      expect(junRise.hour == 5 && junRise.minute >= 0 && junRise.minute <= 30, isTrue,
          reason: 'Haziran gün doğumu 05:00-05:30 arasında olmalı, gelen: :');
      expect((junSet.hour == 19 && junSet.minute >= 45) || (junSet.hour == 20 && junSet.minute <= 15), isTrue,
          reason: 'Haziran gün batımı 19:45-20:15 arasında olmalı, gelen: :');

      // NOAA referans zamanına 3 dakika toleransla doğruluk kontrolü
      final expectedRise = DateTime(2026, 6, 21, 5, 11);
      final expectedSet = DateTime(2026, 6, 21, 19, 57);
      expect((junRise.difference(expectedRise).inMinutes).abs() <= 3, isTrue);
      expect((junSet.difference(expectedSet).inMinutes).abs() <= 3, isTrue);
    });
  });

  group('Yaz Mevsiminde Gündüz Gecikmesi ve Gece Ayrımı (FIX D Ana Senaryosu)', () {
    test('Yazın 18:30 gündüz vaktidir; 18:00 kesintisi Gece Modu sayılmaz ve bayat uyarısı verilir (FIX D)', () {
      // Eski sabit saat mantığında 18:00 sonrası gece sayılıp hata bastırılıyordu.
      // Gün batımı 19:57 olduğundan 18:30 gündüzdür ve 30 dk kesinti bayattır.
      final DateTime now = DateTime(2026, 6, 21, 18, 30);
      final DateTime lastData = DateTime(2026, 6, 21, 18, 0);

      expect(isNightMode(lastData, now), isFalse);
      expect(isDataStale(lastData, now), isTrue);
    });

    test('Yazın 18:30 gündüz vaktinde 15 dk altındaki gecikmeler taze kabul edilir', () {
      final DateTime now = DateTime(2026, 6, 21, 18, 30);
      final DateTime lastData = DateTime(2026, 6, 21, 18, 22); // 8 dk gecikme

      expect(isNightMode(lastData, now), isFalse);
      expect(isDataStale(lastData, now), isFalse);
    });

    test('Öğleden sonra 12:30 gündüz saatinde 15 dk veya üzeri gecikme bayat sayılır', () {
      final DateTime now = DateTime(2026, 6, 21, 12, 30);
      final DateTime lastData = DateTime(2026, 6, 21, 12, 10); // 20 dk gecikme

      expect(isNightMode(lastData, now), isFalse);
      expect(isDataStale(lastData, now), isTrue);
    });
  });

  group('Gece Modu ve Gün Batımı Kesintisi (Gece gecikme = bayat değil)', () {
    test('Yazın gece vaktinde (21:30) gün batımı civarı kesinti normal gece modudur, bayat değildir', () {
      // Gün batımı 19:57, gece başlangıcı 20:27. Saat 21:30'da son veri 19:50 normal gün batımıdır.
      final DateTime now = DateTime(2026, 6, 21, 21, 30);
      final DateTime lastData = DateTime(2026, 6, 21, 19, 50);

      expect(isNightMode(lastData, now), isTrue);
      expect(isDataStale(lastData, now), isFalse);
    });

    test('Kışın gece vaktinde (18:30) gün batımı (17:17) sonrası kesinti normal gece modudur, bayat değildir', () {
      // Kışın gün batımı 17:17, gece başlangıcı 17:47. Saat 18:30'da son veri 17:15 normal gün batımıdır.
      final DateTime now = DateTime(2026, 12, 21, 18, 30);
      final DateTime lastData = DateTime(2026, 12, 21, 17, 15);

      expect(isNightMode(lastData, now), isTrue);
      expect(isDataStale(lastData, now), isFalse);
    });

    test('Gece yarısından sonra sabah gün doğumundan önce dünün gün batımı verisi gece modudur', () {
      // 22 Haziran saat 02:30, son veri 21 Haziran 20:00 (dünün gün batımı)
      final DateTime now = DateTime(2026, 6, 22, 2, 30);
      final DateTime lastData = DateTime(2026, 6, 21, 20, 0);

      expect(isNightMode(lastData, now), isTrue);
      expect(isDataStale(lastData, now), isFalse);
    });
  });

  group('Gündüz Arızası Gece Devam Ediyorsa (Bayat uyarısı devam eder)', () {
    test('Gece saatinde son veri gün batımı öncesi kesildiyse (öğlen inverter arızası), bayat sayılır', () {
      // Saat 21:30 (gece), ancak inverter saat 13:00'te durmuş
      final DateTime now = DateTime(2026, 6, 21, 21, 30);
      final DateTime lastData = DateTime(2026, 6, 21, 13, 0);

      expect(isNightMode(lastData, now), isFalse);
      expect(isDataStale(lastData, now), isTrue);
    });

    test('Gece yarısından sonra dünün öğlen arızası gece moduna geçmez, bayat kalır', () {
      // 22 Haziran 03:00, ancak son veri 21 Haziran 11:00'de kesilmiş
      final DateTime now = DateTime(2026, 6, 22, 3, 0);
      final DateTime lastData = DateTime(2026, 6, 21, 11, 0);

      expect(isNightMode(lastData, now), isFalse);
      expect(isDataStale(lastData, now), isTrue);
    });
  });

  group('Geçiş Anları (Sınır Dakikaları)', () {
    test('Yaz akşamı geçişi: Gün batımı + 30 dk öncesi gündüz, sonrası gecedir', () {
      final junSet = sunset(DateTime(2026, 6, 21));
      final dayEnd = junSet.add(const Duration(minutes: 30));

      final beforeNight = dayEnd.subtract(const Duration(minutes: 1));
      final afterNight = dayEnd.add(const Duration(minutes: 1));

      expect(isNightTime(beforeNight), isFalse);
      expect(isNightTime(afterNight), isTrue);

      // Gündüzün son anında gecikme bayat sayılır
      final staleData = beforeNight.subtract(const Duration(minutes: 20));
      expect(isNightMode(staleData, beforeNight), isFalse);
      expect(isDataStale(staleData, beforeNight), isTrue);
    });

    test('Yaz sabahı geçişi: Gün doğumu - 30 dk öncesi gece, sonrası gündüzdür', () {
      final junRise = sunrise(DateTime(2026, 6, 21));
      final dayStart = junRise.subtract(const Duration(minutes: 30));

      final beforeDawn = dayStart.subtract(const Duration(minutes: 1));
      final afterDawn = dayStart.add(const Duration(minutes: 1));

      expect(isNightTime(beforeDawn), isTrue);
      expect(isNightTime(afterDawn), isFalse);
    });

    test('Sabah gün doğumu geçişinde dünden kalan veri gündüz başlangıcında bayat sayılır', () {
      final junRise = sunrise(DateTime(2026, 6, 22));
      final dayStart = junRise.subtract(const Duration(minutes: 30));
      final morningNow = dayStart.add(const Duration(minutes: 5)); // Gündüz başladı

      final lastNightData = DateTime(2026, 6, 21, 20, 0);
      expect(isNightMode(lastNightData, morningNow), isFalse);
      expect(isDataStale(lastNightData, morningNow), isTrue);
    });
  });

  group('Kenar Durumlar (Null ve Eski Veri)', () {
    test('Null son veri hem gündüz hem gece bayattır ve gece modunda değildir', () {
      final DateTime nowDay = DateTime(2026, 6, 21, 12, 0);
      final DateTime nowNight = DateTime(2026, 6, 21, 23, 0);

      expect(isNightMode(null, nowDay), isFalse);
      expect(isDataStale(null, nowDay), isTrue);

      expect(isNightMode(null, nowNight), isFalse);
      expect(isDataStale(null, nowNight), isTrue);
    });

    test('3 gün öncesinden kalan veri gece saatinde olsa bile bayat sayılır', () {
      final DateTime now = DateTime(2026, 6, 24, 22, 0);
      final DateTime oldData = DateTime(2026, 6, 21, 19, 50);

      expect(isNightMode(oldData, now), isFalse);
      expect(isDataStale(oldData, now), isTrue);
    });
  });
}
