import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:solar_app/models/chart_config.dart';
import 'package:solar_app/models/solar_data.dart';
import 'package:solar_app/screens/dashboard/charts_tab.dart';
import 'package:solar_app/services/live_series_service.dart';
import 'package:solar_app/widgets/live_chart_card.dart';

void main() {
  group('ChartsTab 7 Senaryo Widget Tests', () {
    late LiveSeriesService liveService;

    setUp(() {
      final buffer = SolarSeriesBuffer();
      final now = DateTime.now();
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
      liveService = LiveSeriesService(buffer: buffer);
    });

    Widget createWidgetUnderTest({
      required List<ChartConfig> chartConfigs,
      bool isVisible = true,
      VoidCallback? onAddChart,
      ValueChanged<int>? onRemoveChart,
      void Function(int index, ChartConfig config)? onConfigChanged,
      ValueChanged<String>? onWindowChanged,
    }) {
      return MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: ChartsTab(
              chartConfigs: chartConfigs,
              liveService: liveService,
              isVisible: isVisible,
              onAddChart: onAddChart ?? () {},
              onRemoveChart: onRemoveChart ?? (_) {},
              onConfigChanged: onConfigChanged ?? (idx, cfg) {},
              onWindowChanged: onWindowChanged,
            ),
          ),
        ),
      );
    }

    // Senaryo 1: Boş liste
    testWidgets('Senaryo 1: Boş liste durumunda sadece Yeni Grafik Ekle butonu render edilir', (tester) async {
      await tester.pumpWidget(createWidgetUnderTest(chartConfigs: []));
      await tester.pump();

      expect(find.text('Yeni Grafik Ekle'), findsOneWidget);
      expect(find.byType(LiveChartCard), findsNothing);
    });

    // Senaryo 2: Birden çok kart render
    testWidgets('Senaryo 2: Birden çok kart render edilir', (tester) async {
      final config1 = ChartConfig(xParameter: 'Zaman', y1Parameter: 'Güç');
      final config2 = ChartConfig(xParameter: 'Zaman', y1Parameter: 'Gerilim');

      await tester.pumpWidget(createWidgetUnderTest(chartConfigs: [config1, config2]));
      await tester.pump();

      expect(find.byType(LiveChartCard), findsNWidgets(2));
      expect(find.text('Güç / Zaman'), findsOneWidget);
      expect(find.text('Gerilim / Zaman'), findsOneWidget);
    });

    // Senaryo 3: Yeni Grafik Ekle callback'i
    testWidgets('Senaryo 3: Yeni Grafik Ekle callbacki tetiklenir', (tester) async {
      bool addCalled = false;
      await tester.pumpWidget(createWidgetUnderTest(
        chartConfigs: [],
        onAddChart: () => addCalled = true,
      ));
      await tester.pump();

      await tester.tap(find.text('Yeni Grafik Ekle'));
      await tester.pump();
      expect(addCalled, isTrue);
    });

    // Senaryo 4: Kart silme callback'i ve silinebilirlik kuralı
    testWidgets('Senaryo 4: Kart silme callbacki ve silinebilirlik kuralı', (tester) async {
      int? removedIdx;

      // 4A. Tek kart varken canDelete: false olmalı (silme butonu render edilmez)
      final configSingle = ChartConfig(xParameter: 'Zaman', y1Parameter: 'Güç');
      await tester.pumpWidget(createWidgetUnderTest(
        chartConfigs: [configSingle],
        onRemoveChart: (idx) => removedIdx = idx,
      ));
      await tester.pump();

      // canDelete false olduğunda LiveChartCard silme butonunu göstermez
      expect(find.byTooltip('Grafiği Sil'), findsNothing);
      expect(removedIdx, isNull);

      // 4B. İki kart varken silme butonu aktiftir ve callback tetiklenir
      final config1 = ChartConfig(xParameter: 'Zaman', y1Parameter: 'Güç');
      final config2 = ChartConfig(xParameter: 'Zaman', y1Parameter: 'Akım');
      await tester.pumpWidget(createWidgetUnderTest(
        chartConfigs: [config1, config2],
        onRemoveChart: (idx) => removedIdx = idx,
      ));
      await tester.pump();

      final deleteButtons = find.byTooltip('Grafiği Sil');
      expect(deleteButtons, findsNWidgets(2));
      await tester.tap(deleteButtons.first);
      await tester.pump();
      expect(removedIdx, 0);
    });

    // Senaryo 5: Ayar butonu sheet'i açıyor
    testWidgets('Senaryo 5: Ayar butonu sheetı açar', (tester) async {
      tester.view.physicalSize = const Size(1000, 2000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final config = ChartConfig(xParameter: 'Zaman', y1Parameter: 'Güç');
      await tester.pumpWidget(createWidgetUnderTest(chartConfigs: [config]));
      await tester.pump();

      final settingsBtn = find.byTooltip('Grafik Ayarları');
      expect(settingsBtn, findsOneWidget);

      await tester.tap(settingsBtn);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300)); // bottom sheet açılış animasyonu

      expect(find.text('Grafik Ayarları'), findsOneWidget);
      expect(find.text('Tamam'), findsOneWidget);
    });

    // Senaryo 6: Sheet'te eksen/renk değişince onConfigChanged doğru değerle çağrılıyor
    testWidgets('Senaryo 6: Sheet içinde eksen/renk değişince onConfigChanged doğru değerle çağrılır', (tester) async {
      tester.view.physicalSize = const Size(1000, 2500);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      ChartConfig? updated;
      final config = ChartConfig(xParameter: 'Zaman', y1Parameter: 'Güç');

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: ChartSettingsSheet(
                config: config,
                onConfigChanged: (cfg) => updated = cfg,
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      // İkinci ölçüm çipe dokununca eklenir, rengi birincisinden farklı olur
      await tester.tap(find.text('Gerilim · V'));
      await tester.pump();
      expect(updated, isNotNull);
      expect(updated!.y2Parameter, 'Gerilim');
      expect(updated!.y2Color, isNot(updated!.y1Color));

      // Birinci ölçüm kaldırılınca ikincisi onun yerine geçer
      await tester.tap(find.text('Güç · W'));
      await tester.pump();
      expect(updated!.y1Parameter, 'Gerilim');
      expect(updated!.y2Parameter, isNull);

      // Son kalan ölçüm kaldırılamaz
      await tester.tap(find.text('Gerilim · V'));
      await tester.pump();
      expect(updated!.y1Parameter, 'Gerilim');

      // Renk noktası
      await tester.tap(find.byTooltip('Gerilim: Mor'));
      await tester.pump();
      expect(updated!.y1Color, Colors.purple);
    });

    // Senaryo 7: Normalize anahtarı onConfigChanged tetikler
    testWidgets('Senaryo 7: Normalize anahtarı onConfigChanged tetikler', (tester) async {
      tester.view.physicalSize = const Size(1000, 2500);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      ChartConfig? updated;
      final config = ChartConfig(xParameter: 'Zaman', y1Parameter: 'Güç', y2Parameter: 'Işınım', isNormalized: false);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: ChartSettingsSheet(
                config: config,
                onConfigChanged: (cfg) => updated = cfg,
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      await tester.tap(find.text('Gelişmiş'));
      await tester.pumpAndSettle();
      final normSwitch = find.byType(Switch);
      expect(normSwitch, findsOneWidget);

      await tester.tap(normSwitch);
      await tester.pump();

      expect(updated, isNotNull);
      expect(updated!.isNormalized, isTrue);
    });
  
    testWidgets('Grafik türü ve hazır kalıplar ayarı doğru değiştirir', (tester) async {
      tester.view.physicalSize = const Size(1000, 2500);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      ChartConfig? updated;
      final config = ChartConfig(xParameter: 'Zaman', y1Parameter: 'Güç', y2Parameter: 'Işınım');
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: ChartSettingsSheet(config: config, onConfigChanged: (cfg) => updated = cfg),
          ),
        ),
      ));
      await tester.pump();

      // Zaman grafiğinde X seçimi yok
      expect(find.text('Yatay eksen (X)'), findsNothing);

      await tester.tap(find.text('İlişki'));
      await tester.pumpAndSettle();
      expect(updated!.xParameter, isNot('Zaman'));
      expect(updated!.y2Parameter, isNull);
      expect(find.text('Yatay eksen (X)'), findsOneWidget);

      await tester.tap(find.text('Gerilim + Akım'));
      await tester.pumpAndSettle();
      expect(updated!.xParameter, 'Zaman');
      expect(updated!.y1Parameter, 'Gerilim');
      expect(updated!.y2Parameter, 'Akım');

      await tester.tap(find.text('Güç – Işınım ilişkisi'));
      await tester.pumpAndSettle();
      expect(updated!.xParameter, 'Işınım');
      expect(updated!.y1Parameter, 'Güç');
    });
  });
}
