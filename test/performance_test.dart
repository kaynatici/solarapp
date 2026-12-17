import 'dart:math' as math;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:solar_app/models/expected_production.dart';
import 'package:solar_app/models/performance.dart';
import 'package:solar_app/models/report_constants.dart';
import 'package:solar_app/widgets/performance_card.dart';

/// Türkiye saatiyle bir an.
DateTime trt(int y, int m, int d, [int h = 0]) => DateTime.utc(y, m, d, h).subtract(kPanelUtcOffset);

HourSummary saat(DateTime t, {double? guc, double isinim = 600, double? panelSic = 25, int kayit = 6}) =>
    HourSummary(start: t, kayit: kayit, ortGuc: guc, ortIsinim: isinim, ortPanelSic: panelSic);

void main() {
  group('Saatlik özet', () {
    test('ham ölçümler UTC saatlerine göre ortalanır', () {
      final t0 = DateTime.utc(2026, 6, 1, 9);
      final raw = [
        {'guc': 1.0, 'isinim': 500, 'panel_sicaklik': 30, 'zaman_damgasi': Timestamp.fromDate(t0.add(const Duration(minutes: 1)))},
        {'guc': 2.0, 'isinim': 700, 'zaman_damgasi': Timestamp.fromDate(t0.add(const Duration(minutes: 59)))},
        {'guc': 4.0, 'zaman_damgasi': Timestamp.fromDate(t0.add(const Duration(hours: 1)))},
        {'guc': 9.0}, // zaman yok: atlanır
      ];
      final s = HourSummary.summarize(raw);
      expect(s.length, 2);
      expect(s[0].key, '2026-06-01T09');
      expect(s[0].kayit, 2);
      expect(s[0].ortGuc, 1.5);
      expect(s[0].ortIsinim, 600);
      expect(s[0].ortPanelSic, 30);
      expect(s[0].toMap()['enerji_kwh'], closeTo(0.0015, 1e-12));
      expect(s[1].ortIsinim, isNull);
      expect(s[1].toMap().containsKey('ortIsinim'), isFalse);
    });

    test('Firestore belgesinden geri okunur', () {
      final t = DateTime.utc(2026, 6, 1, 9);
      final s = HourSummary.fromJson({'kayit': 6, 'ortGuc': 1, 'ortIsinim': 800, 'zaman_damgasi': Timestamp.fromDate(t)})!;
      expect(s.start, t);
      expect(s.kayit, 6);
      expect(HourSummary.fromJson({'kayit': 1}), isNull);
    });
  });

  group('Kalibrasyon', () {
    List<HourSummary> dogrusal(double a, {int n = 25, double b = 1}) => [
          for (var i = 0; i < n; i++)
            saat(DateTime.utc(2026, 6, 1).add(Duration(hours: i)),
                isinim: 200.0 + i * 30, guc: a * math.pow((200.0 + i * 30) / 1000, b)),
        ];

    test('güç = a·(G/1000)^b ilişkisini bulur', () {
      final c = fitCalibration(dogrusal(1.5))!;
      expect(c.a, closeTo(1.5, 1e-9));
      expect(c.b, closeTo(1.0, 1e-9));
      expect(c.r2, closeTo(1.0, 1e-9));
      final c2 = fitCalibration(dogrusal(1.8, b: 1.4))!;
      expect(c2.a, closeTo(1.8, 1e-9));
      expect(c2.b, closeTo(1.4, 1e-9));
    });

    test('yetersiz veya uygunsuz saatlerle kalibre olmaz', () {
      expect(fitCalibration(dogrusal(1.5, n: 19)), isNull);
      final karanlik = [for (var i = 0; i < 30; i++) saat(DateTime.utc(2026, 6, 1, i % 24), isinim: 100, guc: 0.1)];
      expect(fitCalibration(karanlik), isNull);
      expect(eligibleHourCount(karanlik), 0);
      final azKayit = [for (final s in dogrusal(1.5)) saat(s.start, isinim: s.ortIsinim!, guc: s.ortGuc, kayit: 2)];
      expect(fitCalibration(azKayit), isNull);
    });

    test('gölgeli saatler ikinci uyumda atılır', () {
      final saatler = dogrusal(1.5, n: 30);
      for (var i = 0; i < 5; i++) {
        final s = saatler[i * 5];
        saatler[i * 5] = saat(s.start, isinim: s.ortIsinim!, guc: s.ortGuc! * 0.3);
      }
      final c = fitCalibration(saatler)!;
      expect(c.n, 25);
      expect(c.a, closeTo(1.5, 1e-6));
    });

    test('sıcak panelde beklenen güç düşer', () {
      const c = Calibration(a: 1.5, b: 1);
      expect(expectedPower(saat(DateTime.utc(2026), isinim: 1000, panelSic: 25), c), closeTo(1.5, 1e-12));
      expect(expectedPower(saat(DateTime.utc(2026), isinim: 1000, panelSic: 50), c), closeTo(1.5 * 0.9, 1e-12));
      expect(expectedPower(saat(DateTime.utc(2026), isinim: 1000), null), isNull);
    });
  });

  group('PerformanceState', () {
    final now = trt(2026, 6, 1, 15);
    final today = panelWallClock(now);
    const kal = {'a': 1.5, 'b': 1.0};

    test('kalibrasyon yoksa uygun saatler sayılır; hiç veri yoksa kart gizlenir', () {
      final s = PerformanceState.from({}, [
        for (var i = 0; i < 7; i++) saat(trt(2026, 6, 1, 8 + i), guc: 0.5),
        saat(trt(2026, 6, 1, 6), guc: 0.01, isinim: 50),
      ], today: today, now: now);
      expect(s.status, PerformanceStatus.calibrating);
      expect(s.calibrationHours, 7);
      expect(PerformanceState.from({}, [], today: today).status, PerformanceStatus.noData);
    });

    test('kalibre panelde son saat ve bugünün güneşli saat oranı hesaplanır', () {
      final s = PerformanceState.from({'kalibrasyon': kal}, [
        saat(trt(2026, 6, 1, 12), guc: 0.81, isinim: 600), // beklenen 0.9
        saat(trt(2026, 6, 1, 13), guc: 0.3, isinim: 400), // beklenen 0.6
        saat(trt(2026, 6, 1, 7), guc: 0.01, isinim: 50), // düşük ışınım: bugüne sayılmaz
        saat(trt(2026, 5, 31, 12), guc: 0.1, isinim: 600), // dün
      ], today: today, now: now);
      expect(s.status, PerformanceStatus.ready);
      expect(s.lastHour!.ratio, closeTo(0.5, 1e-9));
      expect(s.todayRatio, closeTo(1.11 / 1.5, 1e-9));
      expect(s.lowEfficiencyRatio, isNull);
    });

    test('art arda 3 tamamlanmış güneşli saatte verim düşükse uyarı verir', () {
      final dusuk = [for (var h = 11; h <= 13; h++) saat(trt(2026, 6, 1, h), guc: 0.45, isinim: 600)];
      final s = PerformanceState.from({'kalibrasyon': kal}, dusuk, today: today, now: now);
      expect(s.lowEfficiencyRatio, closeTo(0.5, 1e-9));

      // İçinde bulunulan (yarım) saat sayılmaz
      final yarim = [
        ...dusuk.sublist(1),
        saat(trt(2026, 6, 1, 15), guc: 0.45, isinim: 600),
      ];
      expect(PerformanceState.from({'kalibrasyon': kal}, yarim, today: today, now: now).lowEfficiencyRatio, isNull);

      // Bir saat normalse uyarı yok
      final karisik = [...dusuk.sublist(0, 2), saat(trt(2026, 6, 1, 14), guc: 0.9, isinim: 600)];
      expect(PerformanceState.from({'kalibrasyon': kal}, karisik, today: today, now: now).lowEfficiencyRatio, isNull);
    });
  });

  testWidgets('Kart oranı, uyarıyı ve kalibrasyon ilerlemesini gösterir', (tester) async {
    final now = trt(2026, 6, 1, 15);
    final today = panelWallClock(now);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: PerformanceCard(
            state: PerformanceState.from(
              {'kalibrasyon': {'a': 1.5, 'b': 1.0}},
              [for (var h = 12; h <= 14; h++) saat(trt(2026, 6, 1, h), guc: 0.45, isinim: 600)],
              today: today,
              now: now,
            ),
            onResetCalibration: () async {},
          ),
        ),
      ),
    ));
    expect(find.text('%50'), findsOneWidget);
    expect(find.text('0.45 W'), findsOneWidget);
    expect(find.textContaining('beklenenin %50'), findsOneWidget);
    expect(find.byTooltip('Kalibrasyonu sıfırla'), findsOneWidget);

    // "Güç Düşüşü Uyarısı" kapalıyken uyarı gizlenir, oran görünmeye devam eder
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: PerformanceCard(
            showLowWarning: false,
            state: PerformanceState.from(
              {'kalibrasyon': {'a': 1.5, 'b': 1.0}},
              [for (var h = 12; h <= 14; h++) saat(trt(2026, 6, 1, h), guc: 0.45, isinim: 600)],
              today: today,
              now: now,
            ),
          ),
        ),
      ),
    ));
    expect(find.textContaining('beklenenin %50'), findsNothing);
    expect(find.text('%50'), findsOneWidget);

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: PerformanceCard(
          state: PerformanceState.from({}, [for (var h = 8; h < 13; h++) saat(trt(2026, 6, 1, h), guc: 0.5)], today: today),
        ),
      ),
    ));
    expect(find.textContaining('5 / 20'), findsOneWidget);
  });
}
