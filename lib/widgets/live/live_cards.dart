import 'dart:async';

import 'package:flutter/material.dart';

import '../../utils/chart_utils.dart';
import '../../utils/unit_format.dart';
import '../animated_counter.dart';

// ---------------------------------------------------------------------------
// Ortak görünüm (Raporlar sayfasıyla aynı): koyu/açık kart, tek yazı boyu ve
// tek yazı rengi; yeşil yalnızca simgelerde ve seçili düğmelerde.
// ---------------------------------------------------------------------------

const Color kLivePrimary = Color(0xFF00897B);

/// Sayfadaki tüm yazıların boyu (büyük ana değerler hariç).
const double kUiFontSize = 15;

bool _isDark(BuildContext context) => Theme.of(context).brightness == Brightness.dark;

Color liveTextColor(BuildContext context) => _isDark(context) ? const Color(0xFFE0E0E0) : const Color(0xFF263238);

/// Değer kutularının zemini (Raporlar'daki açılır kutularla aynı).
Color uiFieldColor(BuildContext context) => _isDark(context) ? const Color(0xFF2A2A2A) : const Color(0xFFF5F7F7);

Color uiBorderColor(BuildContext context) => _isDark(context) ? Colors.grey.shade800 : Colors.grey.shade300;

/// Anlık sayfadaki kart yazılarının rengi (teal; koyu temada okunur tonu).
Color liveAccentColor(BuildContext context) => _isDark(context) ? const Color(0xFF4DB6AC) : const Color(0xFF00796B);

/// Sistem durumu kutucuklarının durumu: çalışıyor (teal), uyarı (turuncu), sorun (kırmızı).
enum UiStatus { ok, warn, bad }

Color uiStatusColor(BuildContext context, UiStatus s) => switch (s) {
  UiStatus.ok => liveAccentColor(context),
  UiStatus.warn => _isDark(context) ? Colors.orange.shade300 : Colors.orange.shade800,
  UiStatus.bad => _isDark(context) ? Colors.red.shade300 : Colors.red.shade700,
};

TextStyle uiText(BuildContext context, {bool bold = false, Color? color}) => TextStyle(
  fontSize: kUiFontSize,
  color: color ?? liveTextColor(context),
  fontWeight: bold ? FontWeight.bold : FontWeight.normal,
);

BoxDecoration liveCardDecoration(BuildContext context) {
  return BoxDecoration(
    color: Theme.of(context).cardColor,
    borderRadius: BorderRadius.circular(24),
    boxShadow: [
      BoxShadow(
        color: Colors.black.withValues(alpha: _isDark(context) ? 0.2 : 0.03),
        blurRadius: 15,
        offset: const Offset(0, 5),
      ),
    ],
  );
}

BoxDecoration uiFieldDecoration(BuildContext context) => BoxDecoration(
  color: uiFieldColor(context),
  borderRadius: BorderRadius.circular(14),
  border: Border.all(color: uiBorderColor(context)),
);

/// Başlıklı kart: solda yeşil simge, kalın başlık, isteğe bağlı sağ öğe.
class UiSectionCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final Widget? trailing;
  final List<Widget> children;

  /// Başlık rengi; verilmezse sayfanın ortak yazı rengi.
  final Color? textColor;

  const UiSectionCard({
    super.key,
    required this.icon,
    required this.title,
    this.trailing,
    required this.children,
    this.textColor,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(24),
      decoration: liveCardDecoration(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, color: kLivePrimary, size: 24),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: uiText(context, bold: true, color: textColor),
                ),
              ),
              ?trailing,
            ],
          ),
          const SizedBox(height: 20),
          ...children,
        ],
      ),
    );
  }
}

/// Üstte etiket, altında çerçeveli kutu içinde değer.
class UiField extends StatelessWidget {
  final String label;
  final String value;
  final String? detail;
  final IconData? icon;

  /// Yazı rengi; verilmezse sayfanın ortak yazı rengi.
  final Color? color;

  const UiField({super.key, required this.label, required this.value, this.detail, this.icon, this.color});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: uiText(context, color: color),
        ),
        const SizedBox(height: 8),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          decoration: uiFieldDecoration(context),
          child: Row(
            children: [
              if (icon != null) ...[Icon(icon, color: kLivePrimary, size: 18), const SizedBox(width: 10)],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      value,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: uiText(context, bold: true, color: color),
                    ),
                    if (detail != null) ...[
                      const SizedBox(height: 2),
                      Text(
                        detail!,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: uiText(context, color: color),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Öğeleri eşit genişlikte sütunlara dizer; dar ekranda en fazla 2 sütun.
class UiGrid extends StatelessWidget {
  final int columns;
  final List<Widget> children;
  final double gap;

  const UiGrid({super.key, required this.columns, required this.children, this.gap = 16});

  static int columnsFor(double width, int wanted) {
    if (width < 280) return 1;
    if (width < 500 && wanted > 2) return 2;
    return wanted;
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, c) {
        final n = columnsFor(c.maxWidth, columns);
        final w = (c.maxWidth - gap * (n - 1)) / n;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [for (final child in children) SizedBox(width: w, child: child)],
        );
      },
    );
  }
}

