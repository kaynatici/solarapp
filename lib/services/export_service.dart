import 'package:excel/excel.dart' hide Border;
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:solar_app/models/report_constants.dart';
import 'package:solar_app/models/solar_data.dart';
import '../utils/unit_format.dart';
import 'package:solar_app/services/solar_repository.dart';

/// Excel ve PDF dışa aktarma iş mantığını yöneten saf servis sınıfı.
/// UI bağımlılığı (BuildContext, setState, ScaffoldMessenger vb.) içermez.
class ExportService {
  /// Excel satır enerji hesabı.
  /// - Öncelik: `currentData['enerji_kwh']` varsa doğrudan o kullanılır.
  /// - Yoksa bir sonraki kayıtla (`nextData`) arasındaki süre dakika cinsinden hesaplanır.
  /// - Süre 0 < diffMins <= kMeasurementIntervalMinutes * kGapThresholdMultiplier (25 dk) aralığında ise bu süre kullanılır.
  /// - Gece boşluğu veya kesinti (> 25 dk) ya da tek kayıt (nextData == null) durumunda varsayılan kMeasurementIntervalMinutes (10 dk) kullanılır.
  static double calculateRowEnergyKwh({
    required Map<String, dynamic> currentData,
    Map<String, dynamic>? nextData,
  }) {
    if (currentData['enerji_kwh'] != null) {
      return (currentData['enerji_kwh'] as num).toDouble();
    }

    final dt = parseZdToDateTime(currentData['zaman_damgasi']);
    if (dt == null) return 0.0;

    final akim = (currentData['akim'] ?? 0).toDouble();
    final gerilim = (currentData['gerilim'] ?? 0).toDouble();
    final guc = (currentData['uretim'] ?? currentData['guc'] ?? (akim * gerilim)).toDouble();

    double durationMin = kMeasurementIntervalMinutes.toDouble();
    if (nextData != null) {
      final nextDt = parseZdToDateTime(nextData['zaman_damgasi']);
      if (nextDt != null) {
        final diffMins = nextDt.difference(dt).inSeconds / 60.0;
        if (diffMins > 0 && diffMins <= kMeasurementIntervalMinutes * kGapThresholdMultiplier) {
          durationMin = diffMins;
        }
      }
    }
    return SolarRepository.calculateSingleRecordEnergyKwh(guc, durationMin);
  }

  /// Verilen kayıt listesinden Excel çalışma kitabı üretir.
  static Excel buildExcelDocument(List<Map<String, dynamic>> records) {
    int skippedCount = 0;
    final List<Map<String, dynamic>> validRecords = [];
    final List<DateTime> validDts = [];

    for (final r in records) {
      final dt = parseZdToDateTime(r['zaman_damgasi']);
      if (dt != null) {
        validRecords.add(r);
        validDts.add(dt);
      } else {
        skippedCount++;
      }
    }

    if (skippedCount > 0) {
      debugPrint('ExportService.buildExcelDocument: $skippedCount geçersiz kayıt atlandı.');
    }

    var excel = Excel.createExcel();
    Sheet sheetObject = excel['Solar_Veriler'];
    excel.delete('Sheet1');

    // Header
    List<String> headers = [
      'Tarih', 'Saat', 'Ortam Sıcaklığı', 'Ortam Nemi', 'Panel Sıcaklığı', 
      'Panel Akımı (A)', 'Panel Gerilimi (V)', 'Işınım (W/m²)', 'Güç (W)', 'Enerji (kWh)'
    ];
    sheetObject.appendRow(headers.map((e) => TextCellValue(e)).toList());

    for (int i = 0; i < validRecords.length; i++) {
      final data = validRecords[i];
      final dt = validDts[i];
      double akim = (data['akim'] ?? 0).toDouble();
      double gerilim = (data['gerilim'] ?? 0).toDouble();
      double guc = (data['uretim'] ?? data['guc'] ?? (akim * gerilim)).toDouble();

      final nextData = (i + 1 < validRecords.length) ? validRecords[i + 1] : null;
      double enerji = calculateRowEnergyKwh(currentData: data, nextData: nextData);

      // Veri göndermeyen sensörün hücresi boş bırakılır (0 yazılmaz)
      final olcum = SolarData.fromJsonOrNull(data);
      CellValue? optional(double? v) => v == null ? null : DoubleCellValue(v);

      sheetObject.appendRow([
        TextCellValue(_formatDateOnly(dt)),
        TextCellValue(_formatTimeOnly(dt)),
        optional(olcum?.ortamSicaklik),
        optional(olcum?.ortamNem),
        optional(olcum?.panelSicaklik),
        DoubleCellValue(akim),
        DoubleCellValue(gerilim),
        optional(olcum?.isinim),
        DoubleCellValue(guc),
        DoubleCellValue(enerji),
      ]);
    }
    return excel;
  }

  /// Verilen kayıt listesinden Excel dosya baytlarını üretir.
  static List<int>? generateExcelBytes(List<Map<String, dynamic>> records) {
    final excel = buildExcelDocument(records);
    return excel.save();
  }

