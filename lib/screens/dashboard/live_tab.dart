import 'dart:async';

import 'package:flutter/material.dart';

import '../../models/report_constants.dart';
import '../../models/solar_data.dart';
import '../../utils/chart_utils.dart';
import '../../utils/live_stats.dart';
import '../../widgets/fade_slide.dart';
import '../../widgets/live/live_cards.dart';

/// Anlık sayfa: durum şeridi, şu anki güç, bugünkü enerji ve gruplanmış ölçümler.
///
/// Tüm değerler ham (ortalamasız) ölçümlerden hesaplanır; [series] zamana göre
/// artan sıralı olmalıdır.
class LiveTab extends StatefulWidget {
  final List<SolarData> series;
  final bool isOffline;
  final String? errorMessage;
  final double birimFiyat;
  final int intervalMinutes;
  final DateTime Function()? clock;
  final double latitude;
  final double longitude;

  const LiveTab({
    super.key,
    required this.series,
    this.isOffline = false,
    this.errorMessage,
    this.birimFiyat = kBirimFiyat,
    this.intervalMinutes = kMeasurementIntervalMinutes,
    this.clock,
    this.latitude = kPanelLatitude,
    this.longitude = kPanelLongitude,
  });

  /// Ölçüm kartlarının sütun sayısı.
  static int metricColumns(double width) => width >= 300 ? 3 : 1;

  /// Durum şeridinin göstereceği durum.
  static LiveState stateFor({
    required SolarData? latest,
    required DateTime now,
    required bool isOffline,
    required String? errorMessage,
    double latitude = kPanelLatitude,
    double longitude = kPanelLongitude,
  }) {
    if (errorMessage != null) return LiveState.error;
    if (isOffline) return LiveState.offline;
    if (latest == null) return LiveState.noData;
    if (isNightMode(latest, now, latitude: latitude, longitude: longitude)) return LiveState.night;
    if (isDataStale(latest, now, latitude: latitude, longitude: longitude)) {
      return now.difference(latest.time) < const Duration(hours: 1) ? LiveState.delayed : LiveState.noData;
    }
    return LiveState.live;
  }

  @override
  State<LiveTab> createState() => _LiveTabState();
}

class _LiveTabState extends State<LiveTab> {
  Timer? _timer;

  DateTime _now() => (widget.clock ?? DateTime.now)();

  @override
  void initState() {
    super.initState();
    // Yeni veri gelmese de saat dönümünde "bu saat", gece yarısı "bugün" sıfırlansın
    _timer = Timer.periodic(const Duration(seconds: 30), (_) {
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
    final now = _now();
    final series = widget.series;
    final SolarData? latest = series.isEmpty ? null : series.last;
    final interval = Duration(minutes: widget.intervalMinutes);

    final state = LiveTab.stateFor(
      latest: latest,
      now: now,
      isOffline: widget.isOffline,
      errorMessage: widget.errorMessage,
      latitude: widget.latitude,
      longitude: widget.longitude,
    );

    final strip = LiveStatusStrip(state: state, lastDataTime: latest?.time, detail: widget.errorMessage, clock: _now);

    if (latest == null) {
      return Column(children: [strip]);
    }

    final tolerance = interval * 1.5 > const Duration(minutes: 15) ? interval * 1.5 : const Duration(minutes: 15);
    final ago = LiveStats.sampleAgo(series, tolerance: tolerance);
    double? deltaOf(String p) => ago == null ? null : ChartUtils.getValue(latest, p) - ChartUtils.getValue(ago, p);

    final dayStart = DateTime(now.year, now.month, now.day);
    final hourStart = DateTime(now.year, now.month, now.day, now.hour);
    final todayKwh = LiveStats.energyKwhBetween(series, dayStart, now, expectedInterval: interval);
    final hourKwh = LiveStats.energyKwhBetween(series, hourStart, now, expectedInterval: interval);

    Widget metric(String title, String p, int decimals) => MiniMetricCard(
      title: title,
      parameter: p,
      value: ChartUtils.getValue(latest, p),
      delta: deltaOf(p),
      decimals: decimals,
    );

    SolarData? peak;
    for (final d in LiveStats.lastWindow(series, now, now.difference(dayStart))) {
      if (peak == null || d.guc > peak.guc) peak = d;
    }
    final power = PowerHeroCard(
      watts: latest.guc,
      deltaWatts: deltaOf('Güç'),
      peakWatts: peak?.guc,
      peakTime: peak?.time,
    );
    final energy = EnergyCard(todayKwh: todayKwh, hourKwh: hourKwh, birimFiyat: widget.birimFiyat);

    return LayoutBuilder(
      builder: (context, constraints) {
        final w = constraints.maxWidth;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            strip,
            const SizedBox(height: 16),
            FadeSlide(
              delay: const Duration(milliseconds: 100),
              child: w >= 700
                  ? Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(flex: 3, child: power),
                        const SizedBox(width: 16),
                        Expanded(flex: 2, child: energy),
                      ],
                    )
                  : Column(children: [power, const SizedBox(height: 16), energy]),
            ),
            const SizedBox(height: 24),
            FadeSlide(
              delay: const Duration(milliseconds: 200),
              child: _MetricGroup(
                title: 'Panel',
                icon: Icons.solar_power_rounded,
                width: w,
                children: [
                  metric('Gerilim', 'Gerilim', 2),
                  metric('Akım', 'Akım', latest.akim.abs() < 1 ? 3 : 2),
                  metric('Sıcaklık', 'Panel Sıcaklığı', 1),
                ],
              ),
            ),
            const SizedBox(height: 20),
            FadeSlide(
              delay: const Duration(milliseconds: 300),
              child: _MetricGroup(
                title: 'Ortam',
                icon: Icons.wb_sunny_outlined,
                width: w,
                children: [
                  metric('Işınım', 'Işınım', 0),
                  metric('Sıcaklık', 'Ortam Sıcaklığı', 1),
                  metric('Nem', 'Ortam Nemi', 0),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

class _MetricGroup extends StatelessWidget {
  final String title;
  final IconData icon;
  final double width;
  final List<Widget> children;

  const _MetricGroup({required this.title, required this.icon, required this.width, required this.children});

  @override
  Widget build(BuildContext context) {
    final gap = width < 560 ? 8.0 : 12.0;
    final cols = LiveTab.metricColumns(width);
    final itemW = (width - gap * (cols - 1)) / cols;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 10),
          child: Row(
            children: [
              Icon(icon, size: 18, color: kLivePrimary),
              const SizedBox(width: 8),
              Text(
                title,
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: liveTextColor(context)),
              ),
            ],
          ),
        ),
        Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [for (final c in children) SizedBox(width: itemW, child: c)],
        ),
      ],
    );
  }
}
