import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:solar_app/models/report_constants.dart';
import 'package:solar_app/screens/dashboard/reports_tab.dart';
import 'package:solar_app/widgets/big_stat_card.dart';

void main() {
  group('ReportsTab Widget Tests', () {
    final fixedNow = DateTime(2026, 5, 10);

    testWidgets('1. Üç rapor tipi için doğru dropdownlar görünür ve callbackler tetiklenir', (tester) async {
      tester.view.physicalSize = const Size(1200, 3000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      String? newType;

      Widget buildTab(String type) {
        return MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: ReportsTab(
                selectedReportType: type,
                reportYear: 2026,
                reportMonth: 5,
                selectedSeason: SeasonType.ilkbahar,
                totalPowerReport: 0,
                totalEnergyReport: 0,
                totalIncomeReport: 0,
                isCalculatingReport: false,
                reportErrorMessage: null,
                reportHasData: true,
                reportLimitReached: false,
                excelStartDate: DateTime(2026, 5, 1),
                excelEndDate: DateTime(2026, 5, 10),
                isExportingExcel: false,
                excelErrorMessage: null,
                now: fixedNow,
                onReportTypeChanged: (t) => newType = t,
                onYearChanged: (_) {},
                onMonthChanged: (_) {},
                onSeasonChanged: (_) {},
                onCalculate: () {},
                onDownloadPdf: () {},
                onExportExcel: () {},
                onPickExcelStartDate: () {},
                onPickExcelEndDate: () {},
              ),
            ),
          ),
        );
      }

      // (A) Aylık: Ay ve Yıl dropdownları görünmeli, Mevsim görünmemeli
      await tester.pumpWidget(buildTab(ReportType.aylik));
      expect(find.text('Ay'), findsOneWidget);
      expect(find.text('Yıl'), findsOneWidget);
      expect(find.text('Mevsim'), findsNothing);

      // ChoiceChip ile tipe tıklama testi
      await tester.tap(find.text(ReportType.mevsimlik));
      await tester.pump();
      expect(newType, ReportType.mevsimlik);

      // (B) Mevsimlik: Mevsim ve Yıl görünmeli, Ay görünmemeli
      await tester.pumpWidget(buildTab(ReportType.mevsimlik));
      expect(find.text('Mevsim'), findsOneWidget);
      expect(find.text('Yıl'), findsOneWidget);
      expect(find.text('Ay'), findsNothing);

      // (C) Yıllık: Sadece Yıl görünmeli, Ay ve Mevsim görünmemeli
      await tester.pumpWidget(buildTab(ReportType.yillik));
      expect(find.text('Yıl'), findsOneWidget);
      expect(find.text('Ay'), findsNothing);
      expect(find.text('Mevsim'), findsNothing);
    });

    testWidgets('2. Hesaplanıyor durumunda spinner gösterilir ve buton devre dışıdır', (tester) async {
      tester.view.physicalSize = const Size(1200, 3000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      bool calculateCalled = false;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: ReportsTab(
                selectedReportType: ReportType.aylik,
                reportYear: 2026,
                reportMonth: 5,
                selectedSeason: SeasonType.ilkbahar,
                totalPowerReport: 0,
                totalEnergyReport: 0,
                totalIncomeReport: 0,
                isCalculatingReport: true,
                reportErrorMessage: null,
                reportHasData: true,
                reportLimitReached: false,
                excelStartDate: DateTime(2026, 5, 1),
                excelEndDate: DateTime(2026, 5, 10),
                isExportingExcel: false,
                excelErrorMessage: null,
                now: fixedNow,
                onReportTypeChanged: (_) {},
                onYearChanged: (_) {},
                onMonthChanged: (_) {},
                onSeasonChanged: (_) {},
                onCalculate: () => calculateCalled = true,
                onDownloadPdf: () {},
                onExportExcel: () {},
                onPickExcelStartDate: () {},
                onPickExcelEndDate: () {},
              ),
            ),
          ),
        ),
      );

      // Spinner görünmeli, "Raporu Hesapla" metni gizlenmeli
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.text('Raporu Hesapla'), findsNothing);

      // Tıklanmaya çalışıldığında callback tetiklenmemeli
      await tester.tap(find.byType(CircularProgressIndicator));
      await tester.pump();
      expect(calculateCalled, isFalse);
    });

    testWidgets('3. Sonuç kartları, sınır uyarısı ve buton callbackleri doğru tetiklenir', (tester) async {
      tester.view.physicalSize = const Size(1200, 3000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      bool calculateCalled = false;
      bool pdfCalled = false;
      bool excelCalled = false;
      bool pickStartCalled = false;
      bool pickEndCalled = false;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: ReportsTab(
                selectedReportType: ReportType.aylik,
                reportYear: 2026,
                reportMonth: 5,
                selectedSeason: SeasonType.ilkbahar,
                totalPowerReport: 1450.5,
                totalEnergyReport: 235.8,
                totalIncomeReport: 540.2,
                isCalculatingReport: false,
                reportErrorMessage: null,
                reportHasData: true,
                reportLimitReached: true,
                excelStartDate: DateTime(2026, 5, 1),
                excelEndDate: DateTime(2026, 5, 10),
                isExportingExcel: false,
                excelErrorMessage: null,
                now: fixedNow,
                onReportTypeChanged: (_) {},
                onYearChanged: (_) {},
                onMonthChanged: (_) {},
                onSeasonChanged: (_) {},
                onCalculate: () => calculateCalled = true,
                onDownloadPdf: () => pdfCalled = true,
                onExportExcel: () => excelCalled = true,
                onPickExcelStartDate: () => pickStartCalled = true,
                onPickExcelEndDate: () => pickEndCalled = true,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Veri sınırına ulaşıldı uyarısı görünmeli
      expect(find.text('Veri Sınırına Ulaşıldı'), findsOneWidget);

      // 3 adet BigStatCard kartı çizilmeli
      expect(find.byType(BigStatCard), findsNWidgets(3));
      expect(find.text('ORTALAMA GÜÇ'), findsOneWidget);
      expect(find.text('TOPLAM ENERJİ'), findsOneWidget);
      expect(find.text('TAHMİNİ GELİR'), findsOneWidget);

      // Raporu Hesapla butonuna basma
      await tester.tap(find.text('Raporu Hesapla'));
      expect(calculateCalled, isTrue);

      // PDF İndir butonuna basma
      await tester.tap(find.text('PDF Olarak İndir'));
      expect(pdfCalled, isTrue);

      // Excel İndir butonuna basma
      await tester.tap(find.text('Excel Olarak İndir'));
      expect(excelCalled, isTrue);

      // Excel başlangıç ve bitiş tarih seçicilerine tıklama
      await tester.tap(find.text('01.05.2026'));
      expect(pickStartCalled, isTrue);

      await tester.tap(find.text('10.05.2026'));
      expect(pickEndCalled, isTrue);
    });
  });
}
