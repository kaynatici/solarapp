import 'package:flutter/material.dart';

import '../../models/chart_config.dart';
import '../../services/live_series_service.dart';
import '../../utils/chart_utils.dart';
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

/// Tek dokunuşla seçilen hazır grafik kalıbı.
class ChartPreset {
  final String label;
  final String x;
  final String y1;
  final String? y2;
  const ChartPreset(this.label, {this.x = 'Zaman', required this.y1, this.y2});

  bool matches(ChartConfig c) =>
      c.xParameter == x && c.y1Parameter == y1 && (c.y2Parameter ?? 'Yok') == (y2 ?? 'Yok');
}

class _ChartSettingsSheetState extends State<ChartSettingsSheet> {
  static const Color kPrimary = Color(0xFF00897B);

  static const List<ChartPreset> presets = [
    ChartPreset('Güç + Işınım', y1: 'Güç', y2: 'Işınım'),
    ChartPreset('Panel + Ortam sıcaklığı', y1: 'Panel Sıcaklığı', y2: 'Ortam Sıcaklığı'),
    ChartPreset('Gerilim + Akım', y1: 'Gerilim', y2: 'Akım'),
    ChartPreset('Güç – Işınım ilişkisi', x: 'Işınım', y1: 'Güç'),
  ];

  ChartConfig get config => widget.config;
  bool get _isRelation => config.xParameter != 'Zaman';
  bool get _hasY2 => config.y2Parameter != null && config.y2Parameter != 'Yok';

  void _update(VoidCallback change) {
    setState(change);
    widget.onConfigChanged(config);
  }

  /// İkinci serinin rengi birincininkiyle aynıysa ayırt edilebilir bir renk seçer.
  void _ensureDistinctY2Color() {
    if (!_hasY2) return;
    if (config.y2Color == null || config.y2Color == config.y1Color) {
      config.y2Color = config.y1Color == Colors.blue ? Colors.orange : Colors.blue;
    }
  }

  void _applyPreset(ChartPreset p) => _update(() {
        config.xParameter = p.x;
        config.y1Parameter = p.y1;
        config.y2Parameter = p.y2;
        if (p.y2 == null) config.isNormalized = false;
        _ensureDistinctY2Color();
      });

  void _setRelation(bool relation) {
    if (relation == _isRelation) return;
    _update(() {
      if (relation) {
        // İlişki grafiği: tek Y, X bir ölçüm
        config.xParameter = config.y1Parameter == 'Işınım' ? 'Güç' : 'Işınım';
        config.y2Parameter = null;
        config.isNormalized = false;
      } else {
        config.xParameter = 'Zaman';
      }
    });
  }

  /// Zaman grafiğinde seri çipine dokunma: en fazla iki seri, en az bir seri.
  void _toggleSeries(String p) => _update(() {
        if (config.y1Parameter == p) {
          if (!_hasY2) return; // en az bir seri kalmalı
          config.y1Parameter = config.y2Parameter!;
          config.y1Color = config.y2Color ?? config.y1Color;
          config.y2Parameter = null;
          config.isNormalized = false;
        } else if (config.y2Parameter == p) {
          config.y2Parameter = null;
          config.isNormalized = false;
        } else {
          config.y2Parameter = p; // ikinci seri yoksa eklenir, varsa değiştirilir
          _ensureDistinctY2Color();
        }
      });

