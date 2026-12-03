import 'dart:async';

import 'package:flutter/material.dart';

import '../../utils/chart_utils.dart';
import '../../utils/unit_format.dart';
import '../animated_counter.dart';

const Color kLivePrimary = Color(0xFF00897B);

BoxDecoration liveCardDecoration(BuildContext context) {
  final bool isDark = Theme.of(context).brightness == Brightness.dark;
  return BoxDecoration(
    color: Theme.of(context).cardColor,
    borderRadius: BorderRadius.circular(24),
    boxShadow: [
      BoxShadow(
        color: Colors.black.withValues(alpha: isDark ? 0.2 : 0.04),
        blurRadius: 20,
        offset: const Offset(0, 10),
      ),
    ],
  );
}

Color liveTextColor(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark ? const Color(0xFFE0E0E0) : const Color(0xFF263238);

const Color _muted = Color(0xFF78909C);

/// Sistem durumu tek satırda: ne olduğu ve son verinin ne zaman geldiği.
enum LiveState { live, delayed, noData, night, offline, error }

class LiveStatusStrip extends StatefulWidget {
  final LiveState state;
  final DateTime? lastDataTime;
  final String? detail;
  final DateTime Function() clock;

  const LiveStatusStrip({super.key, required this.state, required this.lastDataTime, this.detail, required this.clock});

  static String titleOf(LiveState s) => switch (s) {
    LiveState.live => 'Canlı',
    LiveState.delayed => 'Veri gecikiyor',
    LiveState.noData => 'Cihazdan veri gelmiyor',
    LiveState.night => 'Gece · üretim yok',
    LiveState.offline => 'Bağlantı yok',
    LiveState.error => 'Bağlantı hatası',
  };

  static Color colorOf(LiveState s) => switch (s) {
    LiveState.live => kLivePrimary,
    LiveState.delayed => Colors.orange,
    LiveState.noData || LiveState.offline || LiveState.error => Colors.red,
    LiveState.night => const Color(0xFF5C6BC0),
  };

  @override
  State<LiveStatusStrip> createState() => _LiveStatusStripState();
}

class _LiveStatusStripState extends State<LiveStatusStrip> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    // "son veri X sn önce" metni akarken yalnızca bu şerit yeniden çizilir
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = LiveStatusStrip.colorOf(widget.state);
    final last = widget.lastDataTime;
    final parts = <String>[
      if (last != null)
        'son veri ${ChartUtils.relativeTime(last, widget.clock())} (${ChartUtils.formatTimeOnly(last)})',
      if (widget.detail != null) widget.detail!,
    ];

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
      decoration: liveCardDecoration(context).copyWith(
        color: Color.alphaBlend(color.withValues(alpha: 0.08), Theme.of(context).cardColor),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Row(
        children: [
          _Dot(color: color, pulse: widget.state == LiveState.live),
          const SizedBox(width: 12),
          Expanded(
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: LiveStatusStrip.titleOf(widget.state),
                    style: TextStyle(color: color, fontWeight: FontWeight.w800, fontSize: 15),
                  ),
                  if (parts.isNotEmpty)
                    TextSpan(
                      text: '  ·  ${parts.join('  ·  ')}',
                      style: TextStyle(color: liveTextColor(context).withValues(alpha: 0.7), fontSize: 13),
                    ),
                ],
              ),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}

class _Dot extends StatefulWidget {
  final Color color;
  final bool pulse;
  const _Dot({required this.color, required this.pulse});

  @override
  State<_Dot> createState() => _DotState();
}

class _DotState extends State<_Dot> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1600));

  @override
  void initState() {
    super.initState();
    if (widget.pulse) _c.repeat();
  }

  @override
  void didUpdateWidget(covariant _Dot old) {
    super.didUpdateWidget(old);
    if (widget.pulse && !_c.isAnimating) {
      _c.repeat();
    } else if (!widget.pulse && _c.isAnimating) {
      _c.stop();
      _c.value = 0;
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 18,
      height: 18,
      child: AnimatedBuilder(
        animation: _c,
        builder: (context, _) => Stack(
          alignment: Alignment.center,
          children: [
            if (widget.pulse)
              Container(
                width: 8 + 10 * _c.value,
                height: 8 + 10 * _c.value,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: widget.color.withValues(alpha: 0.35 * (1 - _c.value)),
                ),
              ),
            Container(
              width: 9,
              height: 9,
              decoration: BoxDecoration(shape: BoxShape.circle, color: widget.color),
            ),
          ],
        ),
      ),
    );
  }
}

