import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/chart_config.dart';

/// Kullanıcının cihazda saklanan panel ayarları: uyarı tercihleri ve grafik yapılandırmaları.
class DashboardSettings extends ChangeNotifier {
  /// Ayarlar ekranında açılıp kapatılabilen uyarı türleri (SharedPreferences anahtarları).
  static const List<String> notificationKeys = [
    'notifyPowerDrop',
    'notifyConnectivity',
    'notifyFirebaseDelay',
    'notifyPanelKritik',
    'notifyPanelUyari',
    'notifyGerilimDusuk',
    'notifyGerilimYuksek',
    'notifyUretimDurdu',
    'notifyKusPisleme',
    'notifyTozPisleme',
  ];

  static const String _chartsKey = 'chartConfigs';
  static const String _historyChartsKey = 'historyChartConfigs';

  static ChartConfig defaultChart({String? timeWindow}) => timeWindow == null
      ? ChartConfig(xParameter: 'Zaman', y1Parameter: 'Güç', y1Color: const Color(0xFF00897B))
      : ChartConfig(
          xParameter: 'Zaman',
          y1Parameter: 'Güç',
          y1Color: const Color(0xFF00897B),
          timeWindow: timeWindow,
        );

  final Map<String, bool> _notify = {for (final k in notificationKeys) k: true};
  List<ChartConfig> chartConfigs = [defaultChart()];
  List<ChartConfig> historyChartConfigs = [defaultChart()];

  /// Uyarı tercihi; bilinmeyen anahtarlar için true (açık) döner.
  bool notify(String key) => _notify[key] ?? true;

  /// Canlı grafiklerde seçili en geniş zaman penceresi (en az 1 saat).
  Duration get maxLiveWindow {
    var max = const Duration(hours: 1);
    for (final c in chartConfigs) {
      if (c.windowDuration > max) max = c.windowDuration;
    }
    return max;
  }

  Future<void> load(SharedPreferences prefs) async {
    for (final k in notificationKeys) {
      _notify[k] = prefs.getBool(k) ?? true;
    }
    chartConfigs = await _readCharts(prefs, _chartsKey);
    historyChartConfigs = await _readCharts(prefs, _historyChartsKey);
    notifyListeners();
  }

  /// Bozuk veya uyumsuz kayıt varsa silinir ve varsayılan grafik kullanılır.
  static Future<List<ChartConfig>> _readCharts(SharedPreferences prefs, String key) async {
    final raw = prefs.getString(key);
    if (raw == null) return [defaultChart()];
    try {
      return (jsonDecode(raw) as List)
          .map((e) => ChartConfig.fromJson(e as Map<String, dynamic>))
          .toList();
    } catch (_) {
      await prefs.remove(key);
      return [defaultChart()];
    }
  }

  Future<void> save(SharedPreferences prefs) async {
    await prefs.setString(_chartsKey, jsonEncode(chartConfigs.map((e) => e.toJson()).toList()));
    await prefs.setString(_historyChartsKey, jsonEncode(historyChartConfigs.map((e) => e.toJson()).toList()));
    for (final entry in _notify.entries) {
      await prefs.setBool(entry.key, entry.value);
    }
  }

  void setNotify(String key, bool value) {
    _notify[key] = value;
    notifyListeners();
  }

  void addLiveChart() {
    chartConfigs.add(defaultChart(timeWindow: '1sa'));
    notifyListeners();
  }

  void removeLiveChart(int index) {
    chartConfigs.removeAt(index);
    notifyListeners();
  }

  void addHistoryChart() {
    historyChartConfigs.add(defaultChart());
    notifyListeners();
  }

  void removeHistoryChart(int index) {
    historyChartConfigs.removeAt(index);
    notifyListeners();
  }

  /// Grafik nesneleri yerinde değiştirildiğinde dinleyicileri bilgilendirir.
  void chartsChanged() => notifyListeners();

  void resetCharts() {
    chartConfigs = [defaultChart()];
    historyChartConfigs = [defaultChart()];
    notifyListeners();
  }
}

/// SharedPreferences'ta tutulan verinin yaklaşık boyutunu okunabilir metin olarak döner.
String formatCacheSize(SharedPreferences prefs) {
  int totalBytes = 0;
  for (final key in prefs.getKeys()) {
    final value = prefs.get(key);
    if (value is String) {
      totalBytes += value.length;
    } else if (value is List<String>) {
      for (final s in value) {
        totalBytes += s.length;
      }
    } else {
      totalBytes += 8;
    }
  }
  if (totalBytes < 1024) return '$totalBytes B';
  if (totalBytes < 1024 * 1024) return '${(totalBytes / 1024).toStringAsFixed(1)} KB';
  return '${(totalBytes / (1024 * 1024)).toStringAsFixed(1)} MB';
}
