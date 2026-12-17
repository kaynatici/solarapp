import 'dart:math' as math;

import 'package:flutter/material.dart';
import '../models/report_constants.dart';
import '../models/solar_data.dart';
import 'unit_format.dart';

class ChartUtils {
  static const List<String> xAxisOptions = [
    'Zaman',
    'Gerilim',
    'Akım',
    'Güç',
    'Ortam Sıcaklığı',
    'Ortam Nemi',
    'Panel Sıcaklığı',
    'Işınım',
  ];

  static const List<String> yAxisOptions = [
    'Gerilim',
    'Akım',
    'Güç',
    'Ortam Sıcaklığı',
    'Ortam Nemi',
    'Panel Sıcaklığı',
    'Işınım',
  ];

  static const List<String> colorOptions = [
    'Teal',
    'Turuncu',
    'Yeşil',
    'Pembe',
    'Mavi',
    'Kırmızı',
    'Sarı',
    'Mor',
    'Siyah',
  ];

  static double getValue(SolarData? data, String parameter) {
    if (data == null) return 0;
    switch (parameter) {
      case 'Gerilim':
        return data.gerilim;
      case 'Akım':
        return data.akim;
      case 'Güç':
        return data.guc;
      case 'Ortam Sıcaklığı':
        return data.ortamSicaklik;
      case 'Ortam Nemi':
        return data.ortamNem;
      case 'Panel Sıcaklığı':
        return data.panelSicaklik;
      case 'Işınım':
        return data.isinim;
      default:
        return 0;
    }
  }

  static String getUnit(String parameter) {
    switch (parameter) {
      case 'Gerilim':
        return 'V';
      case 'Akım':
        return 'A';
      case 'Güç':
        return 'W';
      case 'Ortam Sıcaklığı':
        return '°C';
      case 'Ortam Nemi':
        return '%';
      case 'Panel Sıcaklığı':
        return '°C';
      case 'Işınım':
        return 'W/m²';
      default:
        return '';
    }
  }

  static Color getColorFromName(String colorName) {
    switch (colorName) {
      case 'Turuncu':
        return Colors.orange;
      case 'Yeşil':
        return Colors.green;
      case 'Pembe':
        return Colors.pink;
      case 'Mavi':
        return Colors.blue;
      case 'Kırmızı':
        return Colors.red;
      case 'Sarı':
        return Colors.amber;
      case 'Mor':
        return Colors.purple;
      case 'Siyah':
        return Colors.black;
      case 'Teal':
        return const Color(0xFF00897B);
      default:
        return const Color(0xFF00897B);
    }
  }

  static String getColorName(Color color) {
    if (color == Colors.orange) return 'Turuncu';
    if (color == Colors.green) return 'Yeşil';
    if (color == Colors.pink) return 'Pembe';
    if (color == Colors.blue) return 'Mavi';
    if (color == Colors.red) return 'Kırmızı';
    if (color == Colors.amber) return 'Sarı';
    if (color == Colors.purple) return 'Mor';
    if (color == Colors.black) return 'Siyah';
    return 'Teal';
  }

  static double normalizeValue(double value, double min, double max) {
    if (max == min) return 0.5;
    double norm = (value - min) / (max - min);
    // 0.1 ile 0.9 arasına sıkıştır (Kenarlara yapışmaması için %10 pay bırakır)
    return 0.1 + (norm * 0.8);
  }

  static List<double> getNormalizedValues(List<double> values) {
    if (values.isEmpty) return [];
    double min = values.reduce((a, b) => a < b ? a : b);
    double max = values.reduce((a, b) => a > b ? a : b);
    return values.map((v) => normalizeValue(v, min, max)).toList();
  }

  /// Değeri büyüklüğüne göre okunur sayıda ondalıkla yazar
  /// (küçük paneller için 0,123 A; büyükler için 1234 W).
  static String formatValue(double v) => v.toStringAsFixed(decimalsFor(v));

