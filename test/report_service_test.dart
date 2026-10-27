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

  group('ReportService isPeriodInFuture Kronolojik Gelecek Dönem Testleri', () {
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

    test('Aylık Sınır: Ay sonu ve ay başı geçişleri', () {
      final endOfOct = DateTime(2026, 10, 31, 23, 59, 59);
      final startOfNov = DateTime(2026, 11, 1, 0, 0, 0);

      // 31 Ekim 23:59:59'da Ekim mevcut, Kasım gelecektir
      expect(
        ReportService.isPeriodInFuture(
          reportType: ReportType.aylik,
          year: 2026,
          month: 10,
          now: endOfOct,
        ),
        isFalse,
      );
      expect(
        ReportService.isPeriodInFuture(
          reportType: ReportType.aylik,
          year: 2026,
          month: 11,
          now: endOfOct,
        ),
        isTrue,
      );

      // 1 Kasım 00:00:00'da Kasım başlamıştır (gelecek değildir)
      expect(
        ReportService.isPeriodInFuture(
          reportType: ReportType.aylik,
          year: 2026,
          month: 11,
          now: startOfNov,
        ),
        isFalse,
      );
      expect(
        ReportService.isPeriodInFuture(
          reportType: ReportType.aylik,
          year: 2026,
          month: 12,
          now: startOfNov,
        ),
        isTrue,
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

      expect(
        ReportService.isPeriodInFuture(
          reportType: ReportType.yillik,
          year: 2025,
          now: october2026,
        ),
        isFalse,
      );
    });

    test('Yıllık Sınır: 31 Aralık ve 1 Ocak geçişi', () {
      final endOfYear = DateTime(2026, 12, 31, 23, 59, 59);
      final startOfYear = DateTime(2027, 1, 1, 0, 0, 0);

      // 31 Aralık 23:59:59'da 2026 geçerli, 2027 gelecektir
      expect(
        ReportService.isPeriodInFuture(
          reportType: ReportType.yillik,
          year: 2026,
          now: endOfYear,
        ),
        isFalse,
      );
      expect(
        ReportService.isPeriodInFuture(
          reportType: ReportType.yillik,
          year: 2027,
          now: endOfYear,
        ),
        isTrue,
      );

      // 1 Ocak 00:00:00'da 2027 başlamıştır (gelecek değildir)
      expect(
        ReportService.isPeriodInFuture(
          reportType: ReportType.yillik,
          year: 2027,
          now: startOfYear,
        ),
        isFalse,
      );
      expect(
        ReportService.isPeriodInFuture(
          reportType: ReportType.yillik,
          year: 2028,
          now: startOfYear,
        ),
        isTrue,
      );
    });

    test('Aralık ayında aynı yılın İlkbahar/Yaz/Sonbahar raporları artık ENGELLENMEZ', () {
      final DateTime december2026 = DateTime(2026, 12, 10);

      // Kış 2026 (2025-12-01 - 2026-02-28): Geçmiş, engellenmez
      expect(
        ReportService.isPeriodInFuture(
          reportType: ReportType.mevsimlik,
          year: 2026,
          season: SeasonType.kis,
          now: december2026,
        ),
        isFalse,
      );

      // DÜZELTİLDİ: Aralık 2026'da aynı yılın İlkbahar'ı (Mart-Mayıs 2026) geçmiş dönemdir, engellenmez!
      expect(
        ReportService.isPeriodInFuture(
          reportType: ReportType.mevsimlik,
          year: 2026,
          season: SeasonType.ilkbahar,
          now: december2026,
        ),
        isFalse,
      );

      // DÜZELTİLDİ: Aralık 2026'da aynı yılın Yaz'ı (Haziran-Ağustos 2026) geçmiş dönemdir, engellenmez!
      expect(
        ReportService.isPeriodInFuture(
          reportType: ReportType.mevsimlik,
          year: 2026,
          season: SeasonType.yaz,
          now: december2026,
        ),
        isFalse,
      );

      // DÜZELTİLDİ: Aralık 2026'da aynı yılın Sonbahar'ı (Eylül-Kasım 2026) geçmiş dönemdir, engellenmez!
      expect(
        ReportService.isPeriodInFuture(
          reportType: ReportType.mevsimlik,
          year: 2026,
          season: SeasonType.sonbahar,
          now: december2026,
        ),
        isFalse,
      );

      // Kış 2027 (2026-12-01 - 2027-02-28): 10 Aralık'ta başlamıştır, engellenmez!
      expect(
        ReportService.isPeriodInFuture(
          reportType: ReportType.mevsimlik,
          year: 2027,
          season: SeasonType.kis,
          now: december2026,
        ),
        isFalse,
      );

      // İlkbahar 2027 (2027-03-01): Gelecektir, engellenir
      expect(
        ReportService.isPeriodInFuture(
          reportType: ReportType.mevsimlik,
          year: 2027,
          season: SeasonType.ilkbahar,
          now: december2026,
        ),
        isTrue,
      );
    });

    test('Ocak / Şubat / Mart sınırları: Kış -> İlkbahar geçişi ve Mart 1 kontrolü', () {
      final midJan = DateTime(2026, 1, 15);
      final endOfFeb = DateTime(2026, 2, 28, 23, 59, 59);
      final startOfMarch = DateTime(2026, 3, 1, 0, 0, 0);

      // 15 Ocak'ta Kış 2026 aktiftir; İlkbahar 2026 gelecektir
      expect(
        ReportService.isPeriodInFuture(
          reportType: ReportType.mevsimlik,
          year: 2026,
          season: SeasonType.kis,
          now: midJan,
        ),
        isFalse,
      );
      expect(
        ReportService.isPeriodInFuture(
          reportType: ReportType.mevsimlik,
          year: 2026,
          season: SeasonType.ilkbahar,
          now: midJan,
        ),
        isTrue,
      );

      // 28 Şubat 23:59:59'da Kış 2026 son anındadır; İlkbahar 2026 (1 Mart) henüz gelecektir
      expect(
        ReportService.isPeriodInFuture(
          reportType: ReportType.mevsimlik,
          year: 2026,
          season: SeasonType.kis,
          now: endOfFeb,
        ),
        isFalse,
      );
      expect(
        ReportService.isPeriodInFuture(
          reportType: ReportType.mevsimlik,
          year: 2026,
          season: SeasonType.ilkbahar,
          now: endOfFeb,
        ),
        isTrue,
      );

      // 1 Mart 00:00:00'da İlkbahar 2026 başlamıştır (gelecek değildir); Yaz 2026 gelecektir
      expect(
        ReportService.isPeriodInFuture(
          reportType: ReportType.mevsimlik,
          year: 2026,
          season: SeasonType.ilkbahar,
          now: startOfMarch,
        ),
        isFalse,
      );
      expect(
        ReportService.isPeriodInFuture(
          reportType: ReportType.mevsimlik,
          year: 2026,
          season: SeasonType.yaz,
          now: startOfMarch,
        ),
        isTrue,
      );
    });
  });
}
