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

const _muted = Color(0xFF78909C);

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

/// ‹ önceki gün · tarih · sonraki gün › · Bugün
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
    final bool narrow = MediaQuery.sizeOf(context).width < 600;

    return Wrap(
      spacing: 8,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        _RoundButton(
          icon: Icons.chevron_left_rounded,
          tooltip: 'Önceki gün',
          onTap: canPrev ? () => onDateChanged(prev) : null,
        ),
        ElevatedButton.icon(
          onPressed: onPickDate,
          icon: const Icon(Icons.calendar_month_rounded, size: 18),
          label: Text(isToday ? 'Bugün · ${formatShortDate(day)}' : (narrow ? formatCompactDate(day) : formatLongDate(day))),
          style: ElevatedButton.styleFrom(
            backgroundColor: kLivePrimary,
            foregroundColor: Colors.white,
            padding: EdgeInsets.symmetric(horizontal: narrow ? 14 : 18, vertical: 12),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          ),
        ),
        _RoundButton(
          icon: Icons.chevron_right_rounded,
          tooltip: 'Sonraki gün',
          onTap: canNext ? () => onDateChanged(next) : null,
        ),
        if (!isToday)
          TextButton(
            onPressed: () => onDateChanged(todayDay),
            style: TextButton.styleFrom(
              foregroundColor: kLivePrimary,
              backgroundColor: kLivePrimary.withValues(alpha: 0.1),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
            ),
            child: const Text('Bugün', style: TextStyle(fontWeight: FontWeight.w700)),
          ),
      ],
    );
  }
}

class _RoundButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback? onTap;
  const _RoundButton({required this.icon, required this.tooltip, this.onTap});

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    return Tooltip(
      message: tooltip,
      child: Material(
        color: kLivePrimary.withValues(alpha: enabled ? 0.1 : 0.04),
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Icon(icon, size: 22, color: kLivePrimary.withValues(alpha: enabled ? 1 : 0.35)),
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

  @override
  Widget build(BuildContext context) {
    final energy = energyDisplay(summary.energyKwh, kwhDecimals: 3);
    final peak = summary.peak;
    final pq = peak == null ? null : livePowerDisplay(peak.guc);
    final prev = previous;

    Widget? energyNote;
    if (prev != null && prev.energyKwh > 0) {
      final pct = (summary.energyKwh - prev.energyKwh) / prev.energyKwh * 100;
      final up = pct >= 0;
      final noteColor = up ? Colors.green.shade600 : Colors.red.shade400;
      energyNote = Row(
        children: [
          Icon(up ? Icons.arrow_upward_rounded : Icons.arrow_downward_rounded, size: 13, color: noteColor),
          const SizedBox(width: 2),
          Flexible(
            child: Text(
              '%${pct.abs().toStringAsFixed(0)} ${isToday ? 'dünün bu saatine göre' : 'önceki güne göre'}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: noteColor),
            ),
          ),
        ],
      );
    }
    final prevPeak = prev?.peak;

    final stats = [
      _SummaryStat(
        label: isToday ? 'Üretilen enerji (şu ana kadar)' : 'Üretilen enerji',
        value: energy.value.toStringAsFixed(energy.decimals),
        unit: energy.unit,
        note: energyNote,
      ),
      _SummaryStat(
        label: 'En yüksek güç',
        value: pq == null ? '—' : pq.value.toStringAsFixed(pq.decimals),
        unit: pq == null ? null : '${pq.unit} · ${ChartUtils.formatTimeOnly(peak!.time)}',
        note: prevPeak == null ? null : _note('${isToday ? 'dün bu saate kadar' : 'önceki gün'} ${livePowerDisplay(prevPeak.guc)}'),
      ),
      _SummaryStat(
        label: 'Üretim süresi',
        value: summary.firstProduction == null ? '—' : formatDuration(summary.productionTime),
        note: summary.firstProduction == null
            ? null
            : _note('${ChartUtils.formatTimeOnly(summary.firstProduction!)} – ${ChartUtils.formatTimeOnly(summary.lastProduction!)}'),
      ),
      _SummaryStat(
        label: 'Kazanç',
        value: _tl(summary.energyKwh * birimFiyat),
        unit: 'TL',
        note: _note('${birimFiyat.toStringAsFixed(2)} TL/kWh'),
      ),
    ];

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: liveCardDecoration(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const LiveIconBadge(Icons.wb_sunny_rounded),
              const SizedBox(width: 12),
              Expanded(child: liveCardLabel(context, 'GÜNÜN ÖZETİ')),
            ],
          ),
          const SizedBox(height: 14),
          LayoutBuilder(builder: (context, c) {
            final cols = c.maxWidth >= 640 ? 4 : 2;
            const gap = 10.0;
            final w = (c.maxWidth - gap * (cols - 1)) / cols;
            return Wrap(
              spacing: gap,
              runSpacing: gap,
              children: [for (final s in stats) SizedBox(width: w, child: s)],
            );
          }),
        ],
      ),
    );
  }

  static Widget _note(String text) => Text(text,
      maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11.5, color: _muted));

  static String _tl(double tl) {
    if (tl > 0 && tl < 0.01) return '< 0.01';
    return tl.toStringAsFixed(2);
  }
}

