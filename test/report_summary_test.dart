import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:solar_app/models/report_constants.dart';
import 'package:solar_app/services/report_service.dart';
import 'package:solar_app/services/solar_repository.dart';

/// Türkiye saatiyle bir an (testler cihaz saat diliminden bağımsız).
DateTime trt(int y, int m, int d, [int h = 0, int min = 0]) =>
    DateTime.utc(y, m, d, h, min).subtract(kPanelUtcOffset).toLocal();

Map<String, dynamic> olcum(DateTime t, double guc) =>
    {'zaman_damgasi': t.millisecondsSinceEpoch, 'guc': guc};

void main() {
  final List<Map<String, dynamic>> fixture =
      (jsonDecode(File('test/fixtures/olcumler_ornek.json').readAsStringSync()) as List)
          .cast<Map<String, dynamic>>();

  group('EnergyTotals', () {
    test('Örnek veride bilinen toplamı verir', () {
      final t = SolarRepository.summarizeBlocks(fixture);
      expect(t.totalEnergyKwh, closeTo(0.99936833, 1e-6));
      expect(t.avgPower, closeTo(29.98105, 1e-6));
      expect(t.recordCount, 200);
    });

    test('Parçalara bölünüp toplanan sonuç, tek seferde hesaplananla aynıdır', () {
      final whole = SolarRepository.summarizeBlocks(fixture);
      final parts = [
        fixture.sublist(0, 37),
        fixture.sublist(37, 120),
        fixture.sublist(120),
      ].map(SolarRepository.summarizeBlocks).reduce((a, b) => a + b);
      expect(parts.totalEnergyKwh, closeTo(whole.totalEnergyKwh, 1e-12));
      expect(parts.avgPower, closeTo(whole.avgPower, 1e-12));
    });

    test('calculateSummaryEnergy metin olarak saklanan güç değerlerinde çökmez', () {
      final r = SolarRepository.calculateSummaryEnergy([
        {'zaman_damgasi': trt(2025, 6, 1, 12).millisecondsSinceEpoch, 'guc': '120,5'},
      ]);
      expect(r['avgPower'], closeTo(120.5, 1e-9));
    });

    test('Özet belgesinden okunur', () {
      final t = EnergyTotals.fromSummaryDoc({'blokGucToplami': 600, 'blokSayisi': 4, 'kayitSayisi': 5});
      expect(t.avgPower, 150);
      expect(t.totalEnergyKwh, closeTo(0.1, 1e-12));
      expect(t.hasData, isTrue);
      expect(EnergyTotals.fromSummaryDoc({}).hasData, isFalse);
    });
  });

  group('ReportService.daysInRange', () {
    test('Ay içindeki günleri döner, bugünden sonrasını keser', () {
      final range = ReportService.calculateDateRange(reportType: ReportType.aylik, year: 2025, month: 2);
      expect(ReportService.daysInRange(range, trt(2025, 6, 1)).length, 28);
      final partial = ReportService.daysInRange(range, trt(2025, 2, 10, 15));
      expect(partial.length, 10);
      expect(ReportService.dayKeyOf(partial.last), '2025-02-10');
    });

    test('Gün sınırı saha saatine göredir (UTC 21:30 = ertesi gün 00:30 Türkiye)', () {
      final range = ReportService.calculateDateRange(reportType: ReportType.aylik, year: 2025, month: 3);
      final now = DateTime.utc(2025, 3, 4, 21, 30);
      expect(ReportService.dayKeyOf(ReportService.daysInRange(range, now).last), '2025-03-05');
    });
  });

  group('ReportService.fetchReportSummary', () {
    final range = ReportService.calculateDateRange(reportType: ReportType.aylik, year: 2025, month: 1);
    final now = trt(2025, 1, 6, 14);

    test('Özeti olan günleri belgeden, olmayanları ardışık gruplar halinde ham veriden hesaplar', () async {
      final rawCalls = <List<DateTime>>[];
      final result = await ReportService.fetchReportSummary(
        range: range,
        now: now,
        loadSummaries: (startKey, endKey) async {
          expect(startKey, '2025-01-01');
          expect(endKey, '2025-01-06');
          return {
            '2025-01-01': {'blokGucToplami': 600.0, 'blokSayisi': 2, 'kayitSayisi': 2},
            '2025-01-04': {'blokGucToplami': 0.0, 'blokSayisi': 0, 'kayitSayisi': 0},
          };
        },
        loadRaw: (start, end) async {
          rawCalls.add([start, end]);
          // 02-03 Ocak için bir ölçüm, 05-06 Ocak için bir ölçüm döner
          final t = start.add(const Duration(hours: 12));
          return ReportFetchResult(docs: [olcum(t, 300)], limitReached: false);
        },
      );

      expect(result.summaryDays, 2);
      expect(result.rawDays, 4);
      expect(rawCalls.length, 2, reason: '02-03 ve 05-06 Ocak ayrı ardışık gruplardır');
      expect(rawCalls[0][0], trt(2025, 1, 2));
      expect(rawCalls[0][1], trt(2025, 1, 4).subtract(const Duration(milliseconds: 1)));
      expect(rawCalls[1][0], trt(2025, 1, 5));
      expect(rawCalls[1][1], trt(2025, 1, 7).subtract(const Duration(milliseconds: 1)));

      // 600 + 300 + 300 W blok toplamı, 4 blok
      expect(result.totals.avgPower, 300);
      expect(result.totals.totalEnergyKwh, closeTo(1200 / 6 / 1000, 1e-12));
      expect(result.limitReached, isFalse);
    });

    test('Tüm günlerin özeti varsa ham veri hiç okunmaz', () async {
      final result = await ReportService.fetchReportSummary(
        range: range,
        now: now,
        loadSummaries: (_, _) async => {
          for (var d = 1; d <= 6; d++)
            '2025-01-0$d': {'blokGucToplami': 60.0, 'blokSayisi': 1, 'kayitSayisi': 1},
        },
        loadRaw: (_, _) async => fail('Ham veri okunmamalı'),
      );
      expect(result.rawDays, 0);
      expect(result.totals.blockCount, 6);
    });

    test('Özetler okunamazsa tüm dönem ham veriden hesaplanır', () async {
      int rawCallCount = 0;
      final result = await ReportService.fetchReportSummary(
        range: range,
        now: now,
        loadSummaries: (_, _) async => throw Exception('permission-denied'),
        loadRaw: (start, end) async {
          rawCallCount++;
          if (rawCallCount == 1) expect(start, trt(2025, 1, 1));
          return const ReportFetchResult(docs: [], limitReached: true);
        },
      );
      expect(rawCallCount, 1 + 6, reason: 'sınıra takılan 6 günlük parça gün gün yeniden okunur');
      expect(result.rawDays, 6);
      expect(result.totals.hasData, isFalse);
      expect(result.limitReached, isTrue);
    });

    test('Gelecekteki dönem için hiçbir şey okunmaz', () async {
      final future = ReportService.calculateDateRange(reportType: ReportType.aylik, year: 2030, month: 1);
      final result = await ReportService.fetchReportSummary(
        range: future,
        now: now,
        loadSummaries: (_, _) async => fail('okunmamalı'),
        loadRaw: (_, _) async => fail('okunmamalı'),
      );
      expect(result.totals.hasData, isFalse);
    });

    test('Ham veriden hesaplanan kesinleşen günler önbelleğe yazılır; son 48 saatte bitenler yazılmaz', () async {
      final saved = <String, EnergyTotals>{};
      await ReportService.fetchReportSummary(
        range: range,
        now: trt(2025, 1, 7, 3), // 05 Ocak biteli 27 saat, 04 Ocak biteli 51 saat oldu
        loadSummaries: (_, _) async => {
          '2025-01-01': {'blokGucToplami': 600.0, 'blokSayisi': 2, 'kayitSayisi': 2},
        },
        loadRaw: (start, end) async => ReportFetchResult(docs: [
          olcum(trt(2025, 1, 2, 12), 60),
          olcum(trt(2025, 1, 3, 12), 120),
          olcum(trt(2025, 1, 5, 12), 30),
        ], limitReached: false),
        saveSummary: (key, totals) async => saved[key] = totals,
      );
      expect(saved.keys.toList(), ['2025-01-02', '2025-01-03', '2025-01-04']);
      expect(saved['2025-01-02']!.blockPowerSum, 60);
      expect(saved['2025-01-03']!.blockPowerSum, 120);
      expect(saved['2025-01-04']!.hasData, isFalse);
    });

    test('Kayıt sınırına takılan sorgunun günleri önbelleğe yazılmaz', () async {
      final saved = <String>[];
      await ReportService.fetchReportSummary(
        range: range,
        now: now,
        loadSummaries: (_, _) async => {},
        loadRaw: (_, _) async => ReportFetchResult(docs: [olcum(trt(2025, 1, 2, 12), 60)], limitReached: true),
        saveSummary: (key, _) async => saved.add(key),
      );
      expect(saved, isEmpty);
    });

    test('Uzun dönem 7 günlük parçalarla okunur, her parçanın günleri kaydedilir', () async {
      final calls = <List<DateTime>>[];
      final saved = <String>[];
      final result = await ReportService.fetchReportSummary(
        range: range,
        now: trt(2025, 2, 10), // Ocak'ın tamamı geçmişte
        loadSummaries: (_, _) async => {},
        loadRaw: (start, end) async {
          calls.add([start, end]);
          return ReportFetchResult(docs: [olcum(start.add(const Duration(hours: 12)), 60)], limitReached: false);
        },
        saveSummary: (key, _) async => saved.add(key),
      );
      expect(calls.length, 5, reason: '31 gün = 7+7+7+7+3');
      expect(calls[1][0], trt(2025, 1, 8));
      expect(calls.last[1], trt(2025, 2, 1).subtract(const Duration(milliseconds: 1)));
      expect(result.rawDays, 31);
      expect(saved.length, 31);
      expect(result.limitReached, isFalse);
    });

    test('Sınıra takılan parça gün gün okunur; sığan günler kaydedilir, takılan gün kaydedilmez', () async {
      final saved = <String>[];
      final result = await ReportService.fetchReportSummary(
        range: range,
        now: now, // 1-6 Ocak tek parça
        loadSummaries: (_, _) async => {},
        loadRaw: (start, end) async {
          final days = end.difference(start).inHours ~/ 24 + 1;
          // Parçanın tamamı sınırı aşar; tek gün sorguları sığar, 3 Ocak hariç
          final over = days > 1 || start == trt(2025, 1, 3);
          return ReportFetchResult(docs: [olcum(start.add(const Duration(hours: 12)), 60)], limitReached: over);
        },
        saveSummary: (key, _) async => saved.add(key),
      );
      // 4-5 Ocak henüz kesinleşmedi, 6 Ocak bugün, 3 Ocak sınıra takıldı
      expect(saved, ['2025-01-01', '2025-01-02']);
      expect(result.rawDays, 6);
      expect(result.limitReached, isTrue);
      expect(result.totals.blockCount, 6);
    });

    test('Gün kesinleşmeden veya eski sürümle yazılmış özet yeniden hesaplanıp düzeltilir', () async {
      int ms(DateTime t) => t.millisecondsSinceEpoch;
      Map<String, dynamic> ozet(DateTime yazilma) =>
          {'blokGucToplami': 0.0, 'blokSayisi': 0, 'kayitSayisi': 0, 'guncelleme': ms(yazilma)};
      final saved = <String, EnergyTotals>{};
      final result = await ReportService.fetchReportSummary(
        range: ReportDateRange(start: DateTime(2026, 12, 15), end: DateTime(2026, 12, 18, 23, 59, 59)),
        now: trt(2026, 12, 25),
        loadSummaries: (_, _) async => {
          '2026-12-15': ozet(trt(2026, 12, 18, 12)), // kesinleştikten sonra: geçerli
          '2026-12-16': ozet(trt(2026, 12, 17, 8)), // gün bittikten 8 saat sonra: erken
          '2026-12-17': ozet(trt(2026, 12, 20, 1)), // geçerli
          '2026-12-18': ozet(trt(2026, 12, 20, 23)), // 47 saat sonra: erken
        },
        loadRaw: (start, _) async =>
            ReportFetchResult(docs: [olcum(start.add(const Duration(hours: 12)), 60)], limitReached: false),
        saveSummary: (key, totals) async => saved[key] = totals,
      );
      expect(result.summaryDays, 2);
      expect(saved.keys, ['2026-12-16', '2026-12-18']);
      expect(saved['2026-12-16']!.blockPowerSum, 60);
    });

    test('trustedSince öncesinde yazılan özet kullanılmaz', () {
      final day = DateTime.utc(2026, 12, 1);
      expect(
        ReportService.isSummaryTrusted({'guncelleme': DateTime.utc(2026, 12, 10).millisecondsSinceEpoch}, day),
        isFalse,
      );
      expect(
        ReportService.isSummaryTrusted({'guncelleme': DateTime.utc(2026, 12, 20).millisecondsSinceEpoch}, day),
        isTrue,
      );
    });

    test('Ham veri okunamazsa hata iletilir ve hiçbir özet yazılmaz', () async {
      final saved = <String>[];
      await expectLater(
        ReportService.fetchReportSummary(
          range: range,
          now: trt(2025, 2, 10),
          loadSummaries: (_, _) async => throw Exception('unavailable'),
          loadRaw: (_, _) async => throw Exception('unavailable'),
          saveSummary: (key, _) async => saved.add(key),
        ),
        throwsException,
      );
      expect(saved, isEmpty);
    });

    testWidgets('Tamamlanmayan özet yazması raporu bekletmez', (tester) async {
      ReportSummaryResult? result;
      unawaited(ReportService.fetchReportSummary(
        range: range,
        now: now,
        loadSummaries: (_, _) async => {},
        loadRaw: (start, _) async => ReportFetchResult(
          docs: [olcum(start.add(const Duration(hours: 12)), 60)],
          limitReached: false,
        ),
        saveSummary: (_, _) => Completer<void>().future,
      ).then((r) => result = r));
      await tester.pump();
      expect(result, isNull);
      await tester.pump(ReportService.saveTimeout + const Duration(seconds: 1));
      expect(result?.rawDays, 6);
    });
  });

  group('Mevsim ve yıl seçenekleri', () {
    test('Aralıkta yılın tüm mevsimleri ve yeni başlayan kış seçilebilir', () {
      final now = DateTime(2026, 12, 17);
      expect(ReportService.availableSeasons(2026, now), SeasonType.values);
      expect(ReportService.availableSeasons(2027, now), [SeasonType.kis]);
      expect(ReportService.availableYears(ReportType.mevsimlik, now), [2027, 2026, 2025, 2024, 2023, 2022]);
      expect(ReportService.availableYears(ReportType.aylik, now).first, 2026);
    });

    test('Yıl içinde yalnızca başlamış mevsimler seçilebilir', () {
      expect(ReportService.availableSeasons(2026, DateTime(2026, 1, 15)), [SeasonType.kis]);
      expect(ReportService.availableSeasons(2026, DateTime(2026, 7, 1)),
          [SeasonType.kis, SeasonType.ilkbahar, SeasonType.yaz]);
      expect(ReportService.availableSeasons(2025, DateTime(2026, 1, 15)), SeasonType.values);
      expect(ReportService.availableYears(ReportType.mevsimlik, DateTime(2026, 7, 1)).first, 2026);
    });
  });
}
