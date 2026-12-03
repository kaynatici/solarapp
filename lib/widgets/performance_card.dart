import 'package:flutter/material.dart';

import '../models/expected_production.dart' show ExpectedModel;
import '../models/performance.dart';
import '../models/report_constants.dart' show panelWallClock;
import '../utils/unit_format.dart';

/// Gerçek ve beklenen üretimi karşılaştıran kart.
class PerformanceCard extends StatelessWidget {
  final PerformanceState state;
  final Future<void> Function()? onResetCalibration;

  const PerformanceCard({super.key, required this.state, this.onResetCalibration});

  static Color ratioColor(double r) {
    if (r < PerformanceState.lowRatio) return Colors.red.shade600;
    if (r < 0.9) return Colors.orange.shade700;
    return Colors.green.shade600;
  }

  @override
  Widget build(BuildContext context) {
    if (state.status == PerformanceStatus.noData) return const SizedBox.shrink();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final textColor = isDark ? const Color(0xFFE0E0E0) : const Color(0xFF263238);
    final subColor = isDark ? Colors.grey[400]! : Colors.grey[600]!;

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 16),
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Theme.of(context).cardColor,
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(color: Colors.black.withValues(alpha: isDark ? 0.2 : 0.05), blurRadius: 12, offset: const Offset(0, 4)),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.insights_rounded, color: Color(0xFF00897B)),
              const SizedBox(width: 8),
              Expanded(
                child: Text('VERİM (GERÇEK / BEKLENEN)',
                    style: TextStyle(fontWeight: FontWeight.w800, color: textColor, letterSpacing: 0.5)),
              ),
              if (onResetCalibration != null && state.status == PerformanceStatus.ready)
                IconButton(
                  tooltip: 'Kalibrasyonu sıfırla',
                  icon: Icon(Icons.restart_alt_rounded, color: subColor),
                  onPressed: () => _confirmReset(context),
                ),
            ],
          ),
          const SizedBox(height: 12),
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
      Text('Panelin normal üretimi öğreniliyor',
          style: TextStyle(color: textColor, fontWeight: FontWeight.bold)),
      const SizedBox(height: 8),
      LinearProgressIndicator(value: p, minHeight: 8, borderRadius: BorderRadius.circular(4)),
      const SizedBox(height: 8),
      Text('${state.calibrationHours} / ${state.calibrationRequired} güneşli saat. '
          'Bu sürede panelin temiz ve gölgesiz olması en doğru sonucu verir.',
          style: TextStyle(color: subColor, fontSize: 13)),
    ];
  }

  List<Widget> _ready(Color textColor, Color subColor) {
    final last = state.lastHour;
    final today = state.todayRatio;
    final recent = state.hours.where((h) => h.ratio != null).toList();
    final shown = recent.length > 12 ? recent.sublist(recent.length - 12) : recent;
    final low = state.lowEfficiencyRatio;
    return [
      if (low != null) ...[
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: Colors.red.withValues(alpha: 0.1),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            children: [
              Icon(Icons.warning_amber_rounded, color: Colors.red.shade600),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Son ${ExpectedModel.ardisikSaat} saattir üretim beklenenin %${(low * 100).round()}\'i. '
                  'Panel kirli, gölgede veya hizası bozuk olabilir.',
                  style: TextStyle(color: Colors.red.shade700, fontSize: 13, fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
      ],
      if (last == null)
        Text('Henüz karşılaştırılacak saat yok.', style: TextStyle(color: subColor))
      else
        Row(
          children: [
            Expanded(child: _metric('Son saat (gerçek)', powerDisplay(last.actualW!).toString(), textColor, subColor)),
            Expanded(child: _metric('Beklenen', powerDisplay(last.expectedW!).toString(), textColor, subColor)),
            Expanded(
              child: _metric('Oran', '%${(last.ratio! * 100).round()}', ratioColor(last.ratio!), subColor),
            ),
          ],
        ),
      if (today != null) ...[
        const SizedBox(height: 12),
        Text('Bugün güneşli saatlerde: %${(today * 100).round()}',
            style: TextStyle(color: ratioColor(today), fontWeight: FontWeight.bold)),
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
                    message: '${panelWallClock(h.time).hour.toString().padLeft(2, '0')}:00  %${(h.ratio! * 100).round()}',
                    child: Container(
                      margin: const EdgeInsets.symmetric(horizontal: 2),
                      height: 48 * h.ratio!.clamp(0.05, 1.2) / 1.2,
                      decoration: BoxDecoration(
                        color: ratioColor(h.ratio!),
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 4),
        Text('Son ${shown.length} saat', style: TextStyle(color: subColor, fontSize: 11)),
      ],
    ];
  }

  Widget _metric(String label, String value, Color valueColor, Color subColor) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: TextStyle(color: subColor, fontSize: 12)),
          const SizedBox(height: 4),
          Text(value, style: TextStyle(color: valueColor, fontSize: 18, fontWeight: FontWeight.w800)),
        ],
      );

  Future<void> _confirmReset(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Kalibrasyon sıfırlansın mı?'),
        content: const Text(
            'Paneli temizlediyseniz veya donanımı değiştirdiyseniz kullanın. '
            'Beklenen üretim sonraki güneşli saatlerden yeniden öğrenilir.'),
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
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.toString()), backgroundColor: Colors.red.shade700));
      }
    }
  }
}
