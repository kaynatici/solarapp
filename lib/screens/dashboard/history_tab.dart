import 'package:flutter/material.dart';

import '../../models/chart_config.dart';
import '../../models/report_constants.dart';
import '../../models/solar_data.dart';
import '../../utils/live_stats.dart';
import '../../widgets/history/history_widgets.dart';
import '../../widgets/live/live_cards.dart';
import 'charts_tab.dart';

/// Geçmiş sekmesi: tarih seçimi, günün özeti ve günün grafikleri.
class HistoryTab extends StatelessWidget {
  final DateTime selectedDate;
  final List<SolarData> dayData;
  final List<SolarData> previousDayData;
  final bool truncated;
  final bool fromCache;
  final bool isLoading;
  final String? errorMessage;
  final List<ChartConfig> chartConfigs;
  final ValueChanged<DateTime> onDateChanged;
  final VoidCallback onPickDate;
  final VoidCallback onAddChart;
  final ValueChanged<int> onRemoveChart;
  final void Function(int index, ChartConfig config) onChartConfigChanged;
  final VoidCallback? onRetry;
  final double birimFiyat;
  final int intervalMinutes;
  final DateTime firstDate;
  final DateTime Function()? clock;

  const HistoryTab({
    super.key,
    required this.selectedDate,
    required this.dayData,
    this.previousDayData = const [],
    this.truncated = false,
    this.fromCache = false,
    required this.isLoading,
    required this.errorMessage,
    required this.chartConfigs,
    required this.onDateChanged,
    required this.onPickDate,
    required this.onAddChart,
    required this.onRemoveChart,
    required this.onChartConfigChanged,
    this.onRetry,
    this.birimFiyat = kBirimFiyat,
    this.intervalMinutes = kMeasurementIntervalMinutes,
    required this.firstDate,
    this.clock,
  });

  @override
  Widget build(BuildContext context) {
    final now = (clock ?? DateTime.now)();
    final day = DateTime(selectedDate.year, selectedDate.month, selectedDate.day);
    final bool isToday = day == DateTime(now.year, now.month, now.day);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: double.infinity,
          child: Wrap(
            spacing: 12,
            runSpacing: 12,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              HistoryDateBar(
                selectedDate: day,
                today: now,
                firstDate: firstDate,
                onDateChanged: onDateChanged,
                onPickDate: onPickDate,
              ),
              ElevatedButton.icon(
                onPressed: onAddChart,
                icon: const Icon(Icons.add),
                label: const Text('Yeni Grafik Ekle'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: kLivePrimary,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        ..._body(context, day, now, isToday),
      ],
    );
  }

  List<Widget> _body(BuildContext context, DateTime day, DateTime now, bool isToday) {
    if (isLoading) {
      return const [
        Padding(
          padding: EdgeInsets.all(50.0),
          child: Center(child: CircularProgressIndicator(color: kLivePrimary)),
        ),
      ];
    }
    if (errorMessage != null) {
      return [
        _MessageCard(
          icon: Icons.error_outline_rounded,
          color: Colors.red,
          text: errorMessage!,
          action: onRetry == null
              ? null
              : TextButton.icon(onPressed: onRetry, icon: const Icon(Icons.refresh), label: const Text('Tekrar dene')),
        ),
      ];
    }
    if (dayData.isEmpty) {
      return [
        _MessageCard(
          icon: Icons.event_busy_rounded,
          color: Colors.grey,
          text: '${formatLongDate(day)} için ölçüm yok.',
        ),
      ];
    }

    final interval = Duration(minutes: intervalMinutes);
    final dayEnd = DateTime(day.year, day.month, day.day + 1);
    final prevStart = DateTime(day.year, day.month, day.day - 1);
    final summary = DaySummary.of(dayData, day, isToday ? now : dayEnd, expectedInterval: interval);
    // Bugün için önceki gün, aynı saate kadar kıyaslanır
    final prevEnd = isToday ? prevStart.add(now.difference(day)) : day;
    final previous = previousDayData.isEmpty
        ? null
        : DaySummary.of(previousDayData, prevStart, prevEnd, expectedInterval: interval);

    return [
      if (truncated)
        const _Notice(
          icon: Icons.info_outline_rounded,
          text: 'Bu günde çok fazla ölçüm var; günün yalnızca bir kısmı gösteriliyor.',
        ),
      if (fromCache)
        const _Notice(
          icon: Icons.cloud_off_rounded,
          text: 'Çevrimdışı: önbellekteki 10 dakikalık ortalamalar gösteriliyor.',
        ),
      DaySummaryCard(summary: summary, previous: previous, isToday: isToday, birimFiyat: birimFiyat),
      const SizedBox(height: 24),
      for (final entry in chartConfigs.asMap().entries)
        Padding(
          key: ValueKey(entry.value),
          padding: const EdgeInsets.only(bottom: 24),
          child: HistoryChartCard(
            config: entry.value,
            day: day,
            data: dayData,
            previousDay: previousDayData,
            intervalMinutes: intervalMinutes,
            onSettingsTap: () => ChartSettingsSheet.show(
              context,
              config: entry.value,
              onConfigChanged: (c) => onChartConfigChanged(entry.key, c),
            ),
            onDeleteTap: chartConfigs.length > 1 ? () => onRemoveChart(entry.key) : null,
            onCompareChanged: (v) {
              entry.value.compareYesterday = v;
              onChartConfigChanged(entry.key, entry.value);
            },
          ),
        ),
    ];
  }
}

class _Notice extends StatelessWidget {
  final IconData icon;
  final String text;
  const _Notice({required this.icon, required this.text});

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(color: Colors.orange.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(16)),
      child: Row(
        children: [
          Icon(icon, color: Colors.orange.shade800, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Text(text, style: TextStyle(fontSize: 13, color: Colors.orange.shade900)),
          ),
        ],
      ),
    );
  }
}

class _MessageCard extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String text;
  final Widget? action;
  const _MessageCard({required this.icon, required this.color, required this.text, this.action});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 40),
      decoration: liveCardDecoration(context),
      child: Column(
        children: [
          Icon(icon, size: 40, color: color.withValues(alpha: 0.7)),
          const SizedBox(height: 12),
          Text(
            text,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 15, color: liveTextColor(context)),
          ),
          if (action != null) ...[const SizedBox(height: 12), action!],
        ],
      ),
    );
  }
}
