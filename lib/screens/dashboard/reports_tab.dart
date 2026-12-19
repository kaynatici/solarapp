import 'package:flutter/material.dart';

import '../../models/report_constants.dart';
import '../../services/report_service.dart';
import '../../widgets/big_stat_card.dart';
import '../../widgets/fade_slide.dart';
import '../../utils/unit_format.dart';
import '../../widgets/scale_button.dart';

String formatDateOnly(DateTime date) {
  final day = date.day.toString().padLeft(2, '0');
  final month = date.month.toString().padLeft(2, '0');
  final year = date.year.toString();
  return '$day.$month.$year';
}

class ReportsTab extends StatelessWidget {
  final String selectedReportType;
  final int reportYear;
  final int reportMonth;
  final String selectedSeason;
  final double totalPowerReport;
  final double totalEnergyReport;
  final double totalIncomeReport;
  final bool isCalculatingReport;
  final String? reportErrorMessage;
  final bool reportHasData;
  final bool reportLimitReached;
  final DateTime excelStartDate;
  final DateTime excelEndDate;
  final bool isExportingExcel;
  final String? excelErrorMessage;

  /// Hata değil, bilgilendirme (ör. aralık izleyici sınırına çekildi).
  final String? excelNotice;
  final DateTime? now;

  /// Rapor dönemi en fazla kaç ay olabilir (izleyici); null ise sınırsız.
  /// Sınırı aşan türler seçilemez ve nedeni açıklanır.
  final int? maxReportMonths;

  final ValueChanged<String> onReportTypeChanged;
  final ValueChanged<String> onYearChanged;
  final ValueChanged<String> onMonthChanged;
  final ValueChanged<String> onSeasonChanged;
  final VoidCallback onCalculate;
  final VoidCallback onDownloadPdf;
  final VoidCallback onExportExcel;
  final VoidCallback onPickExcelStartDate;
  final VoidCallback onPickExcelEndDate;

  static const List<String> months = kMonths;

  const ReportsTab({
    super.key,
    required this.selectedReportType,
    required this.reportYear,
    required this.reportMonth,
    required this.selectedSeason,
    required this.totalPowerReport,
    required this.totalEnergyReport,
    required this.totalIncomeReport,
    required this.isCalculatingReport,
    required this.reportErrorMessage,
    required this.reportHasData,
    required this.reportLimitReached,
    required this.excelStartDate,
    required this.excelEndDate,
    required this.isExportingExcel,
    required this.excelErrorMessage,
    this.excelNotice,
    this.now,
    this.maxReportMonths,
    required this.onReportTypeChanged,
    required this.onYearChanged,
    required this.onMonthChanged,
    required this.onSeasonChanged,
    required this.onCalculate,
    required this.onDownloadPdf,
    required this.onExportExcel,
    required this.onPickExcelStartDate,
    required this.onPickExcelEndDate,
  });

