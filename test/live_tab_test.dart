import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:solar_app/models/solar_data.dart';
import 'package:solar_app/screens/dashboard/live_tab.dart';
import 'package:solar_app/widgets/big_stat_card.dart';
import 'package:solar_app/widgets/metric_card.dart';
import 'package:solar_app/widgets/system_status_card.dart';

void main() {
  SolarData sampleData({
    double ortamSicaklik = 25.5,
    double ortamNem = 45.0,
    double panelSicaklik = 42.0,
    double akim = 8.50,
    double gerilim = 310.20,
    double guc = 2636.7,
    double isinim = 850.0,
    DateTime? time,
  }) {
    return SolarData(
      ortamSicaklik: ortamSicaklik,
      ortamNem: ortamNem,
      panelSicaklik: panelSicaklik,
      akim: akim,
      gerilim: gerilim,
      rawGuc: guc,
      isinim: isinim,
      time: time ?? DateTime.now(),
    );
  }

  Widget createWidgetUnderTest({
    required SolarData data,
    bool isOffline = false,
    String? errorMessage,
    double? latestEnerjiKwh,
    DateTime? latestEnerjiBucket,
    List<SolarData?> history = const [],
    DateTime Function()? clock,
    Size? surfaceSize,
  }) {
    return MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: LiveTab(
            data: data,
            isOffline: isOffline,
            errorMessage: errorMessage,
            latestEnerjiKwh: latestEnerjiKwh,
            latestEnerjiBucket: latestEnerjiBucket,
            history: history,
            clock: clock,
          ),
        ),
      ),
    );
  }

  group('LiveTab 6 Senaryo Widget Tests', () {
    // Senaryo 1: 6 temel metrik kartının doğru başlık ve değerlerle render edilmesi
    testWidgets('Senaryo 1: 6 metrik kartı doğru başlık ve değerlerle render edilir', (tester) async {
      final data = sampleData(
        ortamSicaklik: 24.3,
        ortamNem: 55.0,
        panelSicaklik: 38.7,
        akim: 7.25,
        gerilim: 320.50,
        isinim: 780.0,
      );

      await tester.pumpWidget(createWidgetUnderTest(data: data));
      await tester.pumpAndSettle();

      expect(find.byType(MetricCard), findsNWidgets(6));
      expect(find.text('ORTAM SICAKLIĞI'), findsOneWidget);
      expect(find.text('ORTAM NEMİ'), findsOneWidget);
      expect(find.text('PANEL SICAKLIĞI'), findsOneWidget);
      expect(find.text('PANEL AKIMI'), findsOneWidget);
      expect(find.text('PANEL GERİLİMİ'), findsOneWidget);
      expect(find.text('IŞINIM'), findsOneWidget);

      expect(find.text('24.3 °C'), findsOneWidget); // ortamSicaklik
      expect(find.text('55 %'), findsOneWidget);   // ortamNem (0 ondalık)
      expect(find.text('38.7 °C'), findsOneWidget); // panelSicaklik
      expect(find.text('7.25 A'), findsOneWidget); // akim
      expect(find.text('320.50 V'), findsOneWidget); // gerilim
      expect(find.text('780 W/m²'), findsOneWidget);  // isinim
    });

    // Senaryo 2: Büyük istatistik kartları (Üretilen Güç ve Null Enerjide '-' gösterimi)
    testWidgets('Senaryo 2: Üretilen Güç doğru hesaplanır, latestEnerjiKwh null ise "-" gösterilir', (tester) async {
      final data = sampleData(guc: 3500.0); // 3.5 kW

      await tester.pumpWidget(createWidgetUnderTest(data: data, latestEnerjiKwh: null));
      await tester.pumpAndSettle();

      expect(find.byType(BigStatCard), findsNWidgets(2));
      expect(find.text('ÜRETİLEN GÜÇ'), findsOneWidget);
      expect(find.text('ÜRETİLEN ENERJİ'), findsOneWidget);

      // gucKw = 3500 / 1000 = 3.500 kW
      expect(find.text('3.500'), findsOneWidget); // Sadece güç 3.500
      expect(find.text('-'), findsOneWidget); // Enerji null iken sahte kW yerine '-'
      expect(find.text('kW'), findsOneWidget);
      expect(find.text('kWh'), findsOneWidget);
    });

    // Senaryo 3: latestEnerjiKwh değeri olduğunda ekranda gösterilir
    testWidgets('Senaryo 3: latestEnerjiKwh verildiğinde doğrudan kullanılır', (tester) async {
      final data = sampleData(guc: 2000.0);

      await tester.pumpWidget(createWidgetUnderTest(data: data, latestEnerjiKwh: 18.750));
      await tester.pumpAndSettle();

      expect(find.text('2.000'), findsOneWidget);  // Güç = 2.000 kW
      expect(find.text('18.750'), findsOneWidget); // Enerji = 18.750 kWh
    });

    // Senaryo 4: SystemStatusCard entegrasyonu
    testWidgets('Senaryo 4: SystemStatusCard çevrimdışı ve hata durumlarını alır', (tester) async {
      final data = sampleData();

      await tester.pumpWidget(createWidgetUnderTest(
        data: data,
        isOffline: true,
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 1100));

      expect(find.byType(SystemStatusCard), findsOneWidget);
      expect(find.text('Bağlantı Yok'), findsOneWidget);

      await tester.pumpWidget(createWidgetUnderTest(
        data: data,
        errorMessage: 'Veritabanı hatası',
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 1100));

      expect(find.text('Bağlantı Hatası'), findsOneWidget);
    });

    // Senaryo 5: Duyarlı yerleşim (isWide > 600 vs dar ekran)
    testWidgets('Senaryo 5: Geniş ekranda Row, dar ekranda Column içinde BigStatCard yerleşimi', (tester) async {
      final data = sampleData();

      // 5A. Geniş ekran (800x1000)
      tester.view.physicalSize = const Size(800, 1000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await tester.pumpWidget(createWidgetUnderTest(data: data));
      await tester.pumpAndSettle();

      // Geniş ekranda Row içinde iki Expanded barındırılır
      expect(find.byType(BigStatCard), findsNWidgets(2));

      // 5B. Dar ekran (400x800)
      tester.view.physicalSize = const Size(400, 800);
      await tester.pumpWidget(createWidgetUnderTest(data: data));
      await tester.pumpAndSettle();

      expect(find.byType(BigStatCard), findsNWidgets(2));
    });

    // Senaryo 6: gridCount ve gridAspectRatio hesap yardımcıları
    testWidgets('Senaryo 6: gridCount ve gridAspectRatio farklı ekran boyutlarında doğru sonuç verir', (tester) async {
      // 950 px genişlik -> 3 kolon, 2.4 aspect ratio
      tester.view.physicalSize = const Size(950, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      late BuildContext capturedCtx;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (ctx) {
              capturedCtx = ctx;
              return const SizedBox();
            },
          ),
        ),
      );

      expect(LiveTab.gridCount(capturedCtx), 3);
      expect(LiveTab.gridAspectRatio(capturedCtx), 2.4);

      // 700 px genişlik -> 2 kolon, 2.2 aspect ratio
      tester.view.physicalSize = const Size(700, 800);
      await tester.pump();
      expect(LiveTab.gridCount(capturedCtx), 2);
      expect(LiveTab.gridAspectRatio(capturedCtx), 2.2);

      // 400 px genişlik -> 1 kolon, 2.5 aspect ratio
      tester.view.physicalSize = const Size(400, 800);
      await tester.pump();
      expect(LiveTab.gridCount(capturedCtx), 1);
      expect(LiveTab.gridAspectRatio(capturedCtx), 2.5);

      // 320 px genişlik (<360) -> 1 kolon, 3.0 aspect ratio
      tester.view.physicalSize = const Size(320, 800);
      await tester.pump();
      expect(LiveTab.gridCount(capturedCtx), 1);
      expect(LiveTab.gridAspectRatio(capturedCtx), 3.0);
    });

    testWidgets('Senaryo 7: Yeni saat başında (+1 sn) tek seferlik Timer tetiklenip kartı yeniden hesaplar/çizer', (tester) async {
      DateTime fakeNow = DateTime(2026, 5, 10, 14, 59, 55); // 15:00:00 a 5 sn var
      final bucket = DateTime(2026, 5, 10, 14, 0, 0);
      final data = sampleData(guc: 2000.0);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: LiveTab(
              data: data,
              latestEnerjiKwh: 5.25,
              latestEnerjiBucket: bucket,
              history: const [],
              clock: () => fakeNow,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Saat henüz 14:xx iken 5.250 görünür
      expect(find.text('5.250'), findsOneWidget);

      // Zamanı 15:00:02 ye ilerlet (saat başı + 1 sn geçti)
      fakeNow = DateTime(2026, 5, 10, 15, 0, 2);

      // Timer'ın tetiklenmesi için 7 saniye pump et (5 sn + 1 sn timer + marj)
      await tester.pump(const Duration(seconds: 7));
      await tester.pumpAndSettle();

      // Saat 15:00'a geçtiği ve 15:00 saatinde history olmadığı için kart '-' değerine döner
      expect(find.text('-'), findsOneWidget);
      expect(find.text('5.250'), findsNothing);
    });
  });
}
