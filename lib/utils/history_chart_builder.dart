import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import '../models/chart_config.dart';
import '../models/report_constants.dart';
import '../models/solar_data.dart';
import '../services/live_series_service.dart';
import 'chart_utils.dart';

/// Geçmiş (bir gün) grafiği. Canlı grafikle aynı kurallar:
/// yuvarlak eksen adımları, farklı birimde sağda ikinci eksen, veri
/// kesintisinde çizginin kesilmesi, X zaman değilse nokta bulutu.
///
/// Zaman ekseninde X, günün başından itibaren saat (0–24) cinsindendir.
LineChartData buildHistoryChartData({
  required List<SolarData> data,
  List<SolarData> compare = const [],
  required ChartConfig config,
  required DateTime day,
  required bool isDark,
  bool compact = false,
  Duration expectedInterval = kMeasurementInterval,
}) {
  final Color gridColor = isDark ? Colors.white.withValues(alpha: 0.08) : Colors.black.withValues(alpha: 0.06);
  final Color axisTextColor = isDark ? const Color(0xFFB0B0B0) : const Color(0xFF5F6368);

  final bool isTime = config.xParameter == 'Zaman';
  final bool hasY2 = config.y2Parameter != null && config.y2Parameter != 'Yok';
  final bool normalized = config.isNormalized;
  final bool showCompare = isTime && config.compareYesterday && compare.isNotEmpty;
  final Color c1 = config.y1Color;
  final Color c2 = config.y2Color ?? Colors.blue;

  // Kesintiler ham veride bulunur; seyreltme her kesintisiz parçada ayrı
  // yapılır. Böylece ortalama alma kesintiyi kapatmaz ve seyreltilmiş
  // noktalar arası mesafe yanlışlıkla kesinti sayılmaz.
  List<List<SolarData>> segmentsOf(List<SolarData> s) {
    if (s.isEmpty) return const [];
    if (!isTime) {
      return [s.length > 400 ? ChartUtils.downsampleSeries(s, targetCount: 400) : s];
    }
    final segs = <List<SolarData>>[];
    int start = 0;
    for (int i = 1; i <= s.length; i++) {
      if (i == s.length || SolarSeriesBuffer.isGap(s[i - 1].time, s[i].time, expectedInterval: expectedInterval)) {
        segs.add(s.sublist(start, i));
        start = i;
      }
    }
    if (s.length <= 400) return segs;
    return [
      for (final seg in segs)
        ChartUtils.downsampleSeries(seg, targetCount: (seg.length * 400 / s.length).ceil().clamp(1, seg.length)),
    ];
  }

  final segs = segmentsOf(data);
  final cmpSegs = showCompare ? segmentsOf(compare) : const <List<SolarData>>[];
  final pts = [for (final g in segs) ...g];
  final cmp = [for (final g in cmpSegs) ...g];

  final dayStart = DateTime(day.year, day.month, day.day);
  final prevStart = DateTime(day.year, day.month, day.day - 1);
  double hoursFrom(DateTime base, DateTime t) => t.difference(base).inMilliseconds / 3600000.0;

  double? v1(SolarData d) => ChartUtils.getValue(d, config.y1Parameter);
  double? v2(SolarData d) => ChartUtils.getValue(d, config.y2Parameter!);

  ({double min, double max}) range(Iterable<double?> vs) {
    double lo = double.infinity, hi = -double.infinity;
    for (final v in vs.nonNulls) {
      if (v < lo) lo = v;
      if (v > hi) hi = v;
    }
    return lo.isFinite ? (min: lo, max: hi) : (min: 0, max: 1);
  }

  final r1 = range([...pts.map(v1), ...cmp.map(v1)]);
  final r2 = hasY2 ? range(pts.map(v2)) : (min: 0.0, max: 1.0);

  final bool dualAxis =
      hasY2 && !normalized && ChartUtils.getUnit(config.y1Parameter) != ChartUtils.getUnit(config.y2Parameter!);

  // Sol eksen
  double minY, maxY, step;
  double y2Min = 0, y2Max = 1, y2Step = 1;
  if (normalized) {
    minY = 0;
    maxY = 1;
    step = 0.2;
  } else {
    double lo = r1.min, hi = r1.max;
    if (hasY2 && !dualAxis) {
      if (r2.min < lo) lo = r2.min;
      if (r2.max > hi) hi = r2.max;
    }
    final dataMin = lo;
    double span = hi - lo;
    if (span <= 0) span = hi.abs() > 0 ? hi.abs() * 0.2 : 1;
    lo -= span * 0.08;
    hi += span * 0.08;
    if (dataMin >= 0 && lo < 0) lo = 0; // negatif olamayan büyüklükler sıfırın altına inmez
    step = ChartUtils.niceStep(hi - lo);
    minY = (lo / step).floorToDouble() * step;
    maxY = (hi / step).ceilToDouble() * step;
    if (maxY <= minY) maxY = minY + step;
    if (dualAxis) {
      final ticks = ((maxY - minY) / step).round();
      final ax = ChartUtils.secondaryAxis(r2.min, r2.max, ticks);
      y2Min = ax.min;
      y2Step = ax.step;
      y2Max = ax.min + ticks * ax.step;
    }
  }
  double toLeft(double v) => minY + (v - y2Min) / (y2Max - y2Min) * (maxY - minY);
  double toRight(double v) => y2Min + (v - minY) / (maxY - minY) * (y2Max - y2Min);
  double norm(double v, ({double min, double max}) r) =>
      r.max > r.min ? 0.05 + 0.9 * (v - r.min) / (r.max - r.min) : 0.5;
  double denorm(double v, ({double min, double max}) r) =>
      r.max > r.min ? r.min + (v - 0.05) / 0.9 * (r.max - r.min) : r.min;

  double? y1Of(SolarData d) {
    final v = v1(d);
    return v == null || !normalized ? v : norm(v, r1);
  }

  double? y2Of(SolarData d) {
    final v = v2(d);
    if (v == null) return null;
    return normalized ? norm(v, r2) : (dualAxis ? toLeft(v) : v);
  }

  List<FlSpot> spots(List<List<SolarData>> segments, DateTime base, double? Function(SolarData) y) {
    final out = <FlSpot>[];
    for (final seg in segments) {
      ChartUtils.addSpot(out, null, null, breakLine: isTime);
      for (final d in seg) {
        ChartUtils.addSpot(
          out,
          isTime ? hoursFrom(base, d.time) : ChartUtils.getValue(d, config.xParameter),
          y(d),
          breakLine: isTime,
        );
      }
    }
    if (!isTime) out.sort((a, b) => a.x.compareTo(b.x));
    return out;
  }

  // X ekseni
  double minX, maxX, xStep;
  if (isTime) {
    minX = 0;
    maxX = 24;
    xStep = compact ? 6 : 3;
  } else {
    final rx = range(pts.map((d) => ChartUtils.getValue(d, config.xParameter)));
    double lo = rx.min, hi = rx.max;
    if (hi <= lo) {
      lo -= 1;
      hi += 1;
    }
    final m = (hi - lo) * 0.05;
    final dataMinX = lo;
    lo -= m;
    hi += m;
    if (dataMinX >= 0 && lo < 0) lo = 0;
    xStep = ChartUtils.niceStep(hi - lo);
    minX = (lo / xStep).floorToDouble() * xStep;
    maxX = (hi / xStep).ceilToDouble() * xStep;
  }

  // Çizim sırası: dün (en altta), Y2, Y1 (en üstte)
  final roles = <String>[];
  final bars = <LineChartBarData>[];
  BarAreaData area(Color c) => BarAreaData(
        show: isTime,
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [c.withValues(alpha: 0.22), c.withValues(alpha: 0.0)],
        ),
      );
  LineChartBarData bar(List<FlSpot> s, Color c, {bool faded = false}) => LineChartBarData(
        spots: s,
        isCurved: isTime,
        curveSmoothness: 0.2,
        preventCurveOverShooting: true,
        color: !isTime ? Colors.transparent : (faded ? c.withValues(alpha: 0.4) : c),
        barWidth: !isTime ? 0 : (faded ? 1.8 : 2.4),
        dashArray: faded ? [5, 4] : null,
        isStrokeCapRound: true,
        dotData: FlDotData(
          show: !isTime,
          getDotPainter: (spot, percent, b, index) =>
              FlDotCirclePainter(radius: 3, color: c.withValues(alpha: 0.5), strokeWidth: 0),
        ),
        belowBarData: faded ? BarAreaData(show: false) : area(c),
      );

  if (showCompare) {
    roles.add('cmp');
    bars.add(bar(spots(cmpSegs, prevStart, y1Of), c1, faded: true));
  }
  if (hasY2) {
    roles.add('y2');
    bars.add(bar(spots(segs, dayStart, y2Of), c2));
  }
  roles.add('y1');
  bars.add(bar(spots(segs, dayStart, y1Of), c1));

  String hhmm(double hours) {
    final totalMin = (hours * 60).round().clamp(0, 24 * 60 - 1);
    return '${(totalMin ~/ 60).toString().padLeft(2, '0')}:${(totalMin % 60).toString().padLeft(2, '0')}';
  }

  return LineChartData(
    lineTouchData: LineTouchData(
      handleBuiltInTouches: true,
      touchTooltipData: LineTouchTooltipData(
        getTooltipColor: (spot) => isDark ? const Color(0xFF2C2C2C) : Colors.white,
        fitInsideHorizontally: true,
        fitInsideVertically: true,
        getTooltipItems: (touched) => touched.map((spot) {
          final role = roles[spot.barIndex];
          final param = role == 'y2' ? config.y2Parameter! : config.y1Parameter;
          double val = spot.y;
          if (normalized) {
            val = denorm(spot.y, role == 'y2' ? r2 : r1);
          } else if (role == 'y2' && dualAxis) {
            val = toRight(spot.y);
          }
          final xStr = isTime
              ? (role == 'cmp' ? 'Dün ${hhmm(spot.x)}' : hhmm(spot.x))
              : ChartUtils.quantity(spot.x, config.xParameter).toString();
          final color = role == 'y2' ? c2 : (role == 'cmp' ? c1.withValues(alpha: 0.7) : c1);
          return LineTooltipItem(
            '$xStr\n$param: ${ChartUtils.quantity(val, param)}',
            TextStyle(color: color, fontWeight: FontWeight.bold, fontSize: 12),
          );
        }).toList(),
      ),
    ),
    gridData: FlGridData(
      show: true,
      drawVerticalLine: true,
      horizontalInterval: step,
      verticalInterval: xStep,
      getDrawingHorizontalLine: (v) => FlLine(color: gridColor, strokeWidth: 1),
      getDrawingVerticalLine: (v) => FlLine(color: gridColor, strokeWidth: 1),
    ),
    titlesData: FlTitlesData(
      topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
      rightTitles: AxisTitles(
        sideTitles: SideTitles(
          showTitles: dualAxis,
          reservedSize: 42,
          interval: step,
          getTitlesWidget: (value, meta) {
            if (value < minY || value > maxY) return const SizedBox.shrink();
            return Padding(
              padding: const EdgeInsets.only(left: 6),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  ChartUtils.axisLabel(toRight(value), step: y2Step, maxAbs: y2Max, parameter: config.y2Parameter!),
                  style: TextStyle(fontSize: 11, color: axisTextColor),
                ),
              ),
            );
          },
        ),
      ),
      leftTitles: AxisTitles(
        sideTitles: SideTitles(
          showTitles: true,
          reservedSize: 42,
          interval: step,
          getTitlesWidget: (value, meta) {
            if (value < minY || value > maxY) return const SizedBox.shrink();
            return Padding(
              padding: const EdgeInsets.only(right: 6),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  normalized
                      ? value.toStringAsFixed(1)
                      : ChartUtils.axisLabel(value,
                          step: step, maxAbs: math.max(minY.abs(), maxY.abs()), parameter: config.y1Parameter),
                  style: TextStyle(fontSize: 11, color: axisTextColor),
                ),
              ),
            );
          },
        ),
      ),
      bottomTitles: AxisTitles(
        sideTitles: SideTitles(
          showTitles: true,
          reservedSize: 30,
          interval: xStep,
          getTitlesWidget: (value, meta) {
            if (isTime && (value <= 0 || value >= 24)) return const SizedBox.shrink();
            final text = isTime
                ? hhmm(value)
                : ChartUtils.axisLabel(value,
                    step: xStep, maxAbs: math.max(minX.abs(), maxX.abs()), parameter: config.xParameter);
            return Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(text, style: TextStyle(fontSize: 11, color: axisTextColor)),
            );
          },
        ),
      ),
    ),
    borderData: FlBorderData(show: true, border: Border.all(color: gridColor)),
    clipData: const FlClipData.all(),
    minX: minX,
    maxX: maxX,
    minY: minY,
    maxY: maxY,
    extraLinesData: ExtraLinesData(horizontalLines: [
      // Eksen sıfırın altına iniyorsa sıfır çizgisi belirgin olsun
      if (minY < 0 && maxY > 0)
        HorizontalLine(y: 0, color: axisTextColor.withValues(alpha: 0.5), strokeWidth: 1, dashArray: [4, 4]),
    ]),
    lineBarsData: bars,
  );
}