  @override
  Widget build(BuildContext context) {
    final bool isDark = Theme.of(context).brightness == Brightness.dark;
    final Color titleColor = isDark ? const Color(0xFFE0E0E0) : const Color(0xFF263238);

    // Arka plan Material olmalı: Gelişmiş bölümündeki ListTile'lar dokunma
    // efektlerini en yakın Material üzerine çizer (renkli Container bunu gizler).
    return Material(
      color: Theme.of(context).cardColor,
      elevation: 12,
      shadowColor: Colors.black.withValues(alpha: isDark ? 0.6 : 0.3),
      borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      clipBehavior: Clip.antiAlias,
      child: Container(
      padding: EdgeInsets.only(
        left: 24,
        right: 24,
        top: 20,
        bottom: MediaQuery.of(context).viewInsets.bottom + 28,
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
                Text('Grafik Ayarları',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: titleColor)),
                IconButton(
                  onPressed: widget.onClose ?? () => Navigator.pop(context),
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
            const Divider(height: 24),

            // 1. Grafik türü
            _sectionTitle('Grafik türü', titleColor),
            SizedBox(
              width: double.infinity,
              child: SegmentedButton<bool>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: false, icon: Icon(Icons.show_chart_rounded), label: Text('Zaman')),
                  ButtonSegment(value: true, icon: Icon(Icons.scatter_plot_rounded), label: Text('İlişki')),
                ],
                selected: {_isRelation},
                onSelectionChanged: (s) => _setRelation(s.first),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              _isRelation
                  ? 'İki ölçümün birbirine göre değişimini nokta bulutu olarak gösterir.'
                  : 'Seçilen ölçümlerin zaman içindeki değişimini gösterir.',
              style: const TextStyle(fontSize: 12, color: Colors.grey),
            ),
            const SizedBox(height: 20),

            // 2. Hazır kalıplar
            _sectionTitle('Hazır', titleColor),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final p in presets)
                  ChoiceChip(
                    label: Text(p.label),
                    avatar: Icon(p.x == 'Zaman' ? Icons.show_chart_rounded : Icons.scatter_plot_rounded, size: 18),
                    showCheckmark: false,
                    selected: p.matches(config),
                    selectedColor: kPrimary.withValues(alpha: 0.18),
                    onSelected: (_) => _applyPreset(p),
                  ),
              ],
            ),
            const SizedBox(height: 20),

            // 3. Ölçümler
            if (!_isRelation) ...[
              _sectionTitle('Ölçümler (en fazla 2)', titleColor),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final p in ChartUtils.yAxisOptions)
                    FilterChip(
                      label: Text(_label(p)),
                      showCheckmark: false,
                      avatar: _seriesDot(p),
                      selected: p == config.y1Parameter || p == config.y2Parameter,
                      selectedColor: _seriesColor(p)?.withValues(alpha: 0.16),
                      onSelected: (_) => _toggleSeries(p),
                    ),
                ],
              ),
            ] else ...[
              _sectionTitle('Yatay eksen (X)', titleColor),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final p in ChartUtils.yAxisOptions)
                    ChoiceChip(
                      label: Text(_label(p)),
                      showCheckmark: false,
                      selected: config.xParameter == p,
                      selectedColor: kPrimary.withValues(alpha: 0.18),
                      onSelected: (_) => _update(() {
                        if (config.y1Parameter == p) config.y1Parameter = config.xParameter;
                        config.xParameter = p;
                      }),
                    ),
                ],
              ),
              const SizedBox(height: 16),
              _sectionTitle('Dikey eksen (Y)', titleColor),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final p in ChartUtils.yAxisOptions.where((p) => p != config.xParameter))
                    ChoiceChip(
                      label: Text(_label(p)),
                      showCheckmark: false,
                      selected: config.y1Parameter == p,
                      selectedColor: config.y1Color.withValues(alpha: 0.18),
                      onSelected: (_) => _update(() => config.y1Parameter = p),
                    ),
                ],
              ),
            ],
            const SizedBox(height: 20),

            // 4. Renkler
            _sectionTitle('Renk', titleColor),
            _colorRow(config.y1Parameter, config.y1Color, (c) => _update(() {
                  config.y1Color = c;
                  _ensureDistinctY2Color();
                })),
            if (_hasY2 && !_isRelation) ...[
              const SizedBox(height: 10),
              _colorRow(config.y2Parameter!, config.y2Color ?? Colors.blue,
                  (c) => _update(() => config.y2Color = c)),
            ],

            // 5. Gelişmiş
            if (_hasY2 && !_isRelation)
              Theme(
                data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
                child: ExpansionTile(
                  tilePadding: EdgeInsets.zero,
                  childrenPadding: EdgeInsets.zero,
                  initiallyExpanded: config.isNormalized,
                  title: Text('Gelişmiş',
                      style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: titleColor)),
                  children: [
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Değerleri normalize et', style: TextStyle(fontSize: 14)),
                      subtitle: const Text(
                        'İki eğriyi 0–1 arasına ölçekleyerek yalnızca şekillerini kıyaslar. '
                        'Birimler farklıysa grafik zaten sağda ikinci eksen kullanır.',
                        style: TextStyle(fontSize: 12, color: Colors.grey),
                      ),
                      value: config.isNormalized,
                      activeThumbColor: kPrimary,
                      onChanged: (val) => _update(() => config.isNormalized = val),
                    ),
                  ],
                ),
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
                child: const Text('Tamam', style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
              ),
            ),
          ],
        ),
      ),
      ),
    );
  }

  static String _label(String p) {
    final unit = ChartUtils.getUnit(p);
    return unit.isEmpty ? p : '$p · $unit';
  }

  Color? _seriesColor(String p) {
    if (p == config.y1Parameter) return config.y1Color;
    if (p == config.y2Parameter) return config.y2Color ?? Colors.blue;
    return null;
  }

  Widget? _seriesDot(String p) {
    final c = _seriesColor(p);
    if (c == null) return null;
    return Container(width: 10, height: 10, decoration: BoxDecoration(color: c, shape: BoxShape.circle));
  }

  Widget _sectionTitle(String text, Color color) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Text(text, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: color)),
      );

  Widget _colorRow(String series, Color selected, ValueChanged<Color> onPick) {
    return Row(
      children: [
        SizedBox(width: 120, child: Text(series, style: const TextStyle(fontSize: 13), overflow: TextOverflow.ellipsis)),
        Expanded(
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final name in ChartUtils.colorOptions)
                Builder(builder: (context) {
                  final c = ChartUtils.getColorFromName(name);
                  final bool isSel = c.toARGB32() == selected.toARGB32();
                  return Tooltip(
                    message: '$series: $name',
                    child: InkResponse(
                      onTap: () => onPick(c),
                      radius: 18,
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 150),
                        width: 26,
                        height: 26,
                        decoration: BoxDecoration(
                          color: c,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: isSel ? Theme.of(context).colorScheme.onSurface : Colors.transparent,
                            width: 2.5,
                          ),
                        ),
                        child: isSel ? const Icon(Icons.check_rounded, size: 16, color: Colors.white) : null,
                      ),
                    ),
                  );
                }),
            ],
          ),
        ),
      ],
    );
  }
}
