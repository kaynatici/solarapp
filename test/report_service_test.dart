import 'package:flutter_test/flutter_test.dart';
import 'package:solar_app/models/report_constants.dart';
import 'package:solar_app/services/report_service.dart';

void main() {
  group('ReportService Date Range Tests', () {
    test('Aylık rapor: 31 çeken ay için doğru başlangıç ve bitiş üretir (Mart)', () {
      final range = ReportService.calculateDateRange(
        reportType: ReportType.aylik,
        year: 2026,
        month: 3,
      );

      expect(range.start, DateTime(2026, 3, 1));
      expect(range.end, DateTime(2026, 3, 31, 23, 59, 59));
    });

    test('Aylık rapor: 30 çeken ay için doğru başlangıç ve bitiş üretir (Nisan)', () {
      final range = ReportService.calculateDateRange(
        reportType: ReportType.aylik,
        year: 2026,
        month: 4,
      );

      expect(range.start, DateTime(2026, 4, 1));
      expect(range.end, DateTime(2026, 4, 30, 23, 59, 59));
    });

    test('Aylık rapor: Normal yılda Şubat 28 çeker (2025/2026)', () {
      final range2026 = ReportService.calculateDateRange(
        reportType: ReportType.aylik,
        year: 2026,
        month: 2,
      );

      expect(range2026.start, DateTime(2026, 2, 1));
      expect(range2026.end, DateTime(2026, 2, 28, 23, 59, 59));
    });

    test('Aylık rapor: Artık yılda Şubat 29 çeker (2024)', () {
      final range2024 = ReportService.calculateDateRange(
        reportType: ReportType.aylik,
        year: 2024,
        month: 2,
      );

      expect(range2024.start, DateTime(2024, 2, 1));
      expect(range2024.end, DateTime(2024, 2, 29, 23, 59, 59));
    });

    test('Yıllık rapor: 1 Ocak 00:00 - 31 Aralık 23:59:59 üretir', () {
      final range = ReportService.calculateDateRange(
        reportType: ReportType.yillik,
        year: 2025,
      );

      expect(range.start, DateTime(2025, 1, 1));
      expect(range.end, DateTime(2025, 12, 31, 23, 59, 59));
    });

    test('Mevsimlik rapor: İlkbahar (Mart 1 - Mayıs 31)', () {
      final range = ReportService.calculateDateRange(
        reportType: ReportType.mevsimlik,
        year: 2026,
        season: SeasonType.ilkbahar,
      );

      expect(range.start, DateTime(2026, 3, 1));
      expect(range.end, DateTime(2026, 5, 31, 23, 59, 59));
    });

    test('Mevsimlik rapor: Yaz (Haziran 1 - Ağustos 31)', () {
      final range = ReportService.calculateDateRange(
        reportType: ReportType.mevsimlik,
        year: 2026,
        season: SeasonType.yaz,
      );

      expect(range.start, DateTime(2026, 6, 1));
      expect(range.end, DateTime(2026, 8, 31, 23, 59, 59));
    });

    test('Mevsimlik rapor: Sonbahar (Eylül 1 - Kasım 30)', () {
      final range = ReportService.calculateDateRange(
        reportType: ReportType.mevsimlik,
        year: 2026,
        season: SeasonType.sonbahar,
      );

      expect(range.start, DateTime(2026, 9, 1));
      expect(range.end, DateTime(2026, 11, 30, 23, 59, 59));
    });

    test('Mevsimlik rapor: Kış normal yılda (1 Aralık Y-1 ile 28 Şubat Y)', () {
      final range = ReportService.calculateDateRange(
        reportType: ReportType.mevsimlik,
        year: 2026,
        season: SeasonType.kis,
      );

      expect(range.start, DateTime(2025, 12, 1));
      expect(range.end, DateTime(2026, 2, 28, 23, 59, 59));
    });

    test('Mevsimlik rapor: Kış artık yılda (1 Aralık Y-1 ile 29 Şubat Y)', () {
      final range = ReportService.calculateDateRange(
        reportType: ReportType.mevsimlik,
        year: 2024,
        season: SeasonType.kis,
      );

      expect(range.start, DateTime(2023, 12, 1));
      expect(range.end, DateTime(2024, 2, 29, 23, 59, 59));
    });
  });

  group('ReportService isPeriodInFuture Mevcut Davranış Testleri', () {
    final DateTime october2026 = DateTime(2026, 10, 15);

    test('Aylık: Gelecek yıl veya aynı yıl gelecek ay future sayılır', () {
      expect(
        ReportService.isPeriodInFuture(
          reportType: ReportType.aylik,
          year: 2027,
          month: 1,
          now: october2026,
        ),
        isTrue,
      );

      expect(
        ReportService.isPeriodInFuture(
          reportType: ReportType.aylik,
          year: 2026,
          month: 11,
          now: october2026,
        ),
        isTrue,
      );

      expect(
        ReportService.isPeriodInFuture(
          reportType: ReportType.aylik,
          year: 2026,
          month: 10,
          now: october2026,
        ),
        isFalse,
      );

      expect(
        ReportService.isPeriodInFuture(
          reportType: ReportType.aylik,
          year: 2026,
          month: 5,
          now: october2026,
        ),
        isFalse,
      );
    });

    test('Yıllık: Gelecek yıl future, mevcut ve geçmiş yıl future değil', () {
      expect(
        ReportService.isPeriodInFuture(
          reportType: ReportType.yillik,
          year: 2027,
          now: october2026,
        ),
        isTrue,
      );

      expect(
        ReportService.isPeriodInFuture(
          reportType: ReportType.yillik,
          year: 2026,
          now: october2026,
        ),
        isFalse,
      );
    });

    test('Mevsimlik (Ekim ayında): Kış/İlkbahar/Yaz/Sonbahar geçmiş/mevcuttur', () {
      // Ekim'de mevcut mevsim Sonbahar (index 3)
      expect(
        ReportService.isPeriodInFuture(
          reportType: ReportType.mevsimlik,
          year: 2026,
          season: SeasonType.kis,
          now: october2026,
        ),
        isFalse,
      );

      expect(
        ReportService.isPeriodInFuture(
          reportType: ReportType.mevsimlik,
          year: 2026,
          season: SeasonType.sonbahar,
          now: october2026,
        ),
        isFalse,
      );
    });

    test('Mevsimlik (Aralık ayında mevcut tuhaflık): Kış index 0 olduğu için geçmiş mevsimler gelecek sayılır', () {
      final DateTime december2026 = DateTime(2026, 12, 10);
      // Aralık ayında getCurrentSeason 'Kış' (index 0) döner.
      expect(ReportService.getCurrentSeason(december2026), SeasonType.kis);

      // Kış (index 0) > Kış (index 0) -> false
      expect(
        ReportService.isPeriodInFuture(
          reportType: ReportType.mevsimlik,
          year: 2026,
          season: SeasonType.kis,
          now: december2026,
        ),
        isFalse,
      );

      // MEVCUT DAVRANIŞ / TUHAFLIK:
      // Aralık 2026'da aynı yılın İlkbahar (index 1), Yaz (index 2) veya Sonbahar (index 3)
      // mevsimleri geçmiş olmasına rağmen index > 0 şartı nedeniyle 'isFuture = true' kabul edilir!
      expect(
        ReportService.isPeriodInFuture(
          reportType: ReportType.mevsimlik,
          year: 2026,
          season: SeasonType.ilkbahar,
          now: december2026,
        ),
        isTrue,
      );

      expect(
        ReportService.isPeriodInFuture(
          reportType: ReportType.mevsimlik,
          year: 2026,
          season: SeasonType.yaz,
          now: december2026,
        ),
        isTrue,
      );

      expect(
        ReportService.isPeriodInFuture(
          reportType: ReportType.mevsimlik,
          year: 2026,
          season: SeasonType.sonbahar,
          now: december2026,
        ),
        isTrue,
      );
    });
  });
}
