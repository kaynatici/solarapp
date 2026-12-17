import 'package:flutter/material.dart';

import '../models/expected_production.dart' show ExpectedModel;
import '../models/performance.dart';
import '../models/report_constants.dart' show panelWallClock;
import '../utils/unit_format.dart';
import 'live/live_cards.dart';

/// Gerçek ve beklenen üretimi karşılaştıran kart.
class PerformanceCard extends StatelessWidget {
  final PerformanceState state;
  final Future<void> Function()? onResetCalibration;

  /// Ayarlar'daki "Güç Düşüşü Uyarısı": kapalıysa düşük verim uyarısı gizlenir.
  final bool showLowWarning;

  const PerformanceCard({super.key, required this.state, this.onResetCalibration, this.showLowWarning = true});

  static Color ratioColor(double r) {
    if (r < PerformanceState.lowRatio) return Colors.red.shade600;
    if (r < 0.9) return Colors.orange.shade700;
    return Colors.green.shade600;
  }

  @override
  Widget build(BuildContext context) {
    if (state.status == PerformanceStatus.noData) return const SizedBox.shrink();
    final textColor = liveAccentColor(context);
    final subColor = textColor;

    return SizedBox(
      width: double.infinity,
      child: UiSectionCard(
        icon: Icons.auto_graph_rounded,
        title: 'Verim (Gerçek / Beklenen)',
        textColor: textColor,
        trailing: onResetCalibration != null && state.status == PerformanceStatus.ready
            ? IconButton(
                tooltip: 'Kalibrasyonu sıfırla',
                icon: Icon(Icons.restart_alt_rounded, color: textColor),
                visualDensity: VisualDensity.compact,
                onPressed: () => _confirmReset(context),
              )
            : null,
        children: [
          if (state.status == PerformanceStatus.calibrating) ..._calibrating(textColor, subColor),
          if (state.status == PerformanceStatus.ready) ..._ready(textColor, subColor),
        ],
      ),
    );
  }

  List<Widget> _calibrating(Color textColor, Color subColor) {
    final total = state.calibrationRequired <= 0 ? 1 : state.calibrationRequired;
    final p = (state.calibrationHours / total).clamp(0.0, 1.0);
    return [
      Text(
        'Panelin normal üretimi öğreniliyor',
        style: TextStyle(color: textColor, fontWeight: FontWeight.bold, fontSize: kUiFontSize),
      ),
      const SizedBox(height: 12),
      LinearProgressIndicator(
        value: p,
        minHeight: 8,
        borderRadius: BorderRadius.circular(4),
        color: kLivePrimary,
        backgroundColor: kLivePrimary.withValues(alpha: 0.2),
      ),
      const SizedBox(height: 12),
      Text(
        '${state.calibrationHours} / ${state.calibrationRequired} güneşli saat. '
        'Bu sürede panelin temiz ve gölgesiz olması en doğru sonucu verir.',
        style: TextStyle(color: subColor, fontSize: kUiFontSize),
      ),
    ];
  }

  List<Widget> _ready(Color textColor, Color subColor) {
    final last = state.lastHour;
    final today = state.todayRatio;
    final recent = state.hours.where((h) => h.ratio != null).toList();
    final shown = recent.length > 12 ? recent.sublist(recent.length - 12) : recent;
    final low = showLowWarning ? state.lowEfficiencyRatio : null;
    return [
      if (low != null) ...[
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: Colors.red.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: Colors.red.withValues(alpha: 0.5)),
          ),
          child: Row(
            children: [
              Icon(Icons.warning_amber_rounded, color: Colors.red.shade600),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Son ${ExpectedModel.ardisikSaat} saattir üretim beklenenin %${(low * 100).round()}\'i. '
                  'Panel kirli, gölgede veya hizası bozuk olabilir.',
                  style: TextStyle(color: Colors.red.shade400, fontSize: kUiFontSize),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
      ],
      if (last == null)
        Text(
          'Henüz karşılaştırılacak saat yok.',
          style: TextStyle(color: subColor, fontSize: kUiFontSize),
        )
      else
        UiGrid(
          columns: 3,
          children: [
            UiField(label: 'Son saat (gerçek)', value: powerDisplay(last.actualW!).toString(), color: textColor),
            UiField(label: 'Beklenen', value: powerDisplay(last.expectedW!).toString(), color: textColor),
            UiField(label: 'Oran', value: '%${(last.ratio! * 100).round()}', color: textColor),
          ],
        ),
      if (today != null) ...[
        const SizedBox(height: 16),
        Text(
          'Bugün güneşli saatlerde: %${(today * 100).round()}',
          style: TextStyle(color: textColor, fontWeight: FontWeight.bold, fontSize: kUiFontSize),
        ),
      ],
      if (shown.isNotEmpty) ...[
        const SizedBox(height: 12),
        SizedBox(
          height: 48,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (final h in shown)
                Expanded(
                  child: Tooltip(
                    message:
                        '${panelWallClock(h.time).hour.toString().padLeft(2, '0')}:00  %${(h.ratio! * 100).round()}',
                    child: Container(
                      margin: const EdgeInsets.symmetric(horizontal: 2),
                      height: 48 * h.ratio!.clamp(0.05, 1.2) / 1.2,
                      decoration: BoxDecoration(color: ratioColor(h.ratio!), borderRadius: BorderRadius.circular(3)),
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 4),
        const SizedBox(height: 4),
        Text(
          'Son ${shown.length} saat',
          style: TextStyle(color: subColor, fontSize: kUiFontSize),
        ),
      ],
    ];
  }

  Future<void> _confirmReset(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Kalibrasyon sıfırlansın mı?'),
        content: const Text(
          'Paneli temizlediyseniz veya donanımı değiştirdiyseniz kullanın. '
          'Beklenen üretim sonraki güneşli saatlerden yeniden öğrenilir.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Vazgeç')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Sıfırla')),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    try {
      await onResetCalibration!();
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Kalibrasyon sıfırlandı.')));
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(e.toString()), backgroundColor: Colors.red.shade700));
      }
    }
  }
}