  @override
  Widget build(BuildContext context) {
    final bool isDark = Theme.of(context).brightness == Brightness.dark;
    const Color kPrimary = Color(0xFF00897B);
    final Color kTextDark = isDark ? const Color(0xFFE0E0E0) : const Color(0xFF263238);
    final DateTime effectiveNow = now ?? DateTime.now();
    final List<String> allowedTypes = ReportType.allowed(maxReportMonths);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: Theme.of(context).cardColor,
            borderRadius: BorderRadius.circular(24),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: isDark ? 0.2 : 0.03),
                blurRadius: 15,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Rapor Kapsamı Seçin',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: kTextDark),
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 10,
                children: ReportType.values.map((type) {
                  bool isSelected = selectedReportType == type;
                  final bool enabled = allowedTypes.contains(type);
                  return ChoiceChip(
                    label: Text(type),
                    selected: isSelected,
                    onSelected: enabled ? (_) => onReportTypeChanged(type) : null,
                    selectedColor: kPrimary,
                    labelStyle: TextStyle(
                      color: isSelected ? Colors.white : (enabled ? kTextDark : Colors.grey),
                    ),
                    backgroundColor: isDark ? const Color(0xFF2C2C2C) : Colors.white,
                    side: BorderSide(color: isSelected ? kPrimary : (isDark ? Colors.grey.shade800 : Colors.grey.shade300)),
                  );
                }).toList(),
              ),
              if (allowedTypes.length < ReportType.values.length) ...[
                const SizedBox(height: 12),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(Icons.info_outline, size: 18, color: Colors.grey),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'İzleyiciler en fazla $maxReportMonths aylık rapor hesaplayabilir '
                        '(${allowedTypes.join(' veya ')}). Daha uzun raporlar için panel '
                        'sahibinden yönetici yetkisi isteyebilirsiniz.',
                        style: const TextStyle(fontSize: 13, color: Colors.grey),
                      ),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: 20),
              Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  if (selectedReportType == ReportType.aylik) ...[
                    SizedBox(
                      width: MediaQuery.of(context).size.width > 400 ? 160 : double.infinity,
                      child: _buildReportDropdown(
                        context: context,
                        label: 'Ay',
                        value: months[reportMonth - 1],
                        options: reportYear == effectiveNow.year 
                            ? months.sublist(0, effectiveNow.month) 
                            : months,
                        onChanged: (val) {
                          if (val != null) {
                            onMonthChanged(val);
                          }
                        },
                      ),
                    ),
                  ],
                  if (selectedReportType == ReportType.mevsimlik) ...[
                    SizedBox(
                      width: MediaQuery.of(context).size.width > 400 ? 160 : double.infinity,
                      child: _buildReportDropdown(
                        context: context,
                        label: 'Mevsim',
                        value: selectedSeason,
                        options: ReportService.availableSeasons(reportYear, effectiveNow),
                        onChanged: (val) {
                          if (val != null) {
                            onSeasonChanged(val);
                          }
                        },
                      ),
                    ),
                  ],
                  SizedBox(
                    width: MediaQuery.of(context).size.width > 400 ? 120 : double.infinity,
                    child: _buildReportDropdown(
                      context: context,
                      label: 'Yıl',
                      value: reportYear.toString(),
                      options: ReportService.availableYears(selectedReportType, effectiveNow)
                          .map((y) => y.toString())
                          .toList(),
                      onChanged: (val) {
                        if (val != null) {
                          onYearChanged(val);
                        }
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 24),
              ScaleButton(
                onTap: isCalculatingReport ? null : onCalculate,
                child: SizedBox(
                  width: double.infinity,
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    decoration: BoxDecoration(
                      color: isCalculatingReport ? Colors.grey : kPrimary,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    alignment: Alignment.center,
                    child: isCalculatingReport
                        ? const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                        : const Text(
                            'Raporu Hesapla',
                            style: TextStyle(fontWeight: FontWeight.bold, color: Colors.white),
                          ),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 28),
        if (reportErrorMessage != null)
          Center(child: Text(reportErrorMessage!, style: const TextStyle(color: Colors.red))),
        
        if (!reportHasData)
          Padding(
            padding: const EdgeInsets.only(top: 24, bottom: 8),
            child: Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: isDark ? Colors.orange.withValues(alpha: 0.15) : const Color(0xFFFFF3E0),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: Colors.orange.withValues(alpha: 0.3)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.info_outline, color: Colors.orange),
                  const SizedBox(width: 12),
                  Text(
                    'Bu dönem için veri bulunamadı.',
                    style: TextStyle(fontWeight: FontWeight.bold, color: isDark ? Colors.orange[300] : const Color(0xFFE65100)),
                  ),
                ],
              ),
            ),
          ),
        
        if (totalEnergyReport > 0 || totalPowerReport > 0) ...[
          if (reportLimitReached)
            Padding(
              padding: const EdgeInsets.only(bottom: 20),
              child: Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: isDark ? const Color(0xFF3E2723) : const Color(0xFFFFF3E0),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: Colors.orange.shade400, width: 1.5),
                ),
                child: Row(
                  children: [
                    Icon(Icons.warning_amber_rounded, color: Colors.orange.shade800, size: 28),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Veri Sınırına Ulaşıldı',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 15,
                              color: isDark ? Colors.orange.shade200 : Colors.orange.shade900,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Maksimum $kMaxReportRecords kayıt güvenlik sınırına ulaşıldı. Sonuçlar eksik olabilir.',
                            style: TextStyle(
                              fontSize: 13,
                              color: isDark ? Colors.orange.shade300 : const Color(0xFFE65100),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          if (MediaQuery.of(context).size.width > 850)
            Row(
              children: [
                Expanded(
                  child: FadeSlide(
                    delay: const Duration(milliseconds: 100),
                    child: BigStatCard(
                      label: 'ORTALAMA GÜÇ',
                      numericValue: powerDisplay(totalPowerReport).value,
                      unit: powerDisplay(totalPowerReport).unit,
                      icon: Icons.bolt_rounded,
                      color: kPrimary,
                      decimalPlaces: powerDisplay(totalPowerReport).decimals,
                    ),
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: FadeSlide(
                    delay: const Duration(milliseconds: 200),
                    child: BigStatCard(
                      label: 'TOPLAM ENERJİ',
                      numericValue: energyDisplay(totalEnergyReport).value,
                      unit: energyDisplay(totalEnergyReport).unit,
                      icon: Icons.bolt_rounded,
                      color: kPrimary,
                      decimalPlaces: energyDisplay(totalEnergyReport).decimals,
                    ),
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: FadeSlide(
                    delay: const Duration(milliseconds: 300),
                    child: BigStatCard(
                      label: 'TAHMİNİ GELİR',
                      numericValue: totalIncomeReport,
                      unit: 'TL',
                      icon: Icons.payments_rounded,
                      color: Colors.orange.shade700,
                      decimalPlaces: 2,
                    ),
                  ),
                ),
              ],
            )
          else
            Column(
              children: [
                FadeSlide(
                  delay: const Duration(milliseconds: 100),
                  child: BigStatCard(
                    label: 'ORTALAMA GÜÇ',
                    numericValue: powerDisplay(totalPowerReport).value,
                    unit: powerDisplay(totalPowerReport).unit,
                    icon: Icons.bolt_rounded,
                    color: kPrimary,
                    decimalPlaces: powerDisplay(totalPowerReport).decimals,
                  ),
                ),
                const SizedBox(height: 16),
                FadeSlide(
                  delay: const Duration(milliseconds: 200),
                  child: BigStatCard(
                    label: 'TOPLAM ENERJİ',
                    numericValue: energyDisplay(totalEnergyReport).value,
                    unit: energyDisplay(totalEnergyReport).unit,
                    icon: Icons.bolt_rounded,
                    color: kPrimary,
                    decimalPlaces: energyDisplay(totalEnergyReport).decimals,
                  ),
                ),
                const SizedBox(height: 16),
                FadeSlide(
                  delay: const Duration(milliseconds: 300),
                  child: BigStatCard(
                    label: 'TAHMİNİ GELİR',
                    numericValue: totalIncomeReport,
                    unit: 'TL',
                    icon: Icons.payments_rounded,
                    color: Colors.orange.shade700,
                    decimalPlaces: 2,
                  ),
                ),
              ],
            ),
          const SizedBox(height: 28),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: onDownloadPdf,
              icon: const Icon(Icons.picture_as_pdf),
              label: const Text('PDF Olarak İndir'),
              style: OutlinedButton.styleFrom(
                foregroundColor: kPrimary,
                side: const BorderSide(color: kPrimary),
                padding: const EdgeInsets.symmetric(vertical: 16),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              ),
            ),
          ),
        ],
        const SizedBox(height: 28),
        _excelExportCard(context),
      ],
    );
  }

  Widget _excelExportCard(BuildContext context) {
    final bool isDark = Theme.of(context).brightness == Brightness.dark;
    const Color kPrimary = Color(0xFF00897B);
    final Color kTextDark = isDark ? const Color(0xFFE0E0E0) : const Color(0xFF263238);

    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: Theme.of(context).cardColor,
        borderRadius: BorderRadius.circular(24),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.2 : 0.03),
            blurRadius: 15,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.table_chart_rounded, color: kPrimary, size: 24),
              const SizedBox(width: 12),
              Text(
                'Excel Dışa Aktar',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18, color: kTextDark),
              ),
            ],
          ),
          const SizedBox(height: 20),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Başlangıç', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.grey)),
                    const SizedBox(height: 8),
                    InkWell(
                      onTap: onPickExcelStartDate,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                        decoration: BoxDecoration(
                          color: isDark ? const Color(0xFF2C2C2C) : Colors.grey.shade50,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: isDark ? Colors.grey.shade800 : Colors.grey.shade200),
                        ),
                        child: Row(
                          children: [
                            const Icon(Icons.calendar_today, size: 16, color: kPrimary),
                            const SizedBox(width: 8),
                            Text(formatDateOnly(excelStartDate), style: const TextStyle(fontSize: 14)),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Bitiş', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.grey)),
                    const SizedBox(height: 8),
                    InkWell(
                      onTap: onPickExcelEndDate,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                        decoration: BoxDecoration(
                          color: isDark ? const Color(0xFF2C2C2C) : Colors.grey.shade50,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: isDark ? Colors.grey.shade800 : Colors.grey.shade200),
                        ),
                        child: Row(
                          children: [
                            const Icon(Icons.calendar_today, size: 16, color: kPrimary),
                            const SizedBox(width: 8),
                            Text(formatDateOnly(excelEndDate), style: const TextStyle(fontSize: 14)),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 24),
          if (excelNotice != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.info_outline, size: 18, color: Colors.orange.shade700),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      excelNotice!,
                      style: TextStyle(color: isDark ? Colors.orange.shade300 : Colors.orange.shade800, fontSize: 13),
                    ),
                  ),
                ],
              ),
            ),
          if (excelErrorMessage != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: Text(excelErrorMessage!, style: const TextStyle(color: Colors.red, fontSize: 13)),
            ),
          ScaleButton(
            onTap: isExportingExcel ? null : onExportExcel,
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 16),
              decoration: BoxDecoration(
                color: isExportingExcel ? Colors.grey : kPrimary,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  isExportingExcel 
                      ? const SizedBox(height: 18, width: 18, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                      : const Icon(Icons.download_rounded, color: Colors.white),
                  const SizedBox(width: 8),
                  Text(
                    isExportingExcel ? 'Hazırlanıyor...' : 'Excel Olarak İndir',
                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildReportDropdown({
    required BuildContext context,
    required String label,
    required String value,
    required List<String> options,
    required ValueChanged<String?> onChanged,
  }) {
    final bool isDark = Theme.of(context).brightness == Brightness.dark;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.grey)),
        const SizedBox(height: 6),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF2C2C2C) : Colors.grey.shade50,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: isDark ? Colors.grey.shade800 : Colors.grey.shade200),
          ),
          child: DropdownButtonHideUnderline(
            child: DropdownButton<String>(
              value: value,
              isExpanded: true,
              dropdownColor: isDark ? const Color(0xFF2C2C2C) : Colors.white,
              items: options.map((e) => DropdownMenuItem(
                value: e, 
                child: Text(e, style: TextStyle(color: isDark ? const Color(0xFFE0E0E0) : const Color(0xFF263238))),
              )).toList(),
              onChanged: onChanged,
            ),
          ),
        ),
      ],
    );
  }
}
