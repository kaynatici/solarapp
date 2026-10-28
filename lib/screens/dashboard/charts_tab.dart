import 'package:flutter/material.dart';

import '../../models/chart_config.dart';
import '../../services/live_series_service.dart';
import '../../utils/chart_utils.dart';
import '../../widgets/chart_dropdown.dart';
import '../../widgets/live_chart_card.dart';

class ChartsTab extends StatelessWidget {
  final List<ChartConfig> chartConfigs;
  final LiveSeriesService liveService;
  final bool isVisible;
  final VoidCallback onAddChart;
  final ValueChanged<int> onRemoveChart;
  final void Function(int index, ChartConfig config) onConfigChanged;
  final ValueChanged<String>? onWindowChanged;

  const ChartsTab({
    super.key,
    required this.chartConfigs,
    required this.liveService,
    this.isVisible = true,
    required this.onAddChart,
    required this.onRemoveChart,
    required this.onConfigChanged,
    this.onWindowChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Wrap(
          alignment: WrapAlignment.end,
          children: [
            ElevatedButton.icon(
              onPressed: onAddChart,
              icon: const Icon(Icons.add),
              label: const Text('Yeni Grafik Ekle'),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF00897B),
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(20),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        ...chartConfigs.asMap().entries.map((entry) {
          final int index = entry.key;
          final ChartConfig config = entry.value;
          return Padding(
            key: ValueKey(config),
            padding: const EdgeInsets.only(bottom: 24),
            child: LiveChartCard(
              config: config,
              liveService: liveService,
              isVisible: isVisible,
              canDelete: chartConfigs.length > 1,
              onDeleteTap: () => onRemoveChart(index),
              onSettingsTap: () {
                ChartSettingsSheet.show(
                  context,
                  config: config,
                  onConfigChanged: (updatedConfig) => onConfigChanged(index, updatedConfig),
                );
              },
              onWindowChanged: onWindowChanged,
            ),
          );
        }),
      ],
    );
  }
}

class ChartSettingsSheet extends StatefulWidget {
  final ChartConfig config;
  final ValueChanged<ChartConfig> onConfigChanged;
  final VoidCallback? onClose;

  const ChartSettingsSheet({
    super.key,
    required this.config,
    required this.onConfigChanged,
    this.onClose,
  });

  static Future<void> show(
    BuildContext context, {
    required ChartConfig config,
    required ValueChanged<ChartConfig> onConfigChanged,
  }) {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => ChartSettingsSheet(
        config: config,
        onConfigChanged: onConfigChanged,
        onClose: () => Navigator.pop(ctx),
      ),
    );
  }

  @override
  State<ChartSettingsSheet> createState() => _ChartSettingsSheetState();
}

class _ChartSettingsSheetState extends State<ChartSettingsSheet> {
  @override
  Widget build(BuildContext context) {
    final bool isDark = Theme.of(context).brightness == Brightness.dark;
    const Color kPrimary = Color(0xFF00897B);
    final ChartConfig config = widget.config;

    return Container(
      padding: EdgeInsets.only(
        left: 24,
        right: 24,
        top: 20,
        bottom: MediaQuery.of(context).viewInsets.bottom + 28,
      ),
      decoration: BoxDecoration(
        color: Theme.of(context).cardColor,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.3 : 0.1),
            blurRadius: 20,
            offset: const Offset(0, -5),
          ),
        ],
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: Colors.grey.withValues(alpha: 0.4),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Grafik Parametreleri',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                    color: isDark ? const Color(0xFFE0E0E0) : const Color(0xFF263238),
                  ),
                ),
                IconButton(
                  onPressed: widget.onClose ?? () => Navigator.pop(context),
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
            const Divider(height: 24),
            Wrap(
              spacing: 16,
              runSpacing: 16,
              children: [
                ChartDropdown(
                  label: 'X Ekseni',
                  value: config.xParameter,
                  options: ChartUtils.xAxisOptions,
                  onChanged: (val) {
                    if (val != null) {
                      setState(() => config.xParameter = val);
                      widget.onConfigChanged(config);
                    }
                  },
                ),
                ChartDropdown(
                  label: 'Y1 Ekseni',
                  value: config.y1Parameter,
                  options: ChartUtils.yAxisOptions,
                  onChanged: (val) {
                    if (val != null) {
                      setState(() => config.y1Parameter = val);
                      widget.onConfigChanged(config);
                    }
                  },
                ),
                ChartDropdown(
                  label: 'Y2 Ekseni (Opsiyonel)',
                  value: config.y2Parameter ?? 'Yok',
                  options: const ['Yok', ...ChartUtils.yAxisOptions],
                  onChanged: (val) {
                    setState(() {
                      config.y2Parameter = (val == 'Yok') ? null : val;
                    });
                    widget.onConfigChanged(config);
                  },
                ),
                ChartDropdown(
                  label: 'Y1 Rengi',
                  value: ChartUtils.getColorName(config.y1Color),
                  options: ChartUtils.colorOptions,
                  onChanged: (val) {
                    if (val != null) {
                      setState(() => config.y1Color = ChartUtils.getColorFromName(val));
                      widget.onConfigChanged(config);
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
                        setState(() => config.y2Color = ChartUtils.getColorFromName(val));
                        widget.onConfigChanged(config);
                      }
                    },
                  ),
              ],
            ),
            const SizedBox(height: 20),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Değerleri Normalize Et',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.bold,
                          color: isDark ? const Color(0xFFE0E0E0) : const Color(0xFF263238),
                        ),
                      ),
                      const SizedBox(height: 2),
                      const Text(
                        'Farklı birimlerdeki eğrileri ortak ölçekte kıyaslar',
                        style: TextStyle(fontSize: 12, color: Colors.grey),
                      ),
                    ],
                  ),
                ),
                Switch(
                  value: config.isNormalized,
                  activeThumbColor: kPrimary,
                  onChanged: (val) {
                    setState(() => config.isNormalized = val);
                    widget.onConfigChanged(config);
                  },
                ),
              ],
            ),
            const SizedBox(height: 24),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: widget.onClose ?? () => Navigator.pop(context),
                style: ElevatedButton.styleFrom(
                  backgroundColor: kPrimary,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                ),
                child: const Text('Kaydet ve Kapat', style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