  /// Çok küçük değerleri mV, mA, mW olarak gösterilen büyüklükler.
  static bool isElectrical(String parameter) =>
      parameter == 'Gerilim' || parameter == 'Akım' || parameter == 'Güç';

  /// [v] değerinin [parameter] için gösterileceği ölçek, birim ve ondalık sayısı.
  static DisplayQuantity quantity(double v, String parameter) {
    final unit = getUnit(parameter);
    return isElectrical(parameter)
        ? milliDisplay(v, unit, decimalsFor(v))
        : DisplayQuantity(v, unit, decimalsFor(v));
  }

  /// Son değere ([value]) göre değişim metni; değerle aynı ölçekte yazılır.
  /// Değişim bu hassasiyette görünmüyorsa null döner.
  static String? changeText(double diff, double value, String parameter) {
    final decimals = quantity(value, parameter).decimals;
    final scaled = isElectrical(parameter) && usesMilli(value) ? diff * 1000 : diff;
    if (scaled.abs() < 1 / math.pow(10, decimals)) return null;
    return '${scaled >= 0 ? '+' : ''}${scaled.toStringAsFixed(decimals)}';
  }

  /// Eksen etiketi. Eksenin tamamı küçükse ([maxAbs]) etiketler mV, mA, mW yazılır.
  static String axisLabel(double v, {required double step, required double maxAbs, required String parameter}) {
    if (isElectrical(parameter) && usesMilli(maxAbs)) {
      return '${(v * 1000).toStringAsFixed(decimalsForStep(step * 1000))} m${getUnit(parameter)}';
    }
    return v.toStringAsFixed(decimalsForStep(step));
  }

  static int decimalsFor(double v) {
    final a = v.abs();
    if (a >= 100) return 0;
    if (a >= 10) return 1;
    if (a >= 1) return 2;
    return 3;
  }

  /// [span] aralığını yaklaşık [targetTicks] parçaya bölen "yuvarlak" adım (1, 2, 5 × 10^n).
  static double niceStep(double span, {int targetTicks = 5}) {
    if (!span.isFinite || span <= 0) return 1;
    final raw = span / targetTicks;
    final mag = math.pow(10, (math.log(raw) / math.ln10).floor()).toDouble();
    final norm = raw / mag;
    final double k = norm < 1.5 ? 1 : (norm < 3 ? 2 : (norm < 7 ? 5 : 10));
    return k * mag;
  }

  /// [x]'ten küçük olmayan en küçük yuvarlak sayı (1, 2, 5 × 10^n).
  static double niceCeil(double x) {
    if (!x.isFinite || x <= 0) return 1;
    final mag = math.pow(10, (math.log(x) / math.ln10).floor()).toDouble();
    final n = x / mag;
    final double k = n <= 1 ? 1 : (n <= 2 ? 2 : (n <= 5 ? 5 : 10));
    return k * mag;
  }

  /// Sağdaki ikinci eksen: soldaki eksenle aynı sayıda ([ticks]) aralığa bölünen,
  /// [lo]..[hi] verisini kapsayan yuvarlak başlangıç ve adım. Negatif olmayan
  /// veride eksen sıfırın altına inmez.
  static ({double min, double step}) secondaryAxis(double lo, double hi, int ticks) {
    if (ticks < 1) ticks = 1;
    if (hi < lo) {
      final t = lo;
      lo = hi;
      hi = t;
    }
    var span = hi - lo;
    if (span <= 0) span = hi.abs() > 0 ? hi.abs() * 0.2 : 1;
    var step = niceCeil(span * 1.1 / ticks);
    for (var i = 0; i < 8; i++) {
      var min = (lo / step).floorToDouble() * step;
      if (lo >= 0 && min < 0) min = 0;
      if (min + ticks * step >= hi) return (min: min, step: step);
      step = niceCeil(step * 1.01);
    }
    return (min: lo, step: span / ticks);
  }

