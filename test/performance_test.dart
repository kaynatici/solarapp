import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:solar_app/models/performance.dart';
import 'package:solar_app/models/report_constants.dart';
import 'package:solar_app/widgets/performance_card.dart';

/// Türkiye saatiyle bir an.
DateTime trt(int y, int m, int d, [int h = 0]) => DateTime.utc(y, m, d, h).subtract(kPanelUtcOffset);

Map<String, dynamic> saat(DateTime t, {double? gercek, double? beklenen, double isinim = 600}) => {
      'zaman_damgasi': Timestamp.fromDate(t),
      'ortGuc': gercek,
      'beklenenGuc': beklenen,
      'ortIsinim': isinim,
    };

void main() {
  final today = panelWallClock(trt(2026, 6, 1, 15));

  test('Kalibrasyon yoksa ilerleme gösterilir; hiç veri yoksa kart gizlenir', () {
    final s = PerformanceState.from({'kalibrasyonIlerleme': {'uygunSaat': 7, 'gerekli': 20}}, [], today: today);
    expect(s.status, PerformanceStatus.calibrating);
    expect(s.calibrationHours, 7);
    expect(PerformanceState.from({}, [], today: today).status, PerformanceStatus.noData);
  });

  test('Kalibre panelde son saat ve bugünün güneşli saat oranı hesaplanır', () {
    final s = PerformanceState.from(
      {'kalibrasyon': {'a': 1.5, 'b': 1.0}},
      [
        saat(trt(2026, 6, 1, 12), gercek: 0.9, beklenen: 1.0),
        saat(trt(2026, 6, 1, 13), gercek: 0.3, beklenen: 0.6),
        saat(trt(2026, 6, 1, 7), gercek: 0.01, beklenen: 0.1, isinim: 50), // düşük ışınım: bugüne sayılmaz
        saat(trt(2026, 5, 31, 12), gercek: 0.1, beklenen: 1.0), // dün
        saat(trt(2026, 6, 1, 14), gercek: 0.5), // beklenen yok
      ],
      today: today,
    );
    expect(s.status, PerformanceStatus.ready);
    expect(s.lastHour!.ratio, closeTo(0.5, 1e-9));
    expect(s.todayRatio, closeTo(1.2 / 1.6, 1e-9));
  });

  testWidgets('Kart oranı ve kalibrasyon ilerlemesini gösterir', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: PerformanceCard(
          state: PerformanceState.from(
            {'kalibrasyon': {'a': 1.5, 'b': 1.0}},
            [saat(trt(2026, 6, 1, 12), gercek: 0.45, beklenen: 0.9)],
            today: today,
          ),
          onResetCalibration: () async {},
        ),
      ),
    ));
    expect(find.text('%50'), findsOneWidget);
    expect(find.text('0.45 W'), findsOneWidget);
    expect(find.byTooltip('Kalibrasyonu sıfırla'), findsOneWidget);

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: PerformanceCard(
          state: PerformanceState.from({'kalibrasyonIlerleme': {'uygunSaat': 5, 'gerekli': 20}}, [], today: today),
        ),
      ),
    ));
    expect(find.textContaining('5 / 20'), findsOneWidget);
  });
}
