import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import '../../models/solar_data.dart';
import '../../services/live_series_service.dart';
import '../../utils/chart_utils.dart';

/// Eksensiz, dokunmasız küçük eğri. Veri kesintilerinde çizgi kesilir.
class Sparkline extends StatelessWidget {
  final List<SolarData> data;
  final String parameter;
  final Color color;
  final double height;
  final bool fill;
  final Duration expectedInterval;
  final int maxPoints;

  const Sparkline({
    super.key,
    required this.data,
    required this.parameter,
    required this.color,
    this.height = 40,
    this.fill = true,
    this.expectedInterval = const Duration(minutes: 10),
    this.maxPoints = 120,
  });

  @override
  Widget build(BuildContext context) {
    if (data.length < 2) return SizedBox(height: height);
    final points = data.length > maxPoints ? ChartUtils.downsampleSeries(data, targetCount: maxPoints) : data;

    final spots = <FlSpot>[];
    double minY = double.infinity, maxY = -double.infinity;
    for (int i = 0; i < points.length; i++) {
      final d = points[i];
      if (i > 0 && SolarSeriesBuffer.isGap(points[i - 1].time, d.time, expectedInterval: expectedInterval)) {
        spots.add(FlSpot.nullSpot);
      }
      final v = ChartUtils.getValue(d, parameter);
      if (v < minY) minY = v;
      if (v > maxY) maxY = v;
      spots.add(FlSpot(d.time.millisecondsSinceEpoch.toDouble(), v));
    }
    // Düz veride çizgi ortada dursun
    final span = maxY - minY;
    final pad = span > 0 ? span * 0.15 : (maxY.abs() > 0 ? maxY.abs() * 0.1 : 1);

    return SizedBox(
      height: height,
      child: LineChart(
        LineChartData(
          minY: minY - pad,
          maxY: maxY + pad,
          gridData: const FlGridData(show: false),
          titlesData: const FlTitlesData(show: false),
          borderData: FlBorderData(show: false),
          lineTouchData: const LineTouchData(enabled: false),
          clipData: const FlClipData.all(),
          lineBarsData: [
            LineChartBarData(
              spots: spots,
              isCurved: true,
              curveSmoothness: 0.2,
              preventCurveOverShooting: true,
              color: color,
              barWidth: 2,
              isStrokeCapRound: true,
              dotData: FlDotData(
                show: true,
                checkToShowDot: (spot, bar) => spot == bar.spots.last,
                getDotPainter: (spot, percent, bar, index) =>
                    FlDotCirclePainter(radius: 2.8, color: color, strokeWidth: 0),
              ),
              belowBarData: BarAreaData(
                show: fill,
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [color.withValues(alpha: 0.22), color.withValues(alpha: 0.0)],
                ),
              ),
            ),
          ],
        ),
        duration: Duration.zero,
      ),
    );
  }
}