/// "↑ +0.12 W · 10 dk" biçiminde değişim etiketi.
class DeltaLabel extends StatelessWidget {
  final double? delta;
  final int decimals;
  final String unit;
  final bool colored;

  const DeltaLabel({super.key, required this.delta, required this.decimals, this.unit = '', this.colored = false});

  @override
  Widget build(BuildContext context) {
    final d = delta;
    if (d == null) return const SizedBox.shrink();
    final rounded = double.parse(d.toStringAsFixed(decimals));
    final IconData icon;
    final Color color;
    if (rounded > 0) {
      icon = Icons.arrow_upward_rounded;
      color = colored ? Colors.green.shade600 : _muted;
    } else if (rounded < 0) {
      icon = Icons.arrow_downward_rounded;
      color = colored ? Colors.red.shade400 : _muted;
    } else {
      icon = Icons.remove_rounded;
      color = _muted;
    }
    final sign = rounded > 0 ? '+' : '';
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 13, color: color),
        const SizedBox(width: 2),
        Text(
          '$sign${rounded.toStringAsFixed(decimals)}${unit.isEmpty ? '' : ' $unit'} · 10 dk',
          style: TextStyle(fontSize: 11.5, color: color, fontWeight: FontWeight.w600),
        ),
      ],
    );
  }
}

class LiveIconBadge extends StatelessWidget {
  final IconData icon;
  const LiveIconBadge(this.icon, {super.key});

  @override
  Widget build(BuildContext context) {
    final bool isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.all(9),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF004D40) : const Color(0xFFE0F2F1),
        shape: BoxShape.circle,
      ),
      child: Icon(icon, color: kLivePrimary, size: 20),
    );
  }
}

Widget liveCardLabel(BuildContext context, String text) => Text(
  text,
  style: TextStyle(
    fontSize: 12,
    letterSpacing: 0.6,
    fontWeight: FontWeight.w700,
    color: liveTextColor(context).withValues(alpha: 0.75),
  ),
);

/// Şu anki güç, 10 dakikalık değişimi ve bugünün en yüksek gücü.
class PowerHeroCard extends StatelessWidget {
  final double watts;
  final double? deltaWatts;
  final double? peakWatts;
  final DateTime? peakTime;

  const PowerHeroCard({super.key, required this.watts, required this.deltaWatts, this.peakWatts, this.peakTime});