  /// PDF raporu için geçerli A4 sayfa baytlarını üretir.
  /// Türkçe karakterlerin düzgün görünmesi için Noto Sans fontlarını kullanır.
  static Future<Uint8List> generatePdfBytes({
    required String reportType,
    required String periodRange,
    required double avgPower,
    required double totalEnergy,
    required double totalIncome,
    required bool reportLimitReached,
    DateTime? now,
    pw.Font? font,
    pw.Font? boldFont,
  }) async {
    final pdf = pw.Document();

    final regularFont = font ?? pw.Font.ttf(await rootBundle.load('assets/fonts/NotoSans-Regular.ttf'));
    final bFont = boldFont ?? pw.Font.ttf(await rootBundle.load('assets/fonts/NotoSans-Bold.ttf'));

    const String titleText = 'Güneş Enerjisi Üretim Raporu';
    final reportNow = now ?? DateTime.now();

    pdf.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        build: (pw.Context context) {
          return pw.Padding(
            padding: const pw.EdgeInsets.all(32),
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Text(titleText, style: pw.TextStyle(font: bFont, fontSize: 24, color: PdfColors.teal700)),
                pw.SizedBox(height: 10),
                pw.Divider(color: PdfColors.teal),
                pw.SizedBox(height: 20),
                pw.Row(
                  mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                  children: [
                    pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.start,
                      children: [
                        pw.Text('Rapor Tipi:', style: pw.TextStyle(font: bFont)),
                        pw.Text(reportType, style: pw.TextStyle(font: regularFont)),
                      ],
                    ),
                    pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.start,
                      children: [
                        pw.Text('Dönem:', style: pw.TextStyle(font: bFont)),
                        pw.Text(periodRange, style: pw.TextStyle(font: regularFont)),
                      ],
                    ),
                  ],
                ),
                pw.SizedBox(height: 40),
                pw.Container(
                  padding: const pw.EdgeInsets.all(20),
                  decoration: const pw.BoxDecoration(
                    color: PdfColors.teal50,
                    borderRadius: pw.BorderRadius.all(pw.Radius.circular(10)),
                  ),
                  child: pw.Column(
                    children: [
                      _pdfRow('Ortalama Güç:', powerDisplay(avgPower).toString(), regularFont, bFont),
                      pw.SizedBox(height: 10),
                      _pdfRow('Toplam Enerji Üretimi:', energyDisplay(totalEnergy).toString(), regularFont, bFont),
                      pw.SizedBox(height: 10),
                      _pdfRow('Tahmini Toplam Gelir:', '${totalIncome.toStringAsFixed(2)} TL', regularFont, bFont),
                    ],
                  ),
                ),
                if (reportLimitReached) ...[
                  pw.SizedBox(height: 12),
                  pw.Text('Uyarı: Veri sınırına ulaşıldı ($kMaxReportRecords kayıt), sonuçlar eksik olabilir.',
                      style: pw.TextStyle(font: regularFont, fontSize: 10, color: PdfColors.orange800)),
                ],
                pw.Spacer(),
                pw.Divider(),
                pw.Row(
                  mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                  children: [
                    pw.Text('Oluşturulma Tarihi: ${_formatDateOnly(reportNow)}', style: pw.TextStyle(font: regularFont, fontSize: 10, color: PdfColors.grey700)),
                    pw.Text('Solar Takip Dashboard', style: pw.TextStyle(font: regularFont, fontSize: 10, color: PdfColors.grey700)),
                  ],
                ),
              ],
            ),
          );
        },
      ),
    );

    return pdf.save();
  }

  /// Dosya adlarındaki Türkçe karakterleri ASCII eşdeğerlerine dönüştürür.
  static String toPdfSafeString(String text) {
    return text
        .replaceAll('ı', 'i')
        .replaceAll('İ', 'I')
        .replaceAll('ş', 's')
        .replaceAll('Ş', 'S')
        .replaceAll('ğ', 'g')
        .replaceAll('Ğ', 'G')
        .replaceAll('ü', 'u')
        .replaceAll('Ü', 'U')
        .replaceAll('ö', 'o')
        .replaceAll('Ö', 'O')
        .replaceAll('ç', 'c')
        .replaceAll('Ç', 'C');
  }

  static pw.Widget _pdfRow(String label, String value, pw.Font font, pw.Font boldFont) {
    return pw.Row(
      mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
      children: [
        pw.Text(label, style: pw.TextStyle(font: font, fontSize: 14)),
        pw.Text(value, style: pw.TextStyle(font: boldFont, fontSize: 16, color: PdfColors.teal900)),
      ],
    );
  }

  static String _formatDateOnly(DateTime date) {
    final day = date.day.toString().padLeft(2, '0');
    final month = date.month.toString().padLeft(2, '0');
    final year = date.year.toString();
    return '$day.$month.$year';
  }

  static String _formatTimeOnly(DateTime time) {
    final hour = time.hour.toString().padLeft(2, '0');
    final minute = time.minute.toString().padLeft(2, '0');
    return '$hour:$minute';
  }
}
