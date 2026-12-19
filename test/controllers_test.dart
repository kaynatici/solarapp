import 'package:firebase_core/firebase_core.dart' show FirebaseException;
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:solar_app/controllers/dashboard_settings.dart';
import 'package:solar_app/controllers/history_controller.dart';
import 'package:solar_app/controllers/report_controller.dart';
import 'package:solar_app/models/report_constants.dart';
import 'package:solar_app/services/report_service.dart';

Map<String, dynamic> olcum(DateTime t, double guc) => {'zaman_damgasi': t.millisecondsSinceEpoch, 'guc': guc};

void main() {
  group('ReportController', () {
    ReportController make({
      required DateTime now,
      Map<String, Map<String, dynamic>> summaries = const {},
      List<Map<String, dynamic>> raw = const [],
      bool rawLimit = false,
      List<int>? maxRecordsSeen,
    }) =>
        ReportController(
          clock: () => now,
          birimFiyat: 2.0,
          loadSummaries: (_, _) async => summaries,
          rawLoaderFactory: ({required int maxRecords}) {
            maxRecordsSeen?.add(maxRecords);
            return (start, end) async => ReportFetchResult(
                  docs: raw.where((d) {
                    final t = DateTime.fromMillisecondsSinceEpoch(d['zaman_damgasi'] as int);
                    return !t.isBefore(start) && !t.isAfter(end);
                  }).toList(),
                  limitReached: rawLimit,
                );
          },
        );

    test('Başlangıçta bugünün yılı ve ayı seçilidir', () {
      final c = make(now: DateTime(2025, 7, 15));
      expect(c.year, 2025);
      expect(c.month, 7);
      expect(c.periodLabel, '${kMonths[6]} 2025');
    });

    test('İçinde bulunulan yıl seçilince ay ve mevsim bugünü geçmez', () {
      final c = make(now: DateTime(2025, 4, 10));
      c.setYear(2024);
      c.setMonth(11);
      c.setSeason(SeasonType.sonbahar);
      c.setYear(2025);
      expect(c.month, 4);
      expect(c.season, SeasonType.ilkbahar);
    });

    test('Seçili mevsim her ay listede bulunur; aralıkta başlayan kış seçilebilir', () {
      for (var m = 1; m <= 12; m++) {
        final now = DateTime(2026, m, 15);
        expect(ReportService.availableSeasons(2026, now), contains(make(now: now).season), reason: '$m. ay');
      }
      final c = make(now: DateTime(2026, 12, 17));
      c.setReportType(ReportType.mevsimlik);
      c.setSeason(SeasonType.yaz);
      c.setYear(2027);
      expect(c.season, SeasonType.kis);
      // Aylık raporda 2027 listede yoktur
      c.setReportType(ReportType.aylik);
      expect(c.year, 2026);
      expect(c.month, 12);
    });

    test('Bağlantı yoksa rapor ve Excel anlaşılır hata verir, özet yazılmaz', () async {
      final saved = <String>[];
      Never offline() => throw FirebaseException(plugin: 'cloud_firestore', code: 'unavailable');
      final c = ReportController(
        clock: () => DateTime(2025, 3, 10),
        birimFiyat: 2.0,
        loadSummaries: (_, _) async => offline(),
        rawLoaderFactory: ({required int maxRecords}) => (_, _) async => offline(),
        saveSummary: (key, _) async => saved.add(key),
      );
      expect(await c.calculate(), ReportOutcome.error);
      expect(c.errorMessage, contains('internet bağlantısı'));
      expect(c.isCalculating, isFalse);
      expect(await c.buildExcel(), isNull);
      expect(c.excelErrorMessage, contains('internet bağlantısı'));
      expect(saved, isEmpty);
    });

    test('Birim fiyat değişince eski sonuç temizlenir', () {
      final c = make(now: DateTime(2026, 4, 10));
      int count = 0;
      c.addListener(() => count++);
      c.birimFiyat = c.birimFiyat;
      expect(count, 0);
      c.birimFiyat = 4.2;
      expect(c.birimFiyat, 4.2);
      expect(count, 1);
    });

    test('Gelecek dönem için hesaplama yapılmaz', () async {
      final c = make(now: DateTime(2025, 4, 10));
      c.setMonth(5);
      expect(await c.calculate(), ReportOutcome.futurePeriod);
      expect(c.isCalculating, isFalse);
    });

    test('Özet + ham veri toplamları hesaplanır, gelir panel fiyatıyla bulunur', () async {
      final c = make(
        now: DateTime(2025, 1, 3, 15),
        summaries: {
          '2025-01-01': {'blokGucToplami': 600.0, 'blokSayisi': 2, 'kayitSayisi': 2},
        },
        raw: [olcum(DateTime(2025, 1, 2, 12), 300)],
      );
      c.setMonth(1);
      final notified = <bool>[];
      c.addListener(() => notified.add(c.isCalculating));

      expect(await c.calculate(), ReportOutcome.ok);
      expect(notified.first, isTrue, reason: 'hesaplama başında yükleniyor durumu bildirilir');
      expect(notified.last, isFalse);
      expect(c.avgPower, 300);
      expect(c.totalEnergy, closeTo(0.15, 1e-12)); // 900 W·blok × 1/6 sa / 1000
      expect(c.totalIncome, closeTo(0.30, 1e-12));
      expect(c.hasData, isTrue);
    });

    test('Dönem değişince eski sonuç silinir; PDF hesaplanan dönemin adını kullanır', () async {
      final c = make(
        now: DateTime(2025, 1, 3, 15),
        summaries: {
          '2025-01-01': {'blokGucToplami': 600.0, 'blokSayisi': 2, 'kayitSayisi': 2},
        },
      );
      c.setMonth(1);
      await c.calculate();
      expect(c.resultPeriodLabel, '${kMonths[0]} 2025');
      expect(c.totalEnergy, greaterThan(0));

      c.setYear(2024);
      c.setMonth(12);
      expect(c.totalEnergy, 0, reason: 'başka dönemin sonucu ekranda kalmaz');
      expect(c.avgPower, 0);
      expect(c.resultPeriodLabel, isNull);
      expect(c.periodLabel, '${kMonths[11]} 2024');
    });

    test('Veri yoksa noData döner ve hasData false olur', () async {
      final c = make(now: DateTime(2025, 1, 3));
      expect(await c.calculate(), ReportOutcome.noData);
      expect(c.hasData, isFalse);
    });

    test('Ham veri sınırına takılınca limitReached döner', () async {
      final c = make(now: DateTime(2025, 1, 3), raw: [olcum(DateTime(2025, 1, 2, 12), 100)], rawLimit: true);
      expect(await c.calculate(), ReportOutcome.limitReached);
      expect(c.limitReached, isTrue);
    });

    test('Excel tarih aralığı tutarlı tutulur', () {
      final c = make(now: DateTime(2025, 1, 10));
      c.setExcelStart(DateTime(2025, 1, 8));
      expect(c.excelEnd, DateTime(2025, 1, 10), reason: 'bitiş başlangıçtan sonraysa değişmez');
      c.setExcelStart(DateTime(2025, 1, 12));
      expect(c.excelEnd, DateTime(2025, 1, 12), reason: 'bitiş başlangıçtan önce kalamaz');
      c.setExcelEnd(DateTime(2025, 1, 5));
      expect(c.excelStart, DateTime(2025, 1, 5));
      expect(c.excelFileName, 'solar_veriler_2025-1-5_2025-1-5.xlsx');
    });

    group('İzleyici ay sınırı', () {
      // Hesaplar sabitin o anki değerinden bağımsız olarak 3 ay üzerinden denenir.
      ReportController izleyici(DateTime now) => ReportController(
            clock: () => now,
            birimFiyat: 2.0,
            maxReportMonths: 3,
            loadSummaries: (_, _) async => const {},
            rawLoaderFactory: ({required int maxRecords}) =>
                (_, _) async => const ReportFetchResult(docs: [], limitReached: false),
          );

      test('Sınırı aşan rapor türü seçilemez; sınırsız controller her türü seçer', () {
        final c = izleyici(DateTime(2026, 5, 10));
        expect(c.allowedReportTypes, [ReportType.aylik, ReportType.mevsimlik]);
        c.setReportType(ReportType.yillik);
        expect(c.reportType, ReportType.aylik);
        c.setReportType(ReportType.mevsimlik);
        expect(c.reportType, ReportType.mevsimlik);

        final sahip = make(now: DateTime(2026, 5, 10));
        expect(sahip.allowedReportTypes, ReportType.values);
        sahip.setReportType(ReportType.yillik);
        expect(sahip.reportType, ReportType.yillik);
      });

      test('Excel aralığı 3 takvim ayını aşınca diğer uç sınıra çekilir ve mesaj verilir', () {
        final c = izleyici(DateTime(2026, 6, 10));
        // Tam 3 ay (1 Mart–31 Mayıs) sığar
        c.setExcelEnd(DateTime(2026, 5, 31));
        c.setExcelStart(DateTime(2026, 3, 1));
        expect((c.excelStart, c.excelEnd), (DateTime(2026, 3, 1), DateTime(2026, 5, 31)));
        expect(c.excelNotice, isNull);

        // Başlangıç geriye alınınca bitiş öne çekilir; bu bir hata değil, bilgilendirmedir
        c.setExcelStart(DateTime(2026, 2, 28));
        expect(c.excelEnd, DateTime(2026, 5, 27));
        expect(c.excelNotice, 'İzleyiciler en fazla 3 aylık aralık dışa aktarabilir; '
            'bitiş tarihi 27.05.2026 olarak ayarlandı.');
        expect(c.excelErrorMessage, isNull);

        // Bitiş ileri alınınca başlangıç kaydırılır
        c.setExcelEnd(DateTime(2026, 6, 10));
        expect(c.excelStart, DateTime(2026, 3, 11));
        expect(c.excelNotice, contains('başlangıç tarihi 11.03.2026'));
        // Başlangıç tarafında ay sonu kısılır (30 Kasım + 3 ay → Şubat sonu)
        c.setExcelStart(DateTime(2025, 11, 30));
        expect(c.excelEnd, DateTime(2026, 2, 27));

        // Sınıra sığan yeni seçim eski mesajı temizler
        c.setExcelEnd(DateTime(2026, 1, 15));
        expect(c.excelNotice, isNull);
      });

      // Sınır günleri yaz saati geçişine denk gelir (ABD: 8 Mart 2026 başlar, 1 Kasım 2026
      // biter). Duration(days: 1) burada 23/25 saat olduğundan eski kod bir gün kayıyordu.
      // Yalnızca yaz saatli bir dilimde (CI: TZ=America/New_York, Linux) anlamlıdır;
      // Windows'ta Dart TZ değişkenini dikkate almaz.
      test('Excel sınırı yaz saati geçişinde takvim günüyle hesaplanır', () {
        final c = izleyici(DateTime(2027, 3, 1));
        c.setExcelEnd(DateTime(2026, 3, 20));
        c.setExcelStart(DateTime(2025, 12, 9));
        expect(c.excelEnd, DateTime(2026, 3, 8), reason: '9 Mart − 1 takvim günü');
        expect(c.excelNotice, contains('08.03.2026'));

        c.setExcelEnd(DateTime(2027, 2, 1));
        expect(c.excelStart, DateTime(2026, 11, 2), reason: '1 Kasım + 1 takvim günü');
        expect(c.excelNotice, contains('02.11.2026'));
      });

      // Bitiş tarafından sınıra çekmede ay sonu kısılması geri alınamaz:
      // 30 Nisan − 3 ay = 30 Ocak, ama 31 Ocak + 3 ay = 30 Nisan (sığmaz).
      test('Excel bitişi ay sonundayken başlangıç sınıra sığan ilk güne çekilir', () {
        final c = izleyici(DateTime(2026, 6, 10));

        void sigarVeEnUzun(String durum) {
          // Ortaya çıkan aralık kontrole göre sığar: başlangıç yeniden seçilince değişmez
          final (bas, bit) = (c.excelStart, c.excelEnd);
          c.setExcelStart(bas);
          expect((c.excelStart, c.excelEnd), (bas, bit), reason: '$durum: aralık sınıra sığmalı');
          expect(c.excelNotice, isNull, reason: durum);
          // ve bir gün daha erken başlamak sınırı aşar (aralık en uzun hâlindedir)
          c.setExcelStart(DateTime(bas.year, bas.month, bas.day - 1));
          expect(c.excelEnd.isBefore(bit), isTrue, reason: '$durum: bir gün erkeni sığmamalı');
        }

        c.setExcelEnd(DateTime(2026, 1, 31));
        c.setExcelStart(DateTime(2026, 1, 31));
        c.setExcelEnd(DateTime(2026, 4, 30));
        expect(c.excelStart, DateTime(2026, 2, 1));
        expect(c.excelNotice, 'İzleyiciler en fazla 3 aylık aralık dışa aktarabilir; '
            'başlangıç tarihi 01.02.2026 olarak ayarlandı.');
        sigarVeEnUzun('31 Ocak–30 Nisan');

        c.setExcelEnd(DateTime(2026, 1, 31));
        c.setExcelStart(DateTime(2025, 11, 1));
        c.setExcelEnd(DateTime(2026, 2, 28));
        expect(c.excelStart, DateTime(2025, 12, 1), reason: 'kış: 1 Aralık–28 Şubat');
        expect(c.excelNotice, contains('başlangıç tarihi 01.12.2025'));
        sigarVeEnUzun('28 Şubat');
      });

      test('Sınırsız controller uzun Excel aralığını değiştirmez', () {
        final c = make(now: DateTime(2026, 6, 10));
        c.setExcelEnd(DateTime(2026, 6, 10));
        c.setExcelStart(DateTime(2025, 1, 1));
        expect((c.excelStart, c.excelEnd), (DateTime(2025, 1, 1), DateTime(2026, 6, 10)));
        expect(c.excelNotice, isNull);
      });
    });

    test('Excel kayıt sınırlı yükleyiciyle üretilir; veri yoksa hata mesajı verir', () async {
      final seen = <int>[];
      final empty = make(now: DateTime(2025, 1, 10), maxRecordsSeen: seen);
      expect(await empty.buildExcel(), isNull);
      expect(empty.excelErrorMessage, contains('veri bulunamadı'));
      expect(seen, [ReportController.kMaxExcelRecords]);

      final c = make(now: DateTime(2025, 1, 10), raw: [olcum(DateTime(2025, 1, 10, 9), 50)]);
      final export = await c.buildExcel();
      expect(export, isNotNull);
      expect(export!.bytes, isNotEmpty);
      expect(c.isExportingExcel, isFalse);
    });
  });

  group('DashboardSettings', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    test('Varsayılanlar: tüm uyarılar açık, birer grafik', () async {
      final s = DashboardSettings();
      await s.load(await SharedPreferences.getInstance());
      for (final k in DashboardSettings.notificationKeys) {
        expect(s.notify(k), isTrue, reason: k);
      }
      expect(s.chartConfigs, hasLength(1));
      expect(s.historyChartConfigs, hasLength(1));
      expect(s.maxLiveWindow, const Duration(hours: 1));
    });

    test('Kaydedilen ayarlar geri yüklenir', () async {
      final prefs = await SharedPreferences.getInstance();
      final s = DashboardSettings()
        ..setNotify('notifyUretimDurdu', false)
        ..addLiveChart()
        ..addHistoryChart()
        ..addHistoryChart();
      await s.save(prefs);

      final loaded = DashboardSettings();
      await loaded.load(prefs);
      expect(loaded.notify('notifyUretimDurdu'), isFalse);
      expect(loaded.notify('notifyPowerDrop'), isTrue);
      expect(loaded.chartConfigs, hasLength(2));
      expect(loaded.historyChartConfigs, hasLength(3));
    });

    test('Bozuk grafik kaydı silinir ve varsayılana dönülür', () async {
      SharedPreferences.setMockInitialValues({'chartConfigs': '{bozuk'});
      final prefs = await SharedPreferences.getInstance();
      final s = DashboardSettings();
      await s.load(prefs);
      expect(s.chartConfigs, hasLength(1));
      expect(prefs.getString('chartConfigs'), isNull);
    });

    test('resetCharts grafikleri varsayılana döndürür', () {
      final s = DashboardSettings()
        ..addLiveChart()
        ..resetCharts();
      expect(s.chartConfigs, hasLength(1));
    });

    test('formatCacheSize boyutu okunur biçimde verir', () async {
      SharedPreferences.setMockInitialValues({'a': 'x' * 2048, 'b': true});
      expect(formatCacheSize(await SharedPreferences.getInstance()), '2.0 KB');
    });
  });

  group('HistoryController', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    test('Seçili günü ve önceki günü yükler, önbelleğe 10 dk ortalamalarını yazar', () async {
      final day = DateTime(2025, 3, 4);
      final asked = <DateTime>[];
      final c = HistoryController(
        panelId: 'p1',
        loadDay: (start, end) async {
          asked.add(start);
          expect(end, DateTime(start.year, start.month, start.day, 23, 59, 59));
          if (start.day == 3) return DayLoad([olcum(DateTime(2025, 3, 3, 11), 50)]);
          return DayLoad(
            [olcum(DateTime(2025, 3, 4, 12, 3), 100), olcum(DateTime(2025, 3, 4, 12, 1), 90), {'zaman_damgasi': null}],
            truncated: true,
          );
        },
      );
      final prefs = await SharedPreferences.getInstance();
      await c.load(day, cache: prefs);

      expect(asked, containsAll([DateTime(2025, 3, 4), DateTime(2025, 3, 3)]));
      expect(c.isLoading, isFalse);
      expect(c.errorMessage, isNull);
      expect(c.truncated, isTrue);
      expect(c.dayData, hasLength(2));
      expect(c.dayData.first.time, DateTime(2025, 3, 4, 12, 1)); // sıralı
      expect(c.previousDayData, hasLength(1));

      final restored = HistoryController(panelId: 'p1', loadDay: (_, _) async => const DayLoad([]), initialDate: day)
        ..restoreFromCache(prefs);
      expect(restored.dayData, hasLength(1)); // 12:00-12:10 dilimi tek ortalama
      expect(restored.fromCache, isTrue);
    });

    test('Önceki gün yüklenemezse seçili gün yine gösterilir', () async {
      final c = HistoryController(
        panelId: 'p1',
        loadDay: (start, _) async {
          if (start.day == 3) throw Exception('ağ');
          return DayLoad([olcum(DateTime(2025, 3, 4, 12), 1)]);
        },
      );
      await c.load(DateTime(2025, 3, 4));
      expect(c.errorMessage, isNull);
      expect(c.dayData, hasLength(1));
      expect(c.previousDayData, isEmpty);
    });

    test('Index hatası anlaşılır mesaja çevrilir', () async {
      final c = HistoryController(
        panelId: 'p1',
        loadDay: (_, _) async => throw Exception('FAILED_PRECONDITION: index'),
      );
      await c.load(DateTime(2025, 3, 4));
      expect(c.errorMessage, contains('index'));
      expect(c.isLoading, isFalse);
    });

    test('Yükleme sürerken başka gün seçilirse eski sonuç atılır', () async {
      final c = HistoryController(
        panelId: 'p1',
        loadDay: (start, _) async {
          if (start.day == 1) await Future<void>.delayed(const Duration(milliseconds: 20));
          return DayLoad([olcum(start.add(const Duration(hours: 10)), start.day.toDouble())]);
        },
      );
      final slow = c.load(DateTime(2025, 3, 1));
      await c.load(DateTime(2025, 3, 2));
      await slow;
      expect(c.selectedDate, DateTime(2025, 3, 2));
      expect(c.dayData.single.guc, 2.0);
    });
  });
}