  /// [step] adımıyla yazılan eksen etiketleri için ondalık sayısı.
  static int decimalsForStep(double step) {
    if (step >= 1) return 0;
    return (-(math.log(step) / math.ln10).floor()).clamp(0, 4);
  }

  /// "12 sn önce", "5 dk önce", "3 sa önce", "2 gün önce"
  static String relativeTime(DateTime t, DateTime now) {
    final d = now.difference(t);
    if (d.inSeconds < 5) return 'şimdi';
    if (d.inSeconds < 60) return '${d.inSeconds} sn önce';
    if (d.inMinutes < 60) return '${d.inMinutes} dk önce';
    if (d.inHours < 24) return '${d.inHours} sa önce';
    return '${d.inDays} gün önce';
  }

  static String formatTimeOnly(DateTime time) {
    final hour = time.hour.toString().padLeft(2, '0');
    final minute = time.minute.toString().padLeft(2, '0');
    return '$hour:$minute';
  }

  /// Çok sayıda nokta olduğunda (> 300) grafik çizim performansını
  /// korumak için veri serisini yaklaşık [targetCount] noktaya indirger (aralık ortalaması).
  static List<SolarData> downsampleSeries(List<SolarData> raw, {int targetCount = 280}) {
    if (raw.length <= targetCount) return raw;

    final List<SolarData> sampled = [];
    final double bucketSize = raw.length / targetCount;

    for (int i = 0; i < targetCount; i++) {
      int start = (i * bucketSize).floor();
      int end = ((i + 1) * bucketSize).floor().clamp(start + 1, raw.length);
      final slice = raw.sublist(start, end);
      if (slice.isEmpty) continue;

      double sumGuc = 0, sumGerilim = 0, sumAkim = 0, sumOrtamSicaklik = 0;
      double sumOrtamNem = 0, sumPanelSicaklik = 0, sumIsinim = 0;
      int sumEpoch = 0;

      for (final d in slice) {
        sumGuc += d.guc;
        sumGerilim += d.gerilim;
        sumAkim += d.akim;
        sumOrtamSicaklik += d.ortamSicaklik;
        sumOrtamNem += d.ortamNem;
        sumPanelSicaklik += d.panelSicaklik;
        sumIsinim += d.isinim;
        sumEpoch += d.time.millisecondsSinceEpoch;
      }

      final int count = slice.length;
      sampled.add(SolarData(
        time: DateTime.fromMillisecondsSinceEpoch(sumEpoch ~/ count),
        ortamSicaklik: sumOrtamSicaklik / count,
        ortamNem: sumOrtamNem / count,
        panelSicaklik: sumPanelSicaklik / count,
        akim: sumAkim / count,
        gerilim: sumGerilim / count,
        isinim: sumIsinim / count,
        rawGuc: sumGuc / count,
      ));
    }
    return sampled;
  }

  /// Tek bir zaman aralığı / blok içindeki ölçüm listesini ortalayarak tek bir [SolarData] üretir.
  /// Güç değeri, blok içindeki kayıtların [rawGuc] (veya [guc]) ortalamasıdır
  /// (ortalama akım × ortalama gerilim DEĞİLDİR) ve [rawGuc] olarak atanır.
  static SolarData averageBlockData(DateTime blockTime, List<SolarData> items) {
    if (items.isEmpty) {
      throw ArgumentError('items listesi boş olamaz.');
    }
    if (items.length == 1) {
      final single = items.first;
      return SolarData(
        time: blockTime,
        ortamSicaklik: single.ortamSicaklik,
        ortamNem: single.ortamNem,
        panelSicaklik: single.panelSicaklik,
        akim: single.akim,
        gerilim: single.gerilim,
        isinim: single.isinim,
        rawGuc: single.guc,
      );
    }

    double sumSicaklik = 0, sumNem = 0, sumPanelSicaklik = 0;
    double sumAkim = 0, sumGerilim = 0, sumIsinim = 0, sumGuc = 0;

    for (final d in items) {
      sumSicaklik += d.ortamSicaklik;
      sumNem += d.ortamNem;
      sumPanelSicaklik += d.panelSicaklik;
      sumAkim += d.akim;
      sumGerilim += d.gerilim;
      sumIsinim += d.isinim;
      sumGuc += d.guc;
    }

    final int count = items.length;
    return SolarData(
      time: blockTime,
      ortamSicaklik: sumSicaklik / count,
      ortamNem: sumNem / count,
      panelSicaklik: sumPanelSicaklik / count,
      akim: sumAkim / count,
      gerilim: sumGerilim / count,
      isinim: sumIsinim / count,
      rawGuc: sumGuc / count,
    );
  }

