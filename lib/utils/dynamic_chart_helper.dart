import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import '../models/chart_config.dart';
import '../models/solar_data.dart';
import 'chart_utils.dart';

String formatTimeOnly(DateTime time) {
  final hour = time.hour.toString().padLeft(2, '0');
  final minute = time.minute.toString().padLeft(2, '0');
  return '$hour:$minute';
}

/// [dataList]: history (anlık) veya historyIntervalData (geçmiş) listesi.
LineChartData buildDynamicChartData({
  required List<SolarData?> dataList,
  required ChartConfig config,
  required bool isDark,
}) {
  final Color gridColor = isDark ? Colors.white.withValues(alpha: 0.1) : Colors.black.withValues(alpha: 0.1);
  final Color axisTextColor = isDark ? const Color(0xFFB0B0B0) : const Color(0xFF5F6368);

  double minX = double.infinity;
  double maxX = -double.infinity;

  List<double> y1RawValues = [];
  List<double> y2RawValues = [];
  List<double> xRawValues = [];
  int xIdx = 0;

  for (int i = 0; i < dataList.length; i++) {
    var data = dataList[i];
    if (data == null) continue; // Null verileri grafik hesaplamasında atla
    double xVal = config.xParameter == 'Zaman' ? i.toDouble() : ChartUtils.getValue(data, config.xParameter);
    xRawValues.add(xVal);
    if (xVal < minX) minX = xVal;
    if (xVal > maxX) maxX = xVal;
    y1RawValues.add(ChartUtils.getValue(data, config.y1Parameter));
    if (config.y2Parameter != null && config.y2Parameter != 'Yok') {
      y2RawValues.add(ChartUtils.getValue(data, config.y2Parameter!));
    }
  }

  if (minX == double.infinity) minX = 0;
  if (maxX == -double.infinity) maxX = 1;
  if (minX == maxX) { minX -= 1; maxX += 1; }

  double y1Min = y1RawValues.isNotEmpty ? y1RawValues.reduce((a, b) => a < b ? a : b) : 0;
  double y1Max = y1RawValues.isNotEmpty ? y1RawValues.reduce((a, b) => a > b ? a : b) : 0;
  double y2Min = y2RawValues.isNotEmpty ? y2RawValues.reduce((a, b) => a < b ? a : b) : 0;
  double y2Max = y2RawValues.isNotEmpty ? y2RawValues.reduce((a, b) => a > b ? a : b) : 0;

  List<double> y1DisplayValues = config.isNormalized ? ChartUtils.getNormalizedValues(y1RawValues) : y1RawValues;
  List<double> y2DisplayValues = config.isNormalized ? ChartUtils.getNormalizedValues(y2RawValues) : y2RawValues;

  List<FlSpot> y1Spots = [];
  List<FlSpot> y2Spots = [];
  double maxY = -double.infinity;

  for (int i = 0; i < dataList.length; i++) {
    var data = dataList[i];
    if (data == null) continue; // Null verileri atla

    double xVal = xRawValues[xIdx];
    double y1Val = y1DisplayValues[xIdx];
    if (!config.isNormalized && y1Val > maxY) maxY = y1Val;
    y1Spots.add(FlSpot(xVal, y1Val));
    if (y2DisplayValues.isNotEmpty) {
      double y2Val = y2DisplayValues[xIdx];
      if (!config.isNormalized && y2Val > maxY) maxY = y2Val;
      y2Spots.add(FlSpot(xVal, y2Val));
    }
    xIdx++;
  }

  if (config.isNormalized) {
    maxY = 1.0;
  } else {
    if (maxY == -double.infinity || maxY <= 0) maxY = 10;
    maxY = (maxY * 1.2).ceilToDouble();
    if (maxY <= 0) maxY = 10;
  }

  if (config.xParameter != 'Zaman') {
    y1Spots.sort((a, b) => a.x.compareTo(b.x));
    if (y2Spots.isNotEmpty) y2Spots.sort((a, b) => a.x.compareTo(b.x));
  }

  double xInterval = config.xParameter == 'Zaman'
      ? (dataList.length > 6 ? (dataList.length / 6).floorToDouble() : 1.0)
      : ((maxX - minX) > 5 ? ((maxX - minX) / 5).floorToDouble() : 1.0);
  if (xInterval <= 0) xInterval = 1.0;

  double yInterval = config.isNormalized ? 0.2
      : (maxY > 100 ? (maxY / 10).ceilToDouble() : (maxY > 10 ? 10 : 1));
  if (yInterval <= 0) yInterval = 1.0;

  return LineChartData(
    lineTouchData: LineTouchData(
      touchTooltipData: LineTouchTooltipData(
        getTooltipColor: (spot) => isDark ? const Color(0xFF2C2C2C) : Colors.white,
        getTooltipItems: (touchedSpots) {
          return touchedSpots.map((spot) {
            bool isY1 = spot.barIndex == 0;
            String param = isY1 ? config.y1Parameter : (config.y2Parameter ?? '');
            String unit = ChartUtils.getUnit(param);
            String xStr = '';
            if (config.xParameter == 'Zaman') {
              int idx = spot.x.toInt();
              if (idx >= 0 && idx < dataList.length && dataList[idx] != null) {
                xStr = formatTimeOnly(dataList[idx]!.time);
              }
            } else {
              xStr = '${spot.x.toStringAsFixed(1)} ${ChartUtils.getUnit(config.xParameter)}';
            }
            double rawVal = spot.y;
            if (config.isNormalized) {
              // Sıkıştırılmış (0.1-0.9) değeri orijinal (0.0-1.0) değerine geri çevir
              double norm = (spot.y - 0.1) / 0.8;
              rawVal = isY1
                  ? norm * (y1Max - y1Min) + y1Min
                  : norm * (y2Max - y2Min) + y2Min;
            }
            String tooltipText = 'X: $xStr\n$param: ${rawVal.toStringAsFixed(2)} $unit';
            if (config.isNormalized) {
              tooltipText += '\nNormalize: ${spot.y.toStringAsFixed(2)}';
            }
            return LineTooltipItem(
              tooltipText,
              TextStyle(
                color: isY1 ? config.y1Color : (config.y2Color ?? Colors.blue),
                fontWeight: FontWeight.bold,
              ),
            );
          }).toList();
        },
      ),
    ),
    gridData: FlGridData(
      show: true,
      drawVerticalLine: true,
      horizontalInterval: yInterval,
      verticalInterval: xInterval,
      getDrawingHorizontalLine: (v) => FlLine(color: gridColor, strokeWidth: 1),
      getDrawingVerticalLine: (v) => FlLine(color: gridColor.withValues(alpha: 0.5), strokeWidth: 1),
    ),
    titlesData: FlTitlesData(
      topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
      rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
      leftTitles: AxisTitles(
        sideTitles: SideTitles(
          showTitles: true,
          reservedSize: 42,
          interval: yInterval,
          getTitlesWidget: (value, meta) => Padding(
            padding: const EdgeInsets.only(right: 8.0),
            child: Text(
              config.isNormalized ? value.toStringAsFixed(1) : value.toInt().toString(),
              style: TextStyle(fontSize: 10, color: axisTextColor),
            ),
          ),
        ),
      ),
      bottomTitles: AxisTitles(
        sideTitles: SideTitles(
          showTitles: true,
          reservedSize: 40,
          interval: xInterval,
          getTitlesWidget: (value, meta) {
            if (config.xParameter == 'Zaman') {
              int idx = value.toInt();
              if (idx >= 0 && idx < dataList.length && dataList[idx] != null && value == value.toInt().toDouble()) {
                return Padding(
                  padding: const EdgeInsets.only(top: 8.0),
                  child: Text(formatTimeOnly(dataList[idx]!.time),
                      style: TextStyle(fontSize: 10, color: axisTextColor)),
                );
              }
              return const SizedBox.shrink();
            }
            return Padding(
              padding: const EdgeInsets.only(top: 8.0),
              child: Text(value.toStringAsFixed(1), style: TextStyle(fontSize: 10, color: axisTextColor)),
            );
          },
        ),
      ),
    ),
    borderData: FlBorderData(
      show: true,
      border: Border.all(color: gridColor),
    ),
    clipData: const FlClipData.all(),
    minX: config.xParameter != 'Zaman' ? minX - ((maxX - minX) * 0.05) : minX,
    maxX: config.xParameter != 'Zaman' ? maxX + ((maxX - minX) * 0.05) : maxX,
    minY: 0,
    maxY: maxY,
    lineBarsData: [
      LineChartBarData(
        spots: y1Spots,
        isCurved: config.xParameter == 'Zaman',
        preventCurveOverShooting: true,
        color: config.y1Color,
        barWidth: 3,
        dotData: FlDotData(show: y1Spots.length < 50),
        belowBarData: BarAreaData(show: false),
      ),
      if (config.y2Parameter != null && config.y2Parameter != 'Yok')
        LineChartBarData(
          spots: y2Spots,
          isCurved: config.xParameter == 'Zaman',
          preventCurveOverShooting: true,
          color: config.y2Color ?? Colors.blue,
          barWidth: 3,
          dotData: FlDotData(show: y2Spots.length < 50),
          belowBarData: BarAreaData(show: false),
        ),
    ],
  );
}
