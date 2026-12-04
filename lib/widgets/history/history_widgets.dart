import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import '../../models/chart_config.dart';
import '../../models/report_constants.dart';
import '../../models/solar_data.dart';
import '../../utils/chart_utils.dart';
import '../../utils/history_chart_builder.dart';
import '../../utils/live_stats.dart';
import '../../utils/unit_format.dart';
import '../live/live_cards.dart';

const _gunler = ['Pazartesi', 'Salı', 'Çarşamba', 'Perşembe', 'Cuma', 'Cumartesi', 'Pazar'];
const _aylar = [
  'Ocak', 'Şubat', 'Mart', 'Nisan', 'Mayıs', 'Haziran',
  'Temmuz', 'Ağustos', 'Eylül', 'Ekim', 'Kasım', 'Aralık',
];

/// "Çarşamba, 3 Aralık 2026"
String formatLongDate(DateTime d) => '${_gunler[d.weekday - 1]}, ${d.day} ${_aylar[d.month - 1]} ${d.year}';

/// "Çar, 3 Ara 2026" (dar ekranlar için)
String formatCompactDate(DateTime d) =>
    '${_gunler[d.weekday - 1].substring(0, 3)}, ${d.day} ${_aylar[d.month - 1].substring(0, 3)} ${d.year}';

/// "3 Aralık"
String formatShortDate(DateTime d) => '${d.day} ${_aylar[d.month - 1]}';

String formatDuration(Duration d) {
  final h = d.inHours, m = d.inMinutes % 60;
  if (h == 0) return '$m dk';
  return m == 0 ? '$h sa' : '$h sa $m dk';
}

/// "Gün Seçin" kartı: ‹ önceki gün · tarih kutusu · sonraki gün › ve "Bugüne dön".
class HistoryDateBar extends StatelessWidget {
  final DateTime selectedDate;
  final DateTime today;
  final DateTime firstDate;
  final ValueChanged<DateTime> onDateChanged;
  final VoidCallback onPickDate;

  const HistoryDateBar({
    super.key,
    required this.selectedDate,
    required this.today,
    required this.firstDate,
    required this.onDateChanged,
    required this.onPickDate,
  });

  @override
  Widget build(BuildContext context) {
    final day = DateTime(selectedDate.year, selectedDate.month, selectedDate.day);
    final todayDay = DateTime(today.year, today.month, today.day);
    final firstDay = DateTime(firstDate.year, firstDate.month, firstDate.day);
    final prev = DateTime(day.year, day.month, day.day - 1);
    final next = DateTime(day.year, day.month, day.day + 1);
    final bool canPrev = !prev.isBefore(firstDay);
    final bool canNext = !next.isAfter(todayDay);
    final bool isToday = day == todayDay;

    return UiSectionCard(
      icon: Icons.calendar_month_rounded,
      title: 'Gün Seçin',
      children: [
        LayoutBuilder(builder: (context, c) {
          final narrow = c.maxWidth < 420;
          final label = isToday
              ? 'Bugün · ${formatShortDate(day)}'
              : (narrow ? formatCompactDate(day) : formatLongDate(day));
          return Row(
            children: [
              _SquareButton(
                icon: Icons.chevron_left_rounded,
                tooltip: 'Önceki gün',
                onTap: canPrev ? () => onDateChanged(prev) : null,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Material(
                  color: uiFieldColor(context),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                    side: BorderSide(color: uiBorderColor(context)),
                  ),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(14),
                    onTap: onPickDate,
                    child: SizedBox(
                      height: 54,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: Row(
                          children: [
                            const Icon(Icons.calendar_today_outlined, color: kLivePrimary, size: 18),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(label,
                                  maxLines: 1, overflow: TextOverflow.ellipsis, style: uiText(context, bold: true)),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              _SquareButton(
                icon: Icons.chevron_right_rounded,
                tooltip: 'Sonraki gün',
                onTap: canNext ? () => onDateChanged(next) : null,
              ),
            ],
          );
        }),
        if (!isToday) ...[
          const SizedBox(height: 16),
          UiChoiceChip(
            label: 'Bugüne dön',
            icon: Icons.today_rounded,
            selected: false,
            onSelected: (_) => onDateChanged(todayDay),
          ),
        ],
      ],
    );
  }
}

class _SquareButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback? onTap;
  const _SquareButton({required this.icon, required this.tooltip, this.onTap});

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    return Tooltip(
      message: tooltip,
      child: Material(
        color: uiFieldColor(context),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: uiBorderColor(context)),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: SizedBox(
            width: 54,
            height: 54,
            child: Icon(icon, color: liveTextColor(context).withValues(alpha: enabled ? 1 : 0.3)),
          ),
        ),
      ),
    );
  }
}

