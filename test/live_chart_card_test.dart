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
}
