import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:solar_app/models/chart_config.dart';
import 'package:solar_app/models/solar_data.dart';
import 'package:solar_app/screens/dashboard/history_tab.dart';
import 'package:solar_app/widgets/chart_card.dart';

void main() {
  group('HistoryTab Widget Tests', () {
    testWidgets('1. Yükleniyor durumunda CircularProgressIndicator çizer', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: HistoryTab(
              selectedDate: DateTime(2026, 5, 10),
              historyIntervalData: const [],
              isLoadingHistory: true,
              historyErrorMessage: null,
              historyChartConfigs: [
                ChartConfig(xParameter: 'Zaman', y1Parameter: 'Güç', y1Color: Colors.teal),
              ],
              onDateTap: () {},
              onAddChart: () {},
              onRemoveChart: (_) {},
              onChartConfigChanged: (index, config) {},
            ),
          ),
        ),
      );

      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.text('Tarih Seç: 10.05.2026'), findsOneWidget);
      expect(find.text('Yeni Grafik Ekle'), findsOneWidget);
    });

    testWidgets('2. Hata durumunda hata metnini ve Tekrar Dene butonunu gösterir, callback tetiklenir', (tester) async {
      bool retryCalled = false;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: HistoryTab(
              selectedDate: DateTime(2026, 5, 10),
              historyIntervalData: const [],
              isLoadingHistory: false,
              historyErrorMessage: 'Geçmiş verisi yüklenirken hata oluştu.',
              historyChartConfigs: [
                ChartConfig(xParameter: 'Zaman', y1Parameter: 'Güç', y1Color: Colors.teal),
              ],
              onDateTap: () {},
              onAddChart: () {},
              onRemoveChart: (_) {},
              onChartConfigChanged: (index, config) {},
              onRetry: () => retryCalled = true,
            ),
          ),
        ),
      );

      expect(find.text('Geçmiş verisi yüklenirken hata oluştu.'), findsOneWidget);
      expect(find.text('Tekrar Dene'), findsOneWidget);

      await tester.tap(find.text('Tekrar Dene'));
      await tester.pump();

      expect(retryCalled, isTrue);
    });

    testWidgets('3. Boş gün durumunda (tüm veriler null) bilgilendirme metni gösterir', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: HistoryTab(
              selectedDate: DateTime(2026, 5, 10),
              historyIntervalData: const [null, null, null],
              isLoadingHistory: false,
              historyErrorMessage: null,
              historyChartConfigs: [
                ChartConfig(xParameter: 'Zaman', y1Parameter: 'Güç', y1Color: Colors.teal),
              ],
              onDateTap: () {},
              onAddChart: () {},
              onRemoveChart: (_) {},
              onChartConfigChanged: (index, config) {},
            ),
          ),
        ),
      );

      expect(find.text('Seçilen güne ait veri bulunamadı.'), findsOneWidget);
    });

    testWidgets('4. Veri var durumunda grafik kartı ve kontroller doğru çizilir, callbackler tetiklenir', (tester) async {
      tester.view.physicalSize = const Size(1200, 3000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      bool dateTapped = false;
      bool addChartTapped = false;
      int? removedIndex;
      bool configChanged = false;

      final t1 = DateTime(2026, 5, 10, 10, 0);
      final t2 = DateTime(2026, 5, 10, 10, 10);
      final d1 = SolarData(
        time: t1,
        gerilim: 220,
        akim: 5,
        ortamSicaklik: 25,
        ortamNem: 40,
        panelSicaklik: 30,
        isinim: 500,
        rawGuc: 1100,
      );
      final d2 = SolarData(
        time: t2,
        gerilim: 220,
        akim: 6,
        ortamSicaklik: 25,
        ortamNem: 40,
        panelSicaklik: 31,
        isinim: 600,
        rawGuc: 1320,
      );

      final config1 = ChartConfig(
        xParameter: 'Zaman',
        y1Parameter: 'Güç',
        y1Color: Colors.teal,
      );
      final config2 = ChartConfig(
        xParameter: 'Zaman',
        y1Parameter: 'Gerilim',
        y1Color: Colors.blue,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: HistoryTab(
                selectedDate: DateTime(2026, 5, 10),
                historyIntervalData: [d1, d2],
                isLoadingHistory: false,
                historyErrorMessage: null,
                historyChartConfigs: [config1, config2],
                onDateTap: () => dateTapped = true,
                onAddChart: () => addChartTapped = true,
                onRemoveChart: (idx) => removedIndex = idx,
                onChartConfigChanged: (idx, cfg) => configChanged = true,
              ),
            ),
          ),
        ),
      );

      // Başlık butonları
      expect(find.text('Tarih Seç: 10.05.2026'), findsOneWidget);
      await tester.tap(find.text('Tarih Seç: 10.05.2026'));
      expect(dateTapped, isTrue);

      expect(find.text('Yeni Grafik Ekle'), findsOneWidget);
      await tester.tap(find.text('Yeni Grafik Ekle'));
      expect(addChartTapped, isTrue);

      // İki adet ChartCard bulunmalı
      expect(find.byType(ChartCard), findsNWidgets(2));

      // İlk kartın sil butonuna basıldığında onRemoveChart tetiklenmeli
      final deleteButtons = find.byTooltip('Grafiği Sil');
      expect(deleteButtons, findsNWidgets(2));
      await tester.tap(deleteButtons.first);
      expect(removedIndex, 0);

      // Normalize Switch toggle edilince onChartConfigChanged tetiklenmeli
      final switches = find.byType(Switch);
      expect(switches, findsWidgets);
      await tester.tap(switches.first);
      expect(configChanged, isTrue);
    });
  });
}