  @override
  Widget build(BuildContext context) {
    final q = livePowerDisplay(watts);
    String deltaText = '—';
    if (deltaWatts != null) {
      final dq = livePowerDisplay(deltaWatts!);
      final rounded = double.parse(dq.value.toStringAsFixed(dq.decimals));
      deltaText = '${rounded > 0 ? '+' : ''}${rounded.toStringAsFixed(dq.decimals)} ${dq.unit}';
    }
    final peak = peakWatts == null ? null : livePowerDisplay(peakWatts!);
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: liveCardDecoration(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const LiveIconBadge(Icons.bolt_rounded),
              const SizedBox(width: 12),
              Expanded(child: liveCardLabel(context, 'ŞU AN ÜRETİLEN GÜÇ')),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              AnimatedCounter(
                value: q.value,
                decimalPlaces: q.decimals,
                style: const TextStyle(fontSize: 40, fontWeight: FontWeight.w800, color: kLivePrimary, height: 1),
              ),
              const SizedBox(width: 6),
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text(
                  q.unit,
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w600,
                    color: kLivePrimary.withValues(alpha: 0.7),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          Row(
            children: [
              Expanded(
                child: LiveSubStat(label: '10 dk değişim', value: deltaText),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: LiveSubStat(
                  label: 'Bugün en yüksek',
                  value: peak?.toString() ?? '—',
                  suffix: peakTime == null ? null : ChartUtils.formatTimeOnly(peakTime!),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Bugünkü toplam enerji, bu saatin enerjisi ve bugünün kazancı.
class EnergyCard extends StatelessWidget {
  final double todayKwh;
  final double hourKwh;
  final double birimFiyat;

  const EnergyCard({super.key, required this.todayKwh, required this.hourKwh, required this.birimFiyat});

  static String formatTl(double tl) {
    if (tl > 0 && tl < 0.01) return '< 0.01 TL';
    return '${tl.toStringAsFixed(2)} TL';
  }

  @override
  Widget build(BuildContext context) {
    final today = energyDisplay(todayKwh, kwhDecimals: 3);
    final hour = energyDisplay(hourKwh, kwhDecimals: 3);
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: liveCardDecoration(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const LiveIconBadge(Icons.energy_savings_leaf_rounded),
              const SizedBox(width: 12),
              Expanded(child: liveCardLabel(context, 'BUGÜN ÜRETİLEN ENERJİ')),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              AnimatedCounter(
                value: today.value,
                decimalPlaces: today.decimals,
                style: const TextStyle(fontSize: 40, fontWeight: FontWeight.w800, color: kLivePrimary, height: 1),
              ),
              const SizedBox(width: 6),
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text(
                  today.unit,
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w600,
                    color: kLivePrimary.withValues(alpha: 0.7),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          Row(
            children: [
              Expanded(
                child: LiveSubStat(label: 'Bu saat', value: hour.toString()),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: LiveSubStat(label: 'Bugünkü kazanç', value: formatTl(todayKwh * birimFiyat)),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class LiveSubStat extends StatelessWidget {
  final String label;
  final String value;
  final String? suffix;
  const LiveSubStat({super.key, required this.label, required this.value, this.suffix});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(color: kLivePrimary.withValues(alpha: 0.07), borderRadius: BorderRadius.circular(14)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 11.5, color: _muted),
          ),
          const SizedBox(height: 2),
          Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: value,
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: liveTextColor(context)),
                ),
                if (suffix != null)
                  TextSpan(
                    text: '  $suffix',
                    style: const TextStyle(fontSize: 11.5, color: _muted),
                  ),
              ],
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }
}

/// Küçük ölçüm kartı: değer ve 10 dk'lık değişim.
class MiniMetricCard extends StatelessWidget {
  final String title;
  final String parameter;
  final double value;
  final double? delta;
  final int decimals;

  const MiniMetricCard({
    super.key,
    required this.title,
    required this.parameter,
    required this.value,
    required this.delta,
    required this.decimals,
  });

  @override
  Widget build(BuildContext context) {
    final unit = ChartUtils.getUnit(parameter);
    final bool compact = MediaQuery.sizeOf(context).width < 600;
    return Container(
      width: double.infinity,
      padding: compact ? const EdgeInsets.fromLTRB(12, 12, 10, 12) : const EdgeInsets.fromLTRB(16, 14, 14, 14),
      decoration: liveCardDecoration(context).copyWith(borderRadius: BorderRadius.circular(20)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 12.5, color: _muted, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 4),
          SizedBox(
            height: 30,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                '${value.toStringAsFixed(decimals)} $unit',
                key: ValueKey('metric_$parameter'),
                style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: liveTextColor(context)),
              ),
            ),
          ),
          const SizedBox(height: 4),
          SizedBox(
            height: 16,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: DeltaLabel(delta: delta, decimals: decimals),
            ),
          ),
        ],
      ),
    );
  }
}
