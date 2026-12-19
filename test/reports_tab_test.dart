import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:solar_app/controllers/report_controller.dart';
import 'package:solar_app/models/panel.dart';
import 'package:solar_app/models/report_constants.dart';
import 'package:solar_app/screens/dashboard/reports_tab.dart';
import 'package:solar_app/services/report_service.dart';
import 'package:solar_app/widgets/big_stat_card.dart';

void main() {
  group('ReportsTab 8 Senaryo Widget Tests', () {
    final fixedNow = DateTime(2026, 5, 10);

    Widget createWidgetUnderTest({
      String selectedReportType = ReportType.aylik,
      int reportYear = 2026,
      int reportMonth = 5,
      String selectedSeason = SeasonType.ilkbahar,
      double totalPowerReport = 0,
      double totalEnergyReport = 0,
      double totalIncomeReport = 0,
      bool isCalculatingReport = false,
      String? reportErrorMessage,
      bool reportHasData = true,
      bool reportLimitReached = false,
      DateTime? excelStartDate,
      DateTime? excelEndDate,
      bool isExportingExcel = false,
      String? excelErrorMessage,
      String? excelNotice,
      DateTime? now,
      int? maxReportMonths,
      ValueChanged<String>? onReportTypeChanged,
      ValueChanged<String>? onYearChanged,
      ValueChanged<String>? onMonthChanged,
      ValueChanged<String>? onSeasonChanged,
      VoidCallback? onCalculate,
      VoidCallback? onDownloadPdf,
      VoidCallback? onExportExcel,
      VoidCallback? onPickExcelStartDate,
      VoidCallback? onPickExcelEndDate,
    }) {
      return MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: ReportsTab(
              selectedReportType: selectedReportType,
              reportYear: reportYear,
              reportMonth: reportMonth,
              selectedSeason: selectedSeason,
              totalPowerReport: totalPowerReport,
              totalEnergyReport: totalEnergyReport,
              totalIncomeReport: totalIncomeReport,
              isCalculatingReport: isCalculatingReport,
              reportErrorMessage: reportErrorMessage,
              reportHasData: reportHasData,
              reportLimitReached: reportLimitReached,
              excelStartDate: excelStartDate ?? DateTime(2026, 5, 1),
              excelEndDate: excelEndDate ?? DateTime(2026, 5, 10),
              isExportingExcel: isExportingExcel,
              excelErrorMessage: excelErrorMessage,
              excelNotice: excelNotice,
              now: now ?? fixedNow,
              maxReportMonths: maxReportMonths,
              onReportTypeChanged: onReportTypeChanged ?? (_) {},
              onYearChanged: onYearChanged ?? (_) {},
              onMonthChanged: onMonthChanged ?? (_) {},
              onSeasonChanged: onSeasonChanged ?? (_) {},
              onCalculate: onCalculate ?? () {},
              onDownloadPdf: onDownloadPdf ?? () {},
              onExportExcel: onExportExcel ?? () {},
              onPickExcelStartDate: onPickExcelStartDate ?? () {},
              onPickExcelEndDate: onPickExcelEndDate ?? () {},
            ),
          ),
        ),
      );
    }

    // Senaryo 1: Üç rapor tipi için doğru seçiciler (Aylık: ay+yıl, Mevsimlik: mevsim+yıl, Yıllık: yıl)
    testWidgets('Senaryo 1: Üç rapor tipi için doğru seçiciler', (tester) async {
      tester.view.physicalSize = const Size(1200, 3000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      // 1A. Aylık
      await tester.pumpWidget(createWidgetUnderTest(selectedReportType: ReportType.aylik));
      expect(find.text('Ay'), findsOneWidget);
      expect(find.text('Yıl'), findsOneWidget);
      expect(find.text('Mevsim'), findsNothing);

      // 1B. Mevsimlik
      await tester.pumpWidget(createWidgetUnderTest(selectedReportType: ReportType.mevsimlik));
      expect(find.text('Mevsim'), findsOneWidget);
      expect(find.text('Yıl'), findsOneWidget);
      expect(find.text('Ay'), findsNothing);

      // 1C. Yıllık
      await tester.pumpWidget(createWidgetUnderTest(selectedReportType: ReportType.yillik));
      expect(find.text('Yıl'), findsOneWidget);
      expect(find.text('Ay'), findsNothing);
      expect(find.text('Mevsim'), findsNothing);
    });

    testWidgets('Aralıkta mevsimlik rapor açılır ve geçmiş mevsimler listelenir', (tester) async {
      tester.view.physicalSize = const Size(1200, 3000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await tester.pumpWidget(createWidgetUnderTest(
        selectedReportType: ReportType.mevsimlik,
        selectedSeason: SeasonType.ilkbahar,
        reportMonth: 12,
        now: DateTime(2026, 12, 17),
      ));
      expect(tester.takeException(), isNull);
      await tester.tap(find.text(SeasonType.ilkbahar));
      await tester.pumpAndSettle();
      expect(find.text(SeasonType.yaz), findsWidgets);
      expect(find.text(SeasonType.sonbahar), findsWidgets);
    });

    group('İzleyici rapor sınırı', () {
      ChoiceChip chip(WidgetTester tester, String type) =>
          tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, type));

      testWidgets('İzleyici sınırı aşan yıllık raporu seçemez ve nedenini görür', (tester) async {
        tester.view.physicalSize = const Size(1200, 3000);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        final selected = <String>[];
        await tester.pumpWidget(createWidgetUnderTest(
          maxReportMonths: 3,
          onReportTypeChanged: selected.add,
        ));

        expect(chip(tester, ReportType.yillik).onSelected, isNull);
        expect(chip(tester, ReportType.aylik).onSelected, isNotNull);
        expect(chip(tester, ReportType.mevsimlik).onSelected, isNotNull,
            reason: 'mevsim 3 takvim ayıdır, sınıra sığar');
        expect(
          find.text('İzleyiciler en fazla 3 aylık rapor hesaplayabilir '
              '(Aylık veya Mevsimlik). Daha uzun raporlar için panel sahibinden yönetici '
              'yetkisi isteyebilirsiniz.'),
          findsOneWidget,
        );

        await tester.tap(find.text(ReportType.yillik));
        await tester.tap(find.text(ReportType.mevsimlik));
        await tester.pump();
        expect(selected, [ReportType.mevsimlik]);
      });

      testWidgets('Sahip ve yönetici için tüm türler açık, sınır mesajı yok', (tester) async {
        tester.view.physicalSize = const Size(1200, 3000);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        for (final role in [PanelRole.sahip, PanelRole.yonetici]) {
          final selected = <String>[];
          await tester.pumpWidget(createWidgetUnderTest(
            maxReportMonths: role.maxReportMonths,
            onReportTypeChanged: selected.add,
          ));
          for (final type in ReportType.values) {
            expect(chip(tester, type).onSelected, isNotNull, reason: '${role.name}: $type');
          }
          expect(find.textContaining('İzleyiciler en fazla'), findsNothing);
          await tester.tap(find.text(ReportType.yillik));
          await tester.pump();
          expect(selected, [ReportType.yillik], reason: role.name);
        }
      });

      testWidgets('Excel aralığı sınıra çekildiğinde hata değil bilgi mesajı görünür', (tester) async {
        tester.view.physicalSize = const Size(1200, 3000);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        final c = ReportController(
          clock: () => fixedNow,
          birimFiyat: 2.0,
          maxReportMonths: 3,
          loadSummaries: (_, _) async => const {},
          rawLoaderFactory: ({required int maxRecords}) =>
              (_, _) async => const ReportFetchResult(docs: [], limitReached: false),
        );
        c.setExcelEnd(DateTime(2026, 5, 31));
        c.setExcelStart(DateTime(2026, 1, 1));

        await tester.pumpWidget(createWidgetUnderTest(
          maxReportMonths: c.maxReportMonths,
          excelStartDate: c.excelStart,
          excelEndDate: c.excelEnd,
          excelErrorMessage: c.excelErrorMessage,
          excelNotice: c.excelNotice,
        ));
        expect(find.text('01.01.2026'), findsOneWidget);
        expect(find.text('31.03.2026'), findsOneWidget);
        final mesaj = find.text('İzleyiciler en fazla 3 aylık aralık dışa aktarabilir; '
            'bitiş tarihi 31.03.2026 olarak ayarlandı.');
        expect(mesaj, findsOneWidget);
        expect(tester.widget<Text>(mesaj).style?.color, isNot(Colors.red),
            reason: 'sınıra çekme bir hata değildir');
        expect(c.excelErrorMessage, isNull);
      });
    });

    // Senaryo 2: Hesaplanıyor durumunda buton devre dışı / spinner
    testWidgets('Senaryo 2: Hesaplanıyor durumunda buton devre dışı/spinner', (tester) async {
      tester.view.physicalSize = const Size(1200, 3000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      bool calculateCalled = false;
      await tester.pumpWidget(createWidgetUnderTest(
        isCalculatingReport: true,
        onCalculate: () => calculateCalled = true,
      ));

      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.text('Raporu Hesapla'), findsNothing);

      await tester.tap(find.byType(CircularProgressIndicator));
      await tester.pump();
      expect(calculateCalled, isFalse);
    });

    // Senaryo 3: Sonuç kartı değer ve birimleri
    testWidgets('Senaryo 3: Sonuç kartı değer ve birimleri', (tester) async {
      tester.view.physicalSize = const Size(1200, 3000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await tester.pumpWidget(createWidgetUnderTest(
        totalPowerReport: 1500.0,
        totalEnergyReport: 320.5,
        totalIncomeReport: 850.75,
      ));
      await tester.pumpAndSettle();

      expect(find.byType(BigStatCard), findsNWidgets(3));
      expect(find.text('ORTALAMA GÜÇ'), findsOneWidget);
      expect(find.text('W'), findsOneWidget);
      expect(find.text('TOPLAM ENERJİ'), findsOneWidget);
      expect(find.text('kWh'), findsOneWidget);
      expect(find.text('TAHMİNİ GELİR'), findsOneWidget);
      expect(find.text('TL'), findsOneWidget);
    });

    // Senaryo 4: reportHasData = false
    testWidgets('Senaryo 4: reportHasData=false durumunda dönem verisi bulunamadı uyarısı', (tester) async {
      tester.view.physicalSize = const Size(1200, 3000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await tester.pumpWidget(createWidgetUnderTest(reportHasData: false));
      expect(find.text('Bu dönem için veri bulunamadı.'), findsOneWidget);
      expect(find.byIcon(Icons.info_outline), findsOneWidget);
    });

    // Senaryo 5: reportErrorMessage
    testWidgets('Senaryo 5: reportErrorMessage durumunda hata metni gösterimi', (tester) async {
      tester.view.physicalSize = const Size(1200, 3000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      const errorMsg = 'Rapor verisi Firestore üzerinden alınamadı.';
      await tester.pumpWidget(createWidgetUnderTest(reportErrorMessage: errorMsg));
      expect(find.text(errorMsg), findsOneWidget);
    });

    // Senaryo 6: 50.000 kayıt sınırı uyarısı açıkken görünüyor
    testWidgets('Senaryo 6: 50.000 kayıt sınırı uyarısı açıkken görünüyor', (tester) async {
      tester.view.physicalSize = const Size(1200, 3000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await tester.pumpWidget(createWidgetUnderTest(
        totalEnergyReport: 100,
        reportLimitReached: true,
      ));
      await tester.pumpAndSettle();

      expect(find.text('Veri Sınırına Ulaşıldı'), findsOneWidget);
      expect(
        find.text('Maksimum $kMaxReportRecords kayıt güvenlik sınırına ulaşıldı. Sonuçlar eksik olabilir.'),
        findsOneWidget,
      );
      expect(find.byIcon(Icons.warning_amber_rounded), findsOneWidget);
    });

    // Senaryo 7: Excel kartı durumları (tarih formatları, hazırlık spinnerı, hata metni)
    testWidgets('Senaryo 7: Excel kartı durumları (tarih formatları, hazırlık spinnerı, hata metni)', (tester) async {
      tester.view.physicalSize = const Size(1200, 3000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      // 7A. Tarih formatları ve normal indirme butonu
      await tester.pumpWidget(createWidgetUnderTest(
        excelStartDate: DateTime(2026, 4, 15),
        excelEndDate: DateTime(2026, 4, 25),
      ));
      expect(find.text('15.04.2026'), findsOneWidget);
      expect(find.text('25.04.2026'), findsOneWidget);
      expect(find.text('Excel Olarak İndir'), findsOneWidget);

      // 7B. Hazırlanıyor spinner durumu
      await tester.pumpWidget(createWidgetUnderTest(isExportingExcel: true));
      expect(find.text('Hazırlanıyor...'), findsOneWidget);

      // 7C. Hata metni gösterimi
      const excelErr = 'Excel dosyası oluşturulurken hata oluştu.';
      await tester.pumpWidget(createWidgetUnderTest(excelErrorMessage: excelErr));
      expect(find.text(excelErr), findsOneWidget);
    });

    // Senaryo 8: Her callback'in tetiklenmesi
    testWidgets('Senaryo 8: Her callbackin tetiklenmesi', (tester) async {
      tester.view.physicalSize = const Size(1200, 3000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      String? changedType;
      String? changedMonth;
      String? changedYear;
      bool calculateCalled = false;
      bool pdfCalled = false;
      bool excelCalled = false;
      bool pickStartCalled = false;
      bool pickEndCalled = false;

      await tester.pumpWidget(createWidgetUnderTest(
        selectedReportType: ReportType.aylik,
        totalEnergyReport: 100,
        onReportTypeChanged: (t) => changedType = t,
        onMonthChanged: (m) => changedMonth = m,
        onYearChanged: (y) => changedYear = y,
        onCalculate: () => calculateCalled = true,
        onDownloadPdf: () => pdfCalled = true,
        onExportExcel: () => excelCalled = true,
        onPickExcelStartDate: () => pickStartCalled = true,
        onPickExcelEndDate: () => pickEndCalled = true,
      ));
      await tester.pumpAndSettle();

      // 1. onReportTypeChanged
      await tester.tap(find.text(ReportType.yillik));
      await tester.pump();
      expect(changedType, ReportType.yillik);

      // 2. onCalculate
      await tester.tap(find.text('Raporu Hesapla'));
      expect(calculateCalled, isTrue);

      // 3. onDownloadPdf
      await tester.tap(find.text('PDF Olarak İndir'));
      expect(pdfCalled, isTrue);

      // 4. onExportExcel
      await tester.tap(find.text('Excel Olarak İndir'));
      expect(excelCalled, isTrue);

      // 5. onPickExcelStartDate
      await tester.tap(find.text('01.05.2026'));
      expect(pickStartCalled, isTrue);

      // 6. onPickExcelEndDate
      await tester.tap(find.text('10.05.2026'));
      expect(pickEndCalled, isTrue);

      // 7. onMonthChanged (Dropdown açıp seçme)
      await tester.tap(find.text('Mayıs'));
      await tester.pumpAndSettle();
      // DropdownMenuItem içindeki Nisan'a dokun
      await tester.tap(find.text('Nisan').last);
      await tester.pumpAndSettle();
      expect(changedMonth, 'Nisan');

      // 8. onYearChanged (Dropdown açıp seçme)
      await tester.tap(find.text('2026'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('2025').last);
      await tester.pumpAndSettle();
      expect(changedYear, '2025');

      // 9. onSeasonChanged (Mevsimlik modunda test)
      String? changedSeason;
      await tester.pumpWidget(createWidgetUnderTest(
        selectedReportType: ReportType.mevsimlik,
        onSeasonChanged: (s) => changedSeason = s,
      ));
      await tester.pumpAndSettle();
      await tester.tap(find.text(SeasonType.ilkbahar));
      await tester.pumpAndSettle();
      await tester.tap(find.text(SeasonType.kis).last);
      await tester.pumpAndSettle();
      expect(changedSeason, SeasonType.kis);
    });
  });
}