  /// Verilen ham solar veri listesini [intervalMinutes] (varsayılan: 10 dk)
  /// bloklarına göre gruplar ve her bloğun ortalamasını hesaplar.
  /// Ortalama güç, bloktaki kayıtların [rawGuc] ortalamasıdır.
  /// Sonuç kronolojik sırada (en eski en başta) döner.
  static List<SolarData> groupAndAverageBlocks(
    Iterable<SolarData> rawData, {
    int intervalMinutes = kMeasurementIntervalMinutes,
    int? maxBlocks,
  }) {
    if (rawData.isEmpty) return [];

    Iterable<SolarData> filtered = rawData;
    if (filtered.any((d) => d.rawGuc != null)) {
      filtered = filtered.where((d) => d.rawGuc != null);
    }
    if (filtered.isEmpty) return [];

    final Map<DateTime, List<SolarData>> blocks = {};

    for (final data in filtered) {
      final t = data.time;
      final int blockMinute = (t.minute ~/ intervalMinutes) * intervalMinutes;
      final blockTime = DateTime(t.year, t.month, t.day, t.hour, blockMinute);
      blocks.putIfAbsent(blockTime, () => []).add(data);
    }

    final sortedTimes = blocks.keys.toList()..sort();
    final List<SolarData> result = [];

    for (final blockTime in sortedTimes) {
      result.add(averageBlockData(blockTime, blocks[blockTime]!));
    }

    if (maxBlocks != null && result.length > maxBlocks) {
      return result.sublist(result.length - maxBlocks);
    }

    return result;
  }

  /// Belirli bir gün ([date]) için 24 saatlik aralık listesi ([List<SolarData?>]) üretir.
  /// Veri olmayan aralıklar için `null` eklenir. Günlük toplam blok sayısı [kDailyBlocksCount]'tur.
  static List<SolarData?> buildDailyIntervals(
    DateTime date,
    Iterable<SolarData> rawData, {
    int intervalMinutes = kMeasurementIntervalMinutes,
  }) {
    Iterable<SolarData> filtered = rawData;
    if (filtered.any((d) => d.rawGuc != null)) {
      filtered = filtered.where((d) => d.rawGuc != null);
    }

    final Map<int, List<SolarData>> groupedByInterval = {};

    for (final data in filtered) {
      if (data.time.year == date.year &&
          data.time.month == date.month &&
          data.time.day == date.day) {
        final int intervalIndex =
            data.time.hour * kBlocksPerHour + (data.time.minute ~/ intervalMinutes);
        if (intervalIndex >= 0 && intervalIndex < kDailyBlocksCount) {
          groupedByInterval.putIfAbsent(intervalIndex, () => []).add(data);
        }
      }
    }

    final List<SolarData?> intervalData = [];

    for (int i = 0; i < kDailyBlocksCount; i++) {
      final int hour = i ~/ kBlocksPerHour;
      final int minute = (i % kBlocksPerHour) * intervalMinutes;
      final DateTime intervalTime = DateTime(date.year, date.month, date.day, hour, minute);

      if (groupedByInterval.containsKey(i)) {
        intervalData.add(averageBlockData(intervalTime, groupedByInterval[i]!));
      } else {
        intervalData.add(null);
      }
    }

    return intervalData;
  }
}
