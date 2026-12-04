import 'package:flutter/material.dart';

import '../../models/chart_config.dart';
import '../../models/report_constants.dart';
import '../../models/solar_data.dart';
import '../../widgets/history/history_widgets.dart';
import '../../widgets/live/live_cards.dart';
import 'charts_tab.dart';

/// Geçmiş sekmesi: tarih seçimi ve günün grafikleri.
class HistoryTab extends StatelessWidget {
  final DateTime selectedDate;
  final List<SolarData> dayData;
  final List<SolarData> previousDayData;
  final bool truncated;
  final bool fromCache;
  final bool isLoading;
  final String? errorMessage;
  final List<ChartConfig> chartConfigs;
  final VoidCallback onPickDate;
  final VoidCallback onAddChart;
  final ValueChanged<int> onRemoveChart;
  final void Function(int index, ChartConfig config) onChartConfigChanged;
  final VoidCallback? onRetry;
  final int intervalMinutes;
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
    required this.onPickDate,
    required this.onAddChart,
    required this.onRemoveChart,
    required this.onChartConfigChanged,
    this.onRetry,
    this.intervalMinutes = kMeasurementIntervalMinutes,
    this.clock,
  });

  @override
  Widget build(BuildContext context) {
    final now = (clock ?? DateTime.now)();
    final day = DateTime(selectedDate.year, selectedDate.month, selectedDate.day);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        HistoryDateBar(selectedDate: day, today: now, onPickDate: onPickDate),
        const SizedBox(height: 24),
        ..._body(context, day),
        UiPrimaryButton(label: 'Yeni Grafik Ekle', icon: Icons.add, onPressed: onAddChart),
      ],
    );
  }

  List<Widget> _body(BuildContext context, DateTime day) {
    if (isLoading) {
      return const [
        Padding(
          padding: EdgeInsets.all(50.0),
          child: Center(child: CircularProgressIndicator(color: kLivePrimary)),
        ),
        SizedBox(height: 24),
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
        const SizedBox(height: 24),
      ];
    }
    if (dayData.isEmpty) {
      return [
        _MessageCard(
          icon: Icons.event_busy_rounded,
          color: Colors.grey,
          text: '${formatLongDate(day)} için ölçüm yok.',
        ),
        const SizedBox(height: 24),
      ];
    }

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
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: uiFieldDecoration(context).copyWith(border: Border.all(color: Colors.orange.withValues(alpha: 0.6))),
      child: Row(
        children: [
          Icon(icon, color: Colors.orange, size: 20),
          const SizedBox(width: 10),
          Expanded(child: Text(text, style: uiText(context))),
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
          Text(text, textAlign: TextAlign.center, style: uiText(context)),
          if (action != null) ...[const SizedBox(height: 12), action!],
        ],
      ),
    );
  }
}