/// Günün özeti: enerji, en yüksek güç, üretim süresi ve kazanç; önceki günle kıyaslı.
class DaySummaryCard extends StatelessWidget {
  final DaySummary summary;
  final DaySummary? previous;
  final bool isToday;
  final double birimFiyat;

  const DaySummaryCard({
    super.key,
    required this.summary,
    this.previous,
    this.isToday = false,
    required this.birimFiyat,
  });

  static String _tl(double tl) {
    if (tl > 0 && tl < 0.01) return '< 0.01 TL';
    return '${tl.toStringAsFixed(2)} TL';
  }

  @override
  Widget build(BuildContext context) {
    final energy = energyDisplay(summary.energyKwh, kwhDecimals: 3);
    final peak = summary.peak;
    final prev = previous;

    String? energyNote;
    if (prev != null && prev.energyKwh > 0) {
      final pct = (summary.energyKwh - prev.energyKwh) / prev.energyKwh * 100;
      final sign = pct >= 0 ? '+' : '−';
      energyNote = '$sign%${pct.abs().toStringAsFixed(0)} ${isToday ? 'dünün bu saatine göre' : 'önceki güne göre'}';
    }
    final prevPeak = prev?.peak;

    return UiSectionCard(
      icon: Icons.summarize_outlined,
      title: 'Günün Özeti',
      children: [
        UiGrid(
          columns: 2,
          children: [
            UiField(
              label: isToday ? 'Üretilen enerji (şu ana kadar)' : 'Üretilen enerji',
              value: '${energy.value.toStringAsFixed(energy.decimals)} ${energy.unit}',
              detail: energyNote ?? 'Önceki gün verisi yok',
            ),
            UiField(
              label: 'En yüksek güç',
              value: peak == null ? '—' : '${livePowerDisplay(peak.guc)} · ${ChartUtils.formatTimeOnly(peak.time)}',
              detail: prevPeak == null
                  ? 'Önceki gün verisi yok'
                  : '${isToday ? 'Dün bu saate kadar' : 'Önceki gün'} ${livePowerDisplay(prevPeak.guc)}',
            ),
            UiField(
              label: 'Üretim süresi',
              value: summary.firstProduction == null ? '—' : formatDuration(summary.productionTime),
              detail: summary.firstProduction == null
                  ? 'Üretim olmadı'
                  : '${ChartUtils.formatTimeOnly(summary.firstProduction!)} – ${ChartUtils.formatTimeOnly(summary.lastProduction!)}',
            ),
            UiField(
              label: 'Kazanç',
              value: _tl(summary.energyKwh * birimFiyat),
              detail: '${birimFiyat.toStringAsFixed(2)} TL/kWh',
            ),
          ],
        ),
      ],
    );
  }
}

/// Geçmiş grafik kartı: canlı grafiklerle aynı ayar penceresi.
class HistoryChartCard extends StatelessWidget {
  final ChartConfig config;
  final DateTime day;
  final List<SolarData> data;
  final List<SolarData> previousDay;
  final int intervalMinutes;
  final VoidCallback onSettingsTap;
  final VoidCallback? onDeleteTap;
  final ValueChanged<bool> onCompareChanged;

  const HistoryChartCard({
    super.key,
    required this.config,
    required this.day,
    required this.data,
    this.previousDay = const [],
    this.intervalMinutes = kMeasurementIntervalMinutes,
    required this.onSettingsTap,
    this.onDeleteTap,
    required this.onCompareChanged,
  });

  bool get _hasY2 => config.y2Parameter != null && config.y2Parameter != 'Yok';
  bool get _isTime => config.xParameter == 'Zaman';

