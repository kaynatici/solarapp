import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:solar_app/models/chart_config.dart';
import 'package:solar_app/models/solar_data.dart';
import 'package:solar_app/screens/dashboard/history_tab.dart';
import 'package:solar_app/widgets/history/history_widgets.dart';

final DateTime kNow = DateTime(2026, 5, 10, 18, 0);

SolarData olcum(DateTime t, double guc, {double ortam = 20}) => SolarData(
      time: t,
      ortamSicaklik: ortam,
      ortamNem: 50,
      panelSicaklik: 30,
      akim: 0.1,
      gerilim: 5,
      isinim: guc * 500,
      rawGuc: guc,
    );

/// 08:00–16:00 arası 10 dakikada bir, öğlen 1 W'a çıkan üretim.
List<SolarData> gun(DateTime day, {double k = 1}) => [
      for (int m = 8 * 60; m <= 16 * 60; m += 10)
        olcum(day.add(Duration(minutes: m)), k * (1 - ((m - 720) / 240).abs()).clamp(0.0, 1.0)),
    ];

Future<void> pumpHistory(
  WidgetTester tester, {
  DateTime? date,
  List<SolarData> dayData = const [],
  List<SolarData> previous = const [],
  bool isLoading = false,
  String? error,
  bool truncated = false,
  List<ChartConfig>? configs,
  ValueChanged<DateTime>? onDateChanged,
  VoidCallback? onRetry,
  void Function(int, ChartConfig)? onChanged,
}) async {
  tester.view.physicalSize = const Size(1000, 2400);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(() => tester.view.resetPhysicalSize());
  await tester.pumpWidget(MaterialApp(
    home: Scaffold(
      body: SingleChildScrollView(
        child: HistoryTab(
          selectedDate: date ?? DateTime(2026, 5, 9),
          dayData: dayData,
          previousDayData: previous,
          truncated: truncated,
          isLoading: isLoading,
          errorMessage: error,
          chartConfigs: configs ?? [ChartConfig(xParameter: 'Zaman', y1Parameter: 'Güç')],
          onDateChanged: onDateChanged ?? (_) {},
          onPickDate: () {},
          onAddChart: () {},
          onRemoveChart: (_) {},
          onChartConfigChanged: onChanged ?? (_, _) {},
          onRetry: onRetry,
          birimFiyat: 2.0,
          firstDate: DateTime(2026, 3, 1),
          clock: () => kNow,
        ),
      ),
    ),
  ));
  await tester.pump();
}

void main() {
  group('HistoryTab', () {
    testWidgets('Yüklenirken ilerleme göstergesi ve tarih çubuğu görünür', (tester) async {
      await pumpHistory(tester, isLoading: true);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.text('Cumartesi, 9 Mayıs 2026'), findsOneWidget);
      expect(find.text('Yeni Grafik Ekle'), findsOneWidget);
    });

    testWidgets('Hata metni ve tekrar dene düğmesi', (tester) async {
      var retried = false;
      await pumpHistory(tester, error: 'Bağlantı hatası', onRetry: () => retried = true);
      expect(find.text('Bağlantı hatası'), findsOneWidget);
      await tester.tap(find.text('Tekrar dene'));
      expect(retried, isTrue);
    });

    testWidgets('Ölçüm olmayan gün için bilgi kartı', (tester) async {
      await pumpHistory(tester);
      expect(find.text('Cumartesi, 9 Mayıs 2026 için ölçüm yok.'), findsOneWidget);
    });

    testWidgets('Önceki/sonraki gün ve Bugün düğmeleri', (tester) async {
      final asked = <DateTime>[];
      await pumpHistory(tester, onDateChanged: asked.add);
      await tester.tap(find.byTooltip('Önceki gün'));
      await tester.tap(find.byTooltip('Sonraki gün'));
      await tester.tap(find.text('Bugüne dön'));
      expect(asked, [DateTime(2026, 5, 8), DateTime(2026, 5, 10), DateTime(2026, 5, 10)]);

      // Bugündeyken ileri gidilemez ve "Bugüne dön" düğmesi yoktur
      asked.clear();
      await pumpHistory(tester, date: DateTime(2026, 5, 10), onDateChanged: asked.add);
      await tester.tap(find.byTooltip('Sonraki gün'));
      expect(asked, isEmpty);
      expect(find.text('Bugün · 10 Mayıs'), findsOneWidget);
      expect(find.text('Bugüne dön'), findsNothing);
    });

    testWidgets('Günün özeti önceki günle kıyaslanır', (tester) async {
      final day = DateTime(2026, 5, 9);
      await pumpHistory(tester, dayData: gun(day), previous: gun(DateTime(2026, 5, 8), k: 0.5));
      expect(find.text('Günün Özeti'), findsOneWidget);
      // Üçgen profil: 8 saat × 1 W / 2 = 4 Wh
      expect(find.textContaining('4.00', findRichText: true), findsOneWidget);
      expect(find.textContaining('%100 önceki güne göre'), findsOneWidget);
      expect(find.textContaining('12:00', findRichText: true), findsWidgets);
      expect(find.text('7 sa 40 dk'), findsOneWidget);
      expect(find.text('08:10 – 15:50'), findsOneWidget);
    });

    testWidgets('Grafik kartı: ayar penceresi ve önceki gün anahtarı', (tester) async {
      ChartConfig? changed;
      final config = ChartConfig(xParameter: 'Zaman', y1Parameter: 'Güç');
      await pumpHistory(
        tester,
        dayData: gun(DateTime(2026, 5, 9)),
        previous: gun(DateTime(2026, 5, 8)),
        configs: [config],
        onChanged: (_, c) => changed = c,
      );
      expect(find.byType(HistoryChartCard), findsOneWidget);
      expect(find.byTooltip('Grafiği Sil'), findsNothing); // tek grafik silinemez

      await tester.tap(find.text('Önceki günü göster'));
      await tester.pump();
      expect(changed?.compareYesterday, isTrue);

      await tester.tap(find.byTooltip('Grafik Ayarları'));
      await tester.pumpAndSettle();
      expect(find.text('Grafik Ayarları'), findsWidgets);
      expect(find.text('Hazır'), findsOneWidget);
    });

    testWidgets('Kayıt sınırına takılan gün için uyarı', (tester) async {
      await pumpHistory(tester, dayData: gun(DateTime(2026, 5, 9)), truncated: true);
      expect(find.textContaining('günün yalnızca bir kısmı'), findsOneWidget);
      expect(find.byType(LineChart), findsOneWidget);
    });
  });
}
