import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import '../../models/chart_config.dart';
import '../../models/solar_data.dart';
import '../../utils/chart_utils.dart';
import '../../utils/history_chart_builder.dart';
import '../../widgets/chart_card.dart';
import '../../widgets/chart_dropdown.dart';
import '../../widgets/chart_legend_item.dart';

String formatDateOnly(DateTime date) {
  final day = date.day.toString().padLeft(2, '0');
  final month = date.month.toString().padLeft(2, '0');
  final year = date.year.toString();
  return '$day.$month.$year';
}

class HistoryTab extends StatelessWidget {
  final DateTime selectedDate;
  final List<SolarData?> historyIntervalData;
  final bool isLoadingHistory;
  final String? historyErrorMessage;
  final List<ChartConfig> historyChartConfigs;
  final VoidCallback onDateTap;
  final VoidCallback onAddChart;
  final ValueChanged<int> onRemoveChart;
  final void Function(int index, ChartConfig config) onChartConfigChanged;
  final VoidCallback? onRetry;

  const HistoryTab({
    super.key,
    required this.selectedDate,
    required this.historyIntervalData,
    required this.isLoadingHistory,
    required this.historyErrorMessage,
    required this.historyChartConfigs,
    required this.onDateTap,
    required this.onAddChart,
    required this.onRemoveChart,
    required this.onChartConfigChanged,
    this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    const Color kPrimary = Color(0xFF00897B);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 12,
          runSpacing: 12,
          alignment: WrapAlignment.spaceBetween,
          children: [
            ElevatedButton.icon(
              onPressed: onDateTap,
              icon: const Icon(Icons.calendar_month),
              label: Text('Tarih Seç: ${formatDateOnly(selectedDate)}'),
              style: ElevatedButton.styleFrom(
                backgroundColor: kPrimary,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
              ),
            ),
            ElevatedButton.icon(
              onPressed: onAddChart,
              icon: const Icon(Icons.add),
              label: const Text('Yeni Grafik Ekle'),
              style: ElevatedButton.styleFrom(
                backgroundColor: kPrimary,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
              ),
            ),
          ],
        ),
        const SizedBox(height: 24),
        if (isLoadingHistory)
          const Padding(
            padding: EdgeInsets.all(50.0),
            child: Center(child: CircularProgressIndicator(color: Color(0xFF00897B))),
          )
        else if (historyErrorMessage != null)
          Padding(
            padding: const EdgeInsets.all(50.0),
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    historyErrorMessage!,
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.red, fontSize: 16),
                  ),
                  if (onRetry != null) ...[
                    const SizedBox(height: 16),
                    ElevatedButton.icon(
                      onPressed: onRetry,
                      icon: const Icon(Icons.refresh),
                      label: const Text('Tekrar Dene'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: kPrimary,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          )
        else if (historyIntervalData.every((d) => d == null))
          const Padding(
            padding: EdgeInsets.all(50.0),
            child: Center(
              child: Text(
                'Seçilen güne ait veri bulunamadı.',
                style: TextStyle(fontSize: 18, color: Colors.grey),
              ),
            ),
          )
        else
          ...historyChartConfigs.asMap().entries.map((entry) {
            final int index = entry.key;
            final ChartConfig config = entry.value;
            return Padding(
              padding: const EdgeInsets.only(bottom: 24),
              child: _buildHistoryChartCard(context, config, index),
            );
          }),
      ],
    );
  }

  Widget _buildHistoryChartCard(BuildContext context, ChartConfig config, int index) {
    final bool isDark = Theme.of(context).brightness == Brightness.dark;

    String title = config.y1Parameter;
    if (config.y2Parameter != null && config.y2Parameter != 'Yok') {
      title += ' ve ${config.y2Parameter}';
    }
    title += ' / ${config.xParameter} Grafiği';
    if (config.isNormalized) title = '[Normalize] $title';

    return ChartCard(
      title: title,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 16,
            runSpacing: 16,
            crossAxisAlignment: WrapCrossAlignment.end,
            children: [
              ChartDropdown(
                label: 'X Ekseni',
                value: config.xParameter,
                options: ChartUtils.xAxisOptions,
                onChanged: (val) {
                  if (val != null) {
                    config.xParameter = val;
                    onChartConfigChanged(index, config);
                  }
                },
              ),
              ChartDropdown(
                label: 'Y1 Ekseni',
                value: config.y1Parameter,
                options: ChartUtils.yAxisOptions,
                onChanged: (val) {
                  if (val != null) {
                    config.y1Parameter = val;
                    onChartConfigChanged(index, config);
                  }
                },
              ),
              ChartDropdown(
                label: 'Y2 Ekseni (Opsiyonel)',
                value: config.y2Parameter ?? 'Yok',
                options: const ['Yok', ...ChartUtils.yAxisOptions],
                onChanged: (val) {
                  config.y2Parameter = (val == 'Yok') ? null : val;
                  onChartConfigChanged(index, config);
                },
              ),
              ChartDropdown(
                label: 'Y1 Rengi',
                value: ChartUtils.getColorName(config.y1Color),
                options: ChartUtils.colorOptions,
                onChanged: (val) {
                  if (val != null) {
                    config.y1Color = ChartUtils.getColorFromName(val);
                    onChartConfigChanged(index, config);
                  }
                },
              ),
              if (config.y2Parameter != null && config.y2Parameter != 'Yok')
                ChartDropdown(
                  label: 'Y2 Rengi',
                  value: ChartUtils.getColorName(config.y2Color ?? Colors.blue),
                  options: ChartUtils.colorOptions,
                  onChanged: (val) {
                    if (val != null) {
                      config.y2Color = ChartUtils.getColorFromName(val);
                      onChartConfigChanged(index, config);
                    }
                  },
                ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    'Normalize Et',
                    style: TextStyle(
                      fontSize: 12,
                      color: Colors.grey,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 6),
                  SizedBox(
                    height: 32,
                    child: Switch(
                      value: config.isNormalized,
                      activeThumbColor: const Color(0xFF2E7D32),
                      onChanged: (val) {
                        config.isNormalized = val;
                        onChartConfigChanged(index, config);
                      },
                    ),
                  ),
                ],
              ),
              Padding(
                padding: const EdgeInsets.only(bottom: 4.0),
                child: IconButton(
                  onPressed: historyChartConfigs.length > 1
                      ? () => onRemoveChart(index)
                      : null,
                  icon: Icon(
                    Icons.delete,
                    color: historyChartConfigs.length > 1 ? Colors.red : Colors.grey,
                  ),
                  tooltip: 'Grafiği Sil',
                ),
              ),
            ],
          ),
          const SizedBox(height: 24),
          AspectRatio(
            aspectRatio: 1.2,
            child: historyIntervalData.isEmpty
                ? const Center(child: Text('Veri yok'))
                : LineChart(
                    // Kesintide çizgi kopar, eksi değerler kesilmez, farklı birimler sağ eksende.
                    buildHistoryChartData(
                      data: historyIntervalData.whereType<SolarData>().toList(),
                      config: config,
                      day: selectedDate,
                      isDark: isDark,
                    ),
                    duration: const Duration(milliseconds: 600),
                    curve: Curves.easeInOutCubic,
                  ),
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 16,
            alignment: WrapAlignment.center,
            children: [
              ChartLegendItem(
                title: config.y1Parameter,
                color: config.y1Color,
              ),
              if (config.y2Parameter != null && config.y2Parameter != 'Yok')
                ChartLegendItem(
                  title: config.y2Parameter!,
                  color: config.y2Color ?? Colors.blue,
                ),
            ],
          ),
        ],
      ),
    );
  }
}