  @override
  Widget build(BuildContext context) {
    final bool isDark = Theme.of(context).brightness == Brightness.dark;
    final bool dualAxis = _hasY2 &&
        !config.isNormalized &&
        ChartUtils.getUnit(config.y1Parameter) != ChartUtils.getUnit(config.y2Parameter!);
    final iconColor = liveTextColor(context);

    String title = config.y1Parameter;
    if (_hasY2) title += ' ve ${config.y2Parameter}';
    title += ' / ${config.xParameter}';
    if (config.isNormalized) title = '[Normalize] $title';

    return UiSectionCard(
      icon: _isTime ? Icons.show_chart_rounded : Icons.scatter_plot_rounded,
      title: title,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            onPressed: onSettingsTap,
            icon: const Icon(Icons.tune_rounded, size: 22),
            tooltip: 'Grafik Ayarları',
            visualDensity: VisualDensity.compact,
            color: iconColor,
          ),
          if (onDeleteTap != null)
            IconButton(
              onPressed: onDeleteTap,
              icon: const Icon(Icons.delete_outline_rounded, size: 22),
              tooltip: 'Grafiği Sil',
              visualDensity: VisualDensity.compact,
              color: iconColor,
            ),
        ],
      ),
      children: [
        Text(_subtitle(), maxLines: 2, overflow: TextOverflow.ellipsis, style: uiText(context)),
        if (_isTime) ...[
          const SizedBox(height: 14),
          Wrap(children: [
            UiChoiceChip(
              label: previousDay.isEmpty ? 'Önceki gün (veri yok)' : 'Önceki günü göster',
              icon: Icons.compare_arrows_rounded,
              selected: config.compareYesterday && previousDay.isNotEmpty,
              onSelected: previousDay.isEmpty ? null : onCompareChanged,
            ),
          ]),
        ],
        const SizedBox(height: 20),
        LayoutBuilder(
          builder: (context, c) => AspectRatio(
            aspectRatio: c.maxWidth > 700 ? 2.1 : 1.35,
            child: LineChart(
              buildHistoryChartData(
                data: data,
                compare: previousDay,
                config: config,
                day: day,
                isDark: isDark,
                compact: c.maxWidth < 480,
                expectedInterval: Duration(minutes: intervalMinutes),
              ),
              duration: const Duration(milliseconds: 300),
            ),
          ),
        ),
        const SizedBox(height: 16),
        Wrap(
          spacing: 20,
          runSpacing: 8,
          children: [
            _legend(context, config.y1Parameter + (dualAxis ? ' (sol eksen)' : ''), config.y1Color),
            if (_hasY2)
              _legend(context, config.y2Parameter! + (dualAxis ? ' (sağ eksen)' : ''), config.y2Color ?? Colors.blue),
            if (_isTime && config.compareYesterday && previousDay.isNotEmpty)
              _legend(context, 'Önceki gün (kesikli)', config.y1Color.withValues(alpha: 0.45), dashed: true),
          ],
        ),
      ],
    );
  }

  /// Y1'in gün içi ortalaması ve en yükseği.
  String _subtitle() {
    if (data.isEmpty) return formatShortDate(day);
    SolarData maxD = data.first;
    double sum = 0;
    for (final d in data) {
      final v = ChartUtils.getValue(d, config.y1Parameter);
      sum += v;
      if (v > ChartUtils.getValue(maxD, config.y1Parameter)) maxD = d;
    }
    final unit = ChartUtils.getUnit(config.y1Parameter);
    final avg = sum / data.length;
    final maxV = ChartUtils.getValue(maxD, config.y1Parameter);
    String fmt(double v) {
      // Güç, özet kartı ve Anlık sayfasıyla aynı biçimde gösterilir.
      if (config.y1Parameter == 'Güç') return livePowerDisplay(v).toString();
      return '${ChartUtils.formatValue(v)} $unit';
    }

    return '${config.y1Parameter} ortalama ${fmt(avg)} · '
        'en yüksek ${fmt(maxV)} (${ChartUtils.formatTimeOnly(maxD.time)})';
  }

  Widget _legend(BuildContext context, String label, Color color, {bool dashed = false}) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: dashed ? 16 : 12,
            height: dashed ? 3 : 12,
            decoration: BoxDecoration(
              color: color,
              shape: dashed ? BoxShape.rectangle : BoxShape.circle,
              borderRadius: dashed ? BorderRadius.circular(2) : null,
            ),
          ),
          const SizedBox(width: 8),
          Text(label, style: uiText(context)),
        ],
      );
}
