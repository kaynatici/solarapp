import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import '../../models/chart_config.dart';
import '../../models/report_constants.dart';
import '../../models/solar_data.dart';
import '../../utils/chart_utils.dart';
import '../../utils/history_chart_builder.dart';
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

/// "Gün Seçin" kartı: dokununca takvim açılan tek tarih kutusu.
class HistoryDateBar extends StatelessWidget {
  final DateTime selectedDate;
  final DateTime today;
  final VoidCallback onPickDate;

  const HistoryDateBar({super.key, required this.selectedDate, required this.today, required this.onPickDate});

  @override
  Widget build(BuildContext context) {
    final day = DateTime(selectedDate.year, selectedDate.month, selectedDate.day);
    final bool isToday = day == DateTime(today.year, today.month, today.day);

    return UiSectionCard(
      icon: Icons.calendar_month_rounded,
      title: 'Gün Seçin',
      children: [
        LayoutBuilder(builder: (context, c) {
          final narrow = c.maxWidth < 420;
          final label = isToday
              ? 'Bugün · ${formatShortDate(day)}'
              : (narrow ? formatCompactDate(day) : formatLongDate(day));
          return Material(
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
                      Icon(Icons.arrow_drop_down_rounded, color: liveTextColor(context)),
                    ],
                  ),
                ),
              ),
            ),
          );
        }),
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
    DateTime? maxTime;
    double maxV = 0, sum = 0;
    int n = 0;
    for (final d in data) {
      final v = ChartUtils.getValue(d, config.y1Parameter);
      if (v == null) continue;
      sum += v;
      n++;
      if (maxTime == null || v > maxV) {
        maxV = v;
        maxTime = d.time;
      }
    }
    if (maxTime == null) return '${config.y1Parameter}: bu gün sensörden veri gelmedi';
    final avg = sum / n;
    String fmt(double v) {
      // Güç, özet kartı ve Anlık sayfasıyla aynı biçimde gösterilir.
      if (config.y1Parameter == 'Güç') return livePowerDisplay(v).toString();
      return ChartUtils.quantity(v, config.y1Parameter).toString();
    }

    return '${config.y1Parameter} ortalama ${fmt(avg)} · '
        'en yüksek ${fmt(maxV)} (${ChartUtils.formatTimeOnly(maxTime)})';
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