/// Seçilebilir kutucuk (Raporlar'daki Aylık / Mevsimlik gibi).
class UiChoiceChip extends StatelessWidget {
  final String label;
  final bool selected;
  final IconData? icon;
  final ValueChanged<bool>? onSelected;

  const UiChoiceChip({super.key, required this.label, required this.selected, this.icon, this.onSelected});

  @override
  Widget build(BuildContext context) {
    final enabled = onSelected != null;
    final fg = selected ? Colors.white : liveTextColor(context).withValues(alpha: enabled ? 1 : 0.45);
    return Material(
      color: selected ? kLivePrimary : uiFieldColor(context),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(color: selected ? kLivePrimary : uiBorderColor(context)),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: enabled ? () => onSelected!(!selected) : null,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (selected)
                const Padding(
                  padding: EdgeInsets.only(right: 8),
                  child: Icon(Icons.check, color: Colors.white, size: 18),
                )
              else if (icon != null)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: Icon(icon, color: fg, size: 18),
                ),
              Text(
                label,
                style: TextStyle(fontSize: kUiFontSize, color: fg),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Geniş yeşil düğme (Raporlar'daki "Raporu Hesapla" gibi).
class UiPrimaryButton extends StatelessWidget {
  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;

  const UiPrimaryButton({super.key, required this.label, this.icon, this.onPressed});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      child: ElevatedButton.icon(
        onPressed: onPressed,
        icon: icon == null ? const SizedBox.shrink() : Icon(icon, size: 20),
        label: Text(
          label,
          style: const TextStyle(fontSize: kUiFontSize, fontWeight: FontWeight.bold),
        ),
        style: ElevatedButton.styleFrom(
          backgroundColor: kLivePrimary,
          foregroundColor: Colors.white,
          elevation: 0,
          padding: const EdgeInsets.symmetric(vertical: 18),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Anlık sayfa kartları
// ---------------------------------------------------------------------------

enum LiveState { live, delayed, noData, night, offline, error }

/// Sistem durumu kutucukları: İnternet, Firebase, Veri Akışı, Offline Mod.
class LiveStatusCard extends StatefulWidget {
  final LiveState state;
  final bool isOffline;
  final DateTime? lastDataTime;
  final String? detail;
  final DateTime Function() clock;

  const LiveStatusCard({
    super.key,
    required this.state,
    required this.isOffline,
    required this.lastDataTime,
    this.detail,
    required this.clock,
  });

  /// Veri Akışı kutucuğunun ana metni.
  static String flowTitle(LiveState s) => switch (s) {
    LiveState.live => 'Aktif',
    LiveState.delayed => 'Gecikiyor',
    LiveState.noData => 'Veri gelmiyor',
    LiveState.night => 'Gece · üretim yok',
    LiveState.offline => 'Bağlantı yok',
    LiveState.error => 'Bağlantı hatası',
  };

  /// Veri Akışı kutucuğunun durumu.
  static UiStatus flowStatus(LiveState s) => switch (s) {
    LiveState.live || LiveState.night => UiStatus.ok,
    LiveState.delayed => UiStatus.warn,
    LiveState.noData || LiveState.offline || LiveState.error => UiStatus.bad,
  };

  @override
  State<LiveStatusCard> createState() => _LiveStatusCardState();
}

class _LiveStatusCardState extends State<LiveStatusCard> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    // "X sn önce" metni akarken yalnızca bu kart yeniden çizilir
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
    final s = widget.state;
    final last = widget.lastDataTime;
    final hasError = s == LiveState.error;
    final flow = [
      LiveStatusCard.flowTitle(s),
      if (last != null && s != LiveState.offline && s != LiveState.error) ChartUtils.relativeTime(last, widget.clock()),
    ].join(' · ');

    return UiSectionCard(
      icon: Icons.monitor_heart_outlined,
      title: 'Sistem Durumu',
      textColor: liveAccentColor(context),
      children: [
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            _StatusChip(
              icon: widget.isOffline ? Icons.wifi_off_rounded : Icons.wifi_rounded,
              status: widget.isOffline ? UiStatus.bad : UiStatus.ok,
              label: 'İnternet',
              value: widget.isOffline ? 'Bağlı değil' : 'Bağlı',
            ),
            _StatusChip(
              icon: hasError ? Icons.cloud_off_outlined : Icons.cloud_done_outlined,
              status: hasError ? UiStatus.bad : (widget.isOffline ? UiStatus.warn : UiStatus.ok),
              label: 'Firebase',
              value: hasError ? 'Hata' : (widget.isOffline ? 'Kapalı' : 'Aktif'),
            ),
            _StatusChip(
              icon: s == LiveState.night ? Icons.nightlight_round : Icons.sensors_rounded,
              status: LiveStatusCard.flowStatus(s),
              label: 'Veri Akışı',
              value: flow,
            ),
            _StatusChip(
              icon: Icons.cloud_off_outlined,
              status: widget.isOffline ? UiStatus.warn : UiStatus.ok,
              label: 'Offline Mod',
              value: widget.isOffline ? 'Açık' : 'Kapalı',
            ),
          ],
        ),
        if (widget.detail != null) ...[
          const SizedBox(height: 14),
          Text(
            widget.detail!,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: uiText(context, color: uiStatusColor(context, UiStatus.bad)),
          ),
        ],
      ],
    );
  }
}

/// Durum kutucuğu: yazı, simge, çerçeve ve zemin duruma göre renklenir.
class _StatusChip extends StatelessWidget {
  final IconData icon;
  final UiStatus status;
  final String label;
  final String value;

  const _StatusChip({required this.icon, required this.status, required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    final c = uiStatusColor(context, status);
    return Container(
      key: ValueKey('status_${label}_${status.name}'),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: c.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: c.withValues(alpha: 0.55)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: c, size: 20),
          const SizedBox(width: 10),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(label, style: uiText(context, color: c)),
              Text(value, style: uiText(context, bold: true, color: c)),
            ],
          ),
        ],
      ),
    );
  }
}

