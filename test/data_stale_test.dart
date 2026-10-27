import 'package:flutter_test/flutter_test.dart';
import 'package:solar_app/models/report_constants.dart';

void main() {
  group('isDataStale ve isNightMode Unit Testleri', () {
    final DateTime baseDate = DateTime(2026, 10, 27);

    test('Gündüz saatlerinde 15 dk veya üzeri gecikme bayat sayılır', () {
      // Saat 12:30, son veri 12:10 (20 dk gecikme)
      final DateTime now = DateTime(baseDate.year, baseDate.month, baseDate.day, 12, 30);
      final DateTime lastData = DateTime(baseDate.year, baseDate.month, baseDate.day, 12, 10);

      expect(isNightMode(lastData, now), isFalse);
      expect(isDataStale(lastData, now), isTrue);
    });

    test('Gündüz saatlerinde 15 dk altındaki gecikmeler taze kabul edilir', () {
      // Saat 14:00, son veri 13:52 (8 dk gecikme)
      final DateTime now = DateTime(baseDate.year, baseDate.month, baseDate.day, 14, 0);
      final DateTime lastData = DateTime(baseDate.year, baseDate.month, baseDate.day, 13, 52);

      expect(isNightMode(lastData, now), isFalse);
      expect(isDataStale(lastData, now), isFalse);
    });

    test('Gece saatlerinde (18:00 - 23:59) 17:00 sonrası kesinti gece modudur, bayat DEĞİLDİR', () {
      // Saat 21:00, son veri 17:35 (205 dk gecikme, gün batımı sonrası normal kapanma)
      final DateTime now = DateTime(baseDate.year, baseDate.month, baseDate.day, 21, 0);
      final DateTime lastData = DateTime(baseDate.year, baseDate.month, baseDate.day, 17, 35);

      expect(isNightMode(lastData, now), isTrue);
      expect(isDataStale(lastData, now), isFalse);
    });

    test('Gece yarısından sonra (00:00 - 06:59) dünün 17:00 sonrası kesintisi gece modudur', () {
      // Saat 28 Ekim 03:30, son veri 27 Ekim 17:40
      final DateTime now = DateTime(baseDate.year, baseDate.month, baseDate.day + 1, 3, 30);
      final DateTime lastData = DateTime(baseDate.year, baseDate.month, baseDate.day, 17, 40);

      expect(isNightMode(lastData, now), isTrue);
      expect(isDataStale(lastData, now), isFalse);
    });

    test('Gece saatinde son veri 17:00 öncesi kesildiyse (gündüz arızası), bayat uyarısı verilir', () {
      // Saat 21:00, son veri 13:00 (inverter öğlen durmuş)
      final DateTime now = DateTime(baseDate.year, baseDate.month, baseDate.day, 21, 0);
      final DateTime lastData = DateTime(baseDate.year, baseDate.month, baseDate.day, 13, 0);

      expect(isNightMode(lastData, now), isFalse);
      expect(isDataStale(lastData, now), isTrue);
    });

    test('Gece yarısından sonra son veri önceki gün 17:00 öncesi kesildiyse bayat sayılır', () {
      // Saat 28 Ekim 02:00, son veri 27 Ekim 11:00
      final DateTime now = DateTime(baseDate.year, baseDate.month, baseDate.day + 1, 2, 0);
      final DateTime lastData = DateTime(baseDate.year, baseDate.month, baseDate.day, 11, 0);

      expect(isNightMode(lastData, now), isFalse);
      expect(isDataStale(lastData, now), isTrue);
    });

    test('Sınır saati: 17:59 gündüz olarak işlenir', () {
      final DateTime now = DateTime(baseDate.year, baseDate.month, baseDate.day, 17, 59);

      // 19 dk gecikme -> Bayat
      final DateTime staleData = DateTime(baseDate.year, baseDate.month, baseDate.day, 17, 40);
      expect(isNightMode(staleData, now), isFalse);
      expect(isDataStale(staleData, now), isTrue);

      // 9 dk gecikme -> Taze
      final DateTime freshData = DateTime(baseDate.year, baseDate.month, baseDate.day, 17, 50);
      expect(isNightMode(freshData, now), isFalse);
      expect(isDataStale(freshData, now), isFalse);
    });

    test('Sınır saati: 18:00 gece başlangıcıdır', () {
      final DateTime now = DateTime(baseDate.year, baseDate.month, baseDate.day, 18, 0);

      // Son veri 17:30 (30 dk gecikme >= 25 dk ve 17:00 sonrası) -> Gece modu, bayat değil
      final DateTime sunsetData = DateTime(baseDate.year, baseDate.month, baseDate.day, 17, 30);
      expect(isNightMode(sunsetData, now), isTrue);
      expect(isDataStale(sunsetData, now), isFalse);

      // Son veri 17:50 (10 dk gecikme < 25 dk) -> Henüz gece modu değil ama taze, bayat değil
      final DateTime recentData = DateTime(baseDate.year, baseDate.month, baseDate.day, 17, 50);
      expect(isNightMode(recentData, now), isFalse);
      expect(isDataStale(recentData, now), isFalse);
    });

    test('Sınır saati: 06:59 gecenin son dakikasıdır', () {
      final DateTime now = DateTime(baseDate.year, baseDate.month, baseDate.day + 1, 6, 59);
      final DateTime lastData = DateTime(baseDate.year, baseDate.month, baseDate.day, 17, 30);

      expect(isNightMode(lastData, now), isTrue);
      expect(isDataStale(lastData, now), isFalse);
    });

    test('Sınır saati: 07:00 gündüz başlangıcıdır ve dünden kalan veri bayat sayılır', () {
      final DateTime now = DateTime(baseDate.year, baseDate.month, baseDate.day + 1, 7, 0);

      // Dün akşamdan kalan veri: sabah 07:00'de artık üretim başlamalı, veri bekleniyor
      final DateTime lastNightData = DateTime(baseDate.year, baseDate.month, baseDate.day, 17, 30);
      expect(isNightMode(lastNightData, now), isFalse);
      expect(isDataStale(lastNightData, now), isTrue);

      // Sabah 06:55'te yeni ölçüm geldiyse (5 dk önce): taze
      final DateTime morningFreshData = DateTime(baseDate.year, baseDate.month, baseDate.day + 1, 6, 55);
      expect(isNightMode(morningFreshData, now), isFalse);
      expect(isDataStale(morningFreshData, now), isFalse);
    });

    test('Null son veri her zaman bayattır ve gece modunda değildir', () {
      final DateTime nowDay = DateTime(baseDate.year, baseDate.month, baseDate.day, 12, 0);
      final DateTime nowNight = DateTime(baseDate.year, baseDate.month, baseDate.day, 22, 0);

      expect(isNightMode(null, nowDay), isFalse);
      expect(isDataStale(null, nowDay), isTrue);

      expect(isNightMode(null, nowNight), isFalse);
      expect(isDataStale(null, nowNight), isTrue);
    });

    test('Birkaç gün öncesinden kalan veri gece saatinde olsa bile bayat sayılır', () {
      // 24 Ekim 17:35'te kalan veri, 27 Ekim 21:00'de normal gece modu sayılamaz
      final DateTime now = DateTime(baseDate.year, baseDate.month, baseDate.day, 21, 0);
      final DateTime oldData = DateTime(baseDate.year, baseDate.month, baseDate.day - 3, 17, 35);

      expect(isNightMode(oldData, now), isFalse);
      expect(isDataStale(oldData, now), isTrue);
    });
  });
}
