import 'dart:async';

import 'package:flutter/material.dart';

import '../../models/report_constants.dart';
import '../../models/solar_data.dart';
import '../../utils/chart_utils.dart';
import '../../utils/live_stats.dart';
import '../../widgets/fade_slide.dart';
import '../../widgets/live/live_cards.dart';

/// Anlık sayfa: şu anki güç, bugünkü enerji ve gruplanmış ölçümler.
///
/// Tüm değerler ham (ortalamasız) ölçümlerden hesaplanır; [series] zamana göre
/// artan sıralı olmalıdır.
class LiveTab extends StatefulWidget {
  final List<SolarData> series;
  final double birimFiyat;
  final int intervalMinutes;
  final DateTime Function()? clock;

  const LiveTab({
    super.key,
    required this.series,
    this.birimFiyat = kBirimFiyat,
    this.intervalMinutes = kMeasurementIntervalMinutes,
    this.clock,
  });

  /// Ölçüm kartlarının sütun sayısı.
  static int metricColumns(double width) => UiGrid.columnsFor(width, 3);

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

    if (latest == null) return const SizedBox.shrink();

    final tolerance = interval * 1.5 > const Duration(minutes: 15) ? interval * 1.5 : const Duration(minutes: 15);
    final ago = LiveStats.sampleAgo(series, tolerance: tolerance);

    final dayStart = DateTime(now.year, now.month, now.day);
    final hourStart = DateTime(now.year, now.month, now.day, now.hour);
    final todayKwh = LiveStats.energyKwhBetween(series, dayStart, now, expectedInterval: interval);
    final hourKwh = LiveStats.energyKwhBetween(series, hourStart, now, expectedInterval: interval);

    Widget metric(String title, String p, int decimals) =>
        MiniMetricCard(title: title, parameter: p, value: ChartUtils.getValue(latest, p), decimals: decimals);

    SolarData? peak;
    for (final d in LiveStats.lastWindow(series, now, now.difference(dayStart))) {
      if (peak == null || d.guc > peak.guc) peak = d;
    }
    final power = PowerHeroCard(
      watts: latest.guc,
      deltaWatts: ago == null ? null : latest.guc - ago.guc,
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
            FadeSlide(
              delay: const Duration(milliseconds: 100),
              child: w >= 600
                  ? IntrinsicHeight(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(child: power),
                          const SizedBox(width: 16),
                          Expanded(child: energy),
                        ],
                      ),
                    )
                  : Column(children: [power, const SizedBox(height: 16), energy]),
            ),
            const SizedBox(height: 16),
            FadeSlide(
              delay: const Duration(milliseconds: 200),
              child: UiGrid(
                columns: LiveTab.metricColumns(w),
                children: [
                  metric('Ortam Sıcaklığı', 'Ortam Sıcaklığı', 1),
                  metric('Ortam Nemi', 'Ortam Nemi', 0),
                  metric('Panel Sıcaklığı', 'Panel Sıcaklığı', 1),
                  metric('Panel Akımı', 'Akım', latest.akim.abs() < 1 ? 3 : 2),
                  metric('Panel Gerilimi', 'Gerilim', 2),
                  metric('Işınım', 'Işınım', 0),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}
