import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:solar_app/models/chart_config.dart';
import 'package:solar_app/models/solar_data.dart';
import 'package:solar_app/services/live_series_service.dart';
import 'package:solar_app/widgets/live_chart_card.dart';

void main() {
  testWidgets('LiveChartCard başlık, rozet ve pencere butonlarını doğru çizer', (WidgetTester tester) async {
    final buffer = SolarSeriesBuffer();
    final now = DateTime.now();

    // 5 adet örnek veri ekle
    for (int i = 0; i < 5; i++) {
      buffer.add(SolarData(
        time: now.subtract(Duration(minutes: (4 - i) * 2)),
        ortamSicaklik: 22.0,
        ortamNem: 45.0,
        panelSicaklik: 35.0,
        akim: 4.5,
        gerilim: 220.0,
        isinim: 700.0,
        rawGuc: 990.0,
      ));
    }

    final service = LiveSeriesService(buffer: buffer);
    final config = ChartConfig(
      xParameter: 'Zaman',
      y1Parameter: 'Güç',
      y1Color: const Color(0xFF00897B),
      timeWindow: '1sa',
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: LiveChartCard(
              config: config,
              liveService: service,
              canDelete: true,
              onDeleteTap: () {},
              onSettingsTap: () {},
            ),
          ),
        ),
      ),
    );

    // Başlık ve Canlı rozeti bulunmalı
    expect(find.text('Güç / Zaman'), findsOneWidget);
    expect(find.text('Canlı'), findsOneWidget);

    // Pencere seçenekleri (15dk, 1sa, 6sa, 24sa) görünmeli
    expect(find.text('15dk'), findsOneWidget);
    expect(find.text('1sa'), findsOneWidget);
    expect(find.text('6sa'), findsOneWidget);
    expect(find.text('24sa'), findsOneWidget);

    // Metrik değeri gösterilmeli
    expect(find.text('Güç: '), findsOneWidget);
  });

  mainCanli();
}

SolarData _olcum(DateTime t, {double guc = 1.234, double akim = 0.123}) => SolarData(
      time: t,
      ortamSicaklik: 20,
      ortamNem: 50,
      panelSicaklik: 30,
      akim: akim,
      gerilim: 10,
      isinim: 600,
      rawGuc: guc,
    );

Future<void> _pump(WidgetTester tester, LiveSeriesService service, ChartConfig config) =>
    tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(child: LiveChartCard(config: config, liveService: service)),
      ),
    ));

void mainCanli() {
  testWidgets('Küçük değerler okunur ondalıkla ve son veri zamanıyla gösterilir', (tester) async {
    final buffer = SolarSeriesBuffer();
    final now = DateTime.now();
    buffer.add(_olcum(now.subtract(const Duration(seconds: 50)), guc: 1.1));
    buffer.add(_olcum(now.subtract(const Duration(seconds: 20)), guc: 1.234));
    await _pump(tester, LiveSeriesService(buffer: buffer),
        ChartConfig(xParameter: 'Zaman', y1Parameter: 'Güç', timeWindow: '15dk'));
    expect(find.text('1.23 W'), findsOneWidget);
    expect(find.textContaining('son veri 20 sn önce'), findsOneWidget);
    expect(find.text('+0.13'), findsOneWidget);
  });

  testWidgets('Pencerede veri yoksa son ölçüm zamanı ve genişletme düğmesi gösterilir', (tester) async {
    final buffer = SolarSeriesBuffer();
    buffer.add(_olcum(DateTime.now().subtract(const Duration(hours: 3))));
    final config = ChartConfig(xParameter: 'Zaman', y1Parameter: 'Güç', timeWindow: '1sa');
    await _pump(tester, LiveSeriesService(buffer: buffer), config);
    expect(find.text('Son 1sa içinde ölçüm yok'), findsOneWidget);
    expect(find.textContaining('3 sa önce'), findsWidgets);

    await tester.tap(find.text('Son 24 saati göster'));
    await tester.pump();
    expect(config.timeWindow, '24sa');
    expect(find.text('Son 1sa içinde ölçüm yok'), findsNothing);
  });

  testWidgets('Farklı birimli iki seri sağda ayrı eksenle çizilir', (tester) async {
    final buffer = SolarSeriesBuffer();
    final now = DateTime.now();
    for (int i = 0; i < 6; i++) {
      buffer.add(_olcum(now.subtract(Duration(minutes: 5 - i)), guc: 1.0 + i * 0.1));
    }
    await _pump(tester, LiveSeriesService(buffer: buffer),
        ChartConfig(xParameter: 'Zaman', y1Parameter: 'Güç', y2Parameter: 'Işınım', timeWindow: '15dk'));
    final chart = tester.widget<LineChart>(find.byType(LineChart));
    final titles = chart.data.titlesData;
    expect(titles.rightTitles.sideTitles.showTitles, isTrue);
    // Güç ekseni ışınıma göre ezilmemeli: sol eksen 600'e kadar uzamaz
    expect(chart.data.maxY, lessThan(10));
  });

  testWidgets('Aynı birimli iki seri tek eksende kalır', (tester) async {
    final buffer = SolarSeriesBuffer();
    final now = DateTime.now();
    for (int i = 0; i < 6; i++) {
      buffer.add(_olcum(now.subtract(Duration(minutes: 5 - i))));
    }
    await _pump(tester, LiveSeriesService(buffer: buffer),
        ChartConfig(xParameter: 'Zaman', y1Parameter: 'Ortam Sıcaklığı', y2Parameter: 'Panel Sıcaklığı', timeWindow: '15dk'));
    final chart = tester.widget<LineChart>(find.byType(LineChart));
    expect(chart.data.titlesData.rightTitles.sideTitles.showTitles, isFalse);
  });

  test('Parmak kalkınca grafik kaymaya devam eder', () {
    expect(isTouchHolding(FlPanUpdateEvent(DragUpdateDetails(globalPosition: Offset.zero))), isTrue);
    expect(isTouchHolding(FlTapUpEvent(TapUpDetails(kind: PointerDeviceKind.touch))), isFalse);
    expect(isTouchHolding(FlPanEndEvent(DragEndDetails())), isFalse);
    expect(isTouchHolding(FlLongPressEnd(const LongPressEndDetails())), isFalse);
  });

  testWidgets('X zaman değilse noktalar çizgisiz bulut olarak, pencere dışı nokta olmadan çizilir', (tester) async {
    final buffer = SolarSeriesBuffer();
    final now = DateTime.now();
    buffer.add(_olcum(now.subtract(const Duration(hours: 2)), guc: 0)); // pencere dışı
    for (int i = 0; i < 6; i++) {
      buffer.add(_olcum(now.subtract(Duration(minutes: 5 - i)), guc: 1.0 + i * 0.1));
    }
    await _pump(tester, LiveSeriesService(buffer: buffer),
        ChartConfig(xParameter: 'Güç', y1Parameter: 'Işınım', timeWindow: '15dk'));
    final chart = tester.widget<LineChart>(find.byType(LineChart));
    final bar = chart.data.lineBarsData.first;
    expect(bar.color, Colors.transparent);
    expect(bar.belowBarData.show, isFalse);
    expect(bar.spots.length, 6);
    expect(chart.data.minX, greaterThan(0));
  });
}