class _SummaryStat extends StatelessWidget {
  final String label;
  final String value;
  final String? unit;
  final Widget? note;
  const _SummaryStat({required this.label, required this.value, this.unit, this.note});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: kLivePrimary.withValues(alpha: 0.07),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11.5, color: _muted)),
          const SizedBox(height: 2),
          Text.rich(
            TextSpan(children: [
              TextSpan(
                text: value,
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: liveTextColor(context)),
              ),
              if (unit != null) TextSpan(text: ' $unit', style: const TextStyle(fontSize: 11.5, color: _muted)),
            ]),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 2),
          SizedBox(height: 16, child: note ?? const SizedBox.shrink()),
        ],
      ),
    );
  }
}

/// Geçmiş grafik kartı: canlı grafik kartıyla aynı görünüm ve aynı ayar penceresi.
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

    String title = config.y1Parameter;
    if (_hasY2) title += ' ve ${config.y2Parameter}';
    title += ' / ${config.xParameter}';
    if (config.isNormalized) title = '[Normalize] $title';

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: liveCardDecoration(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              LiveIconBadge(_isTime ? Icons.show_chart_rounded : Icons.scatter_plot_rounded),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: liveTextColor(context))),
                    const SizedBox(height: 3),
                    Text(_subtitle(),
                        maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11.5, color: _muted)),
                  ],
                ),
              ),
              IconButton(
                onPressed: onSettingsTap,
                icon: const Icon(Icons.tune_rounded, size: 20),
                tooltip: 'Grafik Ayarları',
                visualDensity: VisualDensity.compact,
                color: isDark ? Colors.grey[300] : Colors.grey[700],
              ),
              if (onDeleteTap != null)
                IconButton(
                  onPressed: onDeleteTap,
                  icon: const Icon(Icons.delete_outline_rounded, size: 20, color: Colors.red),
                  tooltip: 'Grafiği Sil',
                  visualDensity: VisualDensity.compact,
                ),
            ],
          ),
          if (_isTime) ...[
            const SizedBox(height: 10),
            FilterChip(
              avatar: Icon(Icons.compare_arrows_rounded, size: 16, color: config.compareYesterday ? kLivePrimary : _muted),
              label: Text(previousDay.isEmpty ? 'Önceki gün (veri yok)' : 'Önceki günü göster'),
              showCheckmark: false,
              selected: config.compareYesterday,
              selectedColor: kLivePrimary.withValues(alpha: 0.16),
              visualDensity: VisualDensity.compact,
              labelStyle: const TextStyle(fontSize: 12),
              onSelected: previousDay.isEmpty ? null : onCompareChanged,
            ),
          ],
          const SizedBox(height: 14),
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
          const SizedBox(height: 14),
          Wrap(
            spacing: 16,
            runSpacing: 6,
            alignment: WrapAlignment.center,
            children: [
              _legend(config.y1Parameter + (dualAxis ? ' (sol eksen)' : ''), config.y1Color, isDark),
              if (_hasY2)
                _legend(config.y2Parameter! + (dualAxis ? ' (sağ eksen)' : ''), config.y2Color ?? Colors.blue, isDark),
              if (_isTime && config.compareYesterday && previousDay.isNotEmpty)
                _legend('Önceki gün', config.y1Color.withValues(alpha: 0.4), isDark, dashed: true),
            ],
          ),
        ],
      ),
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
      if (config.y1Parameter == 'Güç') {
        final q = livePowerDisplay(v);
        return '${q.value.toStringAsFixed(q.decimals)} ${q.unit}';
      }
      return '${ChartUtils.formatValue(v)} $unit';
    }

    return '${formatShortDate(day)} · ${config.y1Parameter} ort. ${fmt(avg)} · '
        'en yüksek ${fmt(maxV)} (${ChartUtils.formatTimeOnly(maxD.time)})';
  }

  Widget _legend(String label, Color color, bool isDark, {bool dashed = false}) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: dashed ? 14 : 10,
            height: dashed ? 3 : 10,
            decoration: BoxDecoration(
              color: color,
              shape: dashed ? BoxShape.rectangle : BoxShape.circle,
              borderRadius: dashed ? BorderRadius.circular(2) : null,
            ),
          ),
          const SizedBox(width: 6),
          Text(label,
              style: TextStyle(
                  fontSize: 12, fontWeight: FontWeight.w600, color: isDark ? Colors.grey[300] : Colors.grey[800])),
        ],
      );
}