/// Simgeli büyük kart: tek büyük değer ve altında iki küçük bilgi.
class _HeroCard extends StatelessWidget {
  final IconData icon;
  final String label;
  final ({double value, int decimals, String unit}) main;
  final List<(String, String)> subs;

  const _HeroCard({required this.icon, required this.label, required this.main, required this.subs});

  @override
  Widget build(BuildContext context) {
    final text = liveAccentColor(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(24),
      decoration: liveCardDecoration(context),
      child: Column(
        children: [
          Container(
            width: 52,
            height: 52,
            decoration: BoxDecoration(color: kLivePrimary.withValues(alpha: 0.15), shape: BoxShape.circle),
            child: Icon(icon, color: kLivePrimary, size: 26),
          ),
          const SizedBox(height: 14),
          Text(label, style: uiText(context, color: text)),
          const SizedBox(height: 8),
          Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              AnimatedCounter(
                value: main.value,
                decimalPlaces: main.decimals,
                style: TextStyle(fontSize: 40, fontWeight: FontWeight.bold, color: text, height: 1),
              ),
              const SizedBox(width: 6),
              Padding(
                padding: const EdgeInsets.only(bottom: 3),
                child: Text(main.unit, style: TextStyle(fontSize: 18, color: text)),
              ),
            ],
          ),
          const SizedBox(height: 18),
          Divider(height: 1, color: uiBorderColor(context)),
          const SizedBox(height: 14),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final s in subs)
                Expanded(
                  child: Column(
                    children: [
                      Text(
                        s.$1,
                        textAlign: TextAlign.center,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: uiText(context, color: text),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        s.$2,
                        textAlign: TextAlign.center,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: uiText(context, bold: true, color: text),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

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
    final peakText = peak == null
        ? '—'
        : (peakTime == null ? peak.toString() : '$peak · ${ChartUtils.formatTimeOnly(peakTime!)}');
    return _HeroCard(
      icon: Icons.bolt_rounded,
      label: 'Üretilen Güç',
      main: (value: q.value, decimals: q.decimals, unit: q.unit),
      subs: [('10 dk değişim', deltaText), ('Bugün en yüksek', peakText)],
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
    return _HeroCard(
      icon: Icons.energy_savings_leaf_outlined,
      label: 'Bugün Üretilen Enerji',
      main: (value: today.value, decimals: today.decimals, unit: today.unit),
      subs: [('Bu saat', hour.toString()), ('Bugünkü kazanç', formatTl(todayKwh * birimFiyat))],
    );
  }
}

/// Ortadan hizalı ölçüm kartı: başlık ve değer.
class MiniMetricCard extends StatelessWidget {
  final String title;
  final String parameter;
  final double value;
  final int decimals;

  const MiniMetricCard({
    super.key,
    required this.title,
    required this.parameter,
    required this.value,
    required this.decimals,
  });

  @override
  Widget build(BuildContext context) {
    final unit = ChartUtils.getUnit(parameter);
    final text = unit == '%' ? '%${value.toStringAsFixed(decimals)}' : '${value.toStringAsFixed(decimals)} $unit';
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 26, horizontal: 12),
      decoration: liveCardDecoration(context),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: uiText(context, color: liveAccentColor(context)),
          ),
          const SizedBox(height: 10),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              text,
              key: ValueKey('metric_$parameter'),
              style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: liveAccentColor(context)),
            ),
          ),
        ],
      ),
    );
  }
}
