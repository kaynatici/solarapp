import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/solar_data.dart';
import '../utils/cache_parser.dart';
import '../utils/chart_utils.dart';

/// Bir günün ham ölçümlerini yükleyen fonksiyon ([start], [end] dahil).
typedef DayLoader = Future<List<Map<String, dynamic>>> Function(DateTime start, DateTime end);

/// Geçmiş sekmesi: seçili günün 10 dakikalık aralıklara bölünmüş verisi.
class HistoryController extends ChangeNotifier {
  final String panelId;
  final DayLoader loadDay;

  HistoryController({required this.panelId, required this.loadDay, DateTime? initialDate})
      : selectedDate = initialDate ?? DateTime.now();

  DateTime selectedDate;
  List<SolarData?> intervalData = [];
  bool isLoading = false;
  String? errorMessage;

  /// Seçilebilecek en eski gün (bugünden geriye).
  static const Duration kMaxLookback = Duration(days: 60);

  static String dateKey(DateTime date) =>
      '${date.day.toString().padLeft(2, '0')}.${date.month.toString().padLeft(2, '0')}.${date.year}';

  static bool isSameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  Future<void> load(DateTime date, {SharedPreferences? cache}) async {
    selectedDate = date;
    isLoading = true;
    errorMessage = null;
    intervalData = [];
    notifyListeners();

    try {
      final docs = await loadDay(
        DateTime(date.year, date.month, date.day),
        DateTime(date.year, date.month, date.day, 23, 59, 59),
      );
      final rawData = <SolarData>[];
      for (final doc in docs) {
        final d = SolarData.fromJsonOrNull(doc);
        if (d != null) rawData.add(d);
      }
      if (rawData.length != docs.length) {
        debugPrint('HistoryController: ${docs.length - rawData.length} geçersiz zaman damgalı kayıt atlandı.');
      }
      // Yükleme sürerken başka bir gün seçildiyse sonuç atılır.
      if (!isSameDay(selectedDate, date)) return;
      intervalData = ChartUtils.buildDailyIntervals(date, rawData);
      if (cache != null) await saveToCache(cache);
    } catch (e) {
      if (!isSameDay(selectedDate, date)) return;
      final msg = e.toString();
      errorMessage = msg.contains('FAILED_PRECONDITION')
          ? 'Firestore index gerekebilir. Firebase Console’daki hata linkinden index oluşturun.'
          : msg;
    } finally {
      if (isSameDay(selectedDate, date)) {
        isLoading = false;
        notifyListeners();
      }
    }
  }

  Future<void> saveToCache(SharedPreferences prefs) async {
    if (intervalData.isEmpty) return;
    await prefs.setString(
      PanelCacheKeys.historyInterval(panelId, dateKey(selectedDate)),
      jsonEncode(intervalData.map((e) => e?.toJson()).toList()),
    );
  }

  /// Çevrimdışıyken seçili günün önbellekteki verisini yükler.
  void restoreFromCache(SharedPreferences prefs) {
    final raw = prefs.getString(PanelCacheKeys.historyInterval(panelId, dateKey(selectedDate)));
    if (raw != null) {
      try {
        intervalData = (jsonDecode(raw) as List)
            .map((e) => e == null ? null : SolarData.fromJsonOrNull(Map<String, dynamic>.from(e as Map)))
            .toList();
      } catch (e) {
        debugPrint('Önbellekteki geçmiş verisi okunamadı: $e');
      }
    }
    isLoading = false;
    notifyListeners();
  }

  void clear() {
    intervalData = [];
    notifyListeners();
  }
}
