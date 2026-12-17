import 'package:flutter_test/flutter_test.dart';
import 'package:solar_app/models/expected_production.dart';
import 'package:solar_app/services/performance_service.dart';

void main() {
  final now = DateTime.utc(2026, 12, 17, 9);
  DateTime ago(int hours) => now.subtract(Duration(hours: hours));

  List<({DateTime start, DateTime end})> run(Map<int, int> kayitByHoursAgo) => PerformanceService.hoursToSummarize(
        stored: [for (final e in kayitByHoursAgo.entries) HourSummary(start: ago(e.key), kayit: e.value)],
        currentHour: now,
        intervalMinutes: 10,
      );

  test('Hiç özet yoksa son 7 gün tek aralıkta özetlenir', () {
    expect(run({}), [(start: ago(7 * 24), end: now)]);
  });

  test('Tam saatler yeniden okunmaz', () {
    expect(run({for (var h = 1; h <= 60; h++) h: 6}), isEmpty);
  });

  test('Son 48 saatteki eksik ve boş saatler yeniden özetlenir, eskiler olduğu gibi kalır', () {
    final stored = {for (var h = 1; h <= 100; h++) h: 6}
      ..[5] = 2 // yarım
      ..remove(4) // boş
      ..[20] = 5
      ..[70] = 1; // 48 saatten eski
    expect(run(stored), [(start: ago(20), end: ago(19)), (start: ago(5), end: ago(3))]);
  });

  test('Uygulama uzun süre açılmadıysa son özetten sonrası tamamlanır', () {
    expect(run({for (var h = 72; h <= 100; h++) h: 6}), [(start: ago(71), end: now)]);
  });
}
