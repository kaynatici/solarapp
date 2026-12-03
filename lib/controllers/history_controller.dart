import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/solar_data.dart';
import '../utils/cache_parser.dart';
import '../utils/chart_utils.dart';

/// Bir günün ham ölçümleri; [truncated] kayıt sınırına takılındığını gösterir.
class DayLoad {
  final List<Map<String, dynamic>> docs;
  final bool truncated;
  const DayLoad(this.docs, {this.truncated = false});
}

/// Bir günün ham ölçümlerini yükleyen fonksiyon ([start], [end] dahil).
typedef DayLoader = Future<DayLoad> Function(DateTime start, DateTime end);

/// Geçmiş sekmesi: seçili günün ve karşılaştırma için bir önceki günün ölçümleri.
class HistoryController extends ChangeNotifier {
  final String panelId;
  final DayLoader loadDay;

  HistoryController({required this.panelId, required this.loadDay, DateTime? initialDate})
      : selectedDate = _dayOf(initialDate ?? DateTime.now());

  DateTime selectedDate;

  /// Seçili günün ölçümleri (zamana göre sıralı).
  List<SolarData> dayData = [];

  /// Bir önceki günün ölçümleri (özet kıyası ve "Dünü göster" için).
  List<SolarData> previousDayData = [];

  /// Gün, kayıt sınırına takıldığı için eksik yüklendiyse true.
  bool truncated = false;

  /// Veri çevrimdışı önbellekten (10 dakikalık ortalamalar) geldiyse true.
  bool fromCache = false;

  bool isLoading = false;
  String? errorMessage;

  /// Seçilebilecek en eski gün (bugünden geriye).
  static const Duration kMaxLookback = Duration(days: 60);

  static DateTime _dayOf(DateTime d) => DateTime(d.year, d.month, d.day);

  static String dateKey(DateTime date) =>
      '${date.day.toString().padLeft(2, '0')}.${date.month.toString().padLeft(2, '0')}.${date.year}';

  static bool isSameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  static List<SolarData> _parse(List<Map<String, dynamic>> docs) {
    final out = <SolarData>[];
    for (final doc in docs) {
      final d = SolarData.fromJsonOrNull(doc);
      if (d != null) out.add(d);
    }
    if (out.length != docs.length) {
      debugPrint('HistoryController: ${docs.length - out.length} geçersiz zaman damgalı kayıt atlandı.');
    }
    out.sort((a, b) => a.time.compareTo(b.time));
    return out;
  }

  Future<DayLoad> _loadDay(DateTime day) =>
      loadDay(day, DateTime(day.year, day.month, day.day, 23, 59, 59));

  Future<void> load(DateTime date, {SharedPreferences? cache}) async {
    final day = _dayOf(date);
    selectedDate = day;
    isLoading = true;
    errorMessage = null;
    dayData = [];
    previousDayData = [];
    truncated = false;
    fromCache = false;
    notifyListeners();

    try {
      final prevDay = DateTime(day.year, day.month, day.day - 1);
      final results = await Future.wait([
        _loadDay(day),
        // Önceki gün yalnızca kıyas içindir; yüklenemezse sayfa yine açılır
        _loadDay(prevDay).catchError((Object e) {
          debugPrint('Önceki gün yüklenemedi: $e');
          return const DayLoad([]);
        }),
      ]);
      // Yükleme sürerken başka bir gün seçildiyse sonuç atılır.
      if (!isSameDay(selectedDate, day)) return;
      dayData = _parse(results[0].docs);
      previousDayData = _parse(results[1].docs);
      truncated = results[0].truncated;
      if (cache != null) await saveToCache(cache);
    } catch (e) {
      if (!isSameDay(selectedDate, day)) return;
      final msg = e.toString();
      errorMessage = msg.contains('FAILED_PRECONDITION')
          ? 'Firestore index gerekebilir. Firebase Console’daki hata linkinden index oluşturun.'
          : msg;
    } finally {
      if (isSameDay(selectedDate, day)) {
        isLoading = false;
        notifyListeners();
      }
    }
  }

  /// Önbelleğe 10 dakikalık ortalamalar yazılır (gün başına en fazla 144 kayıt).
  Future<void> saveToCache(SharedPreferences prefs) async {
    if (dayData.isEmpty) return;
    final intervals = ChartUtils.buildDailyIntervals(selectedDate, dayData).whereType<SolarData>();
    await prefs.setString(
      PanelCacheKeys.historyInterval(panelId, dateKey(selectedDate)),
      jsonEncode(intervals.map((e) => e.toJson()).toList()),
    );
  }

  /// Çevrimdışıyken seçili günün önbellekteki verisini yükler.
  void restoreFromCache(SharedPreferences prefs) {
    final raw = prefs.getString(PanelCacheKeys.historyInterval(panelId, dateKey(selectedDate)));
    if (raw != null) {
      try {
        dayData = (jsonDecode(raw) as List)
            .whereType<Map>()
            .map((e) => SolarData.fromJsonOrNull(Map<String, dynamic>.from(e)))
            .whereType<SolarData>()
            .toList()
          ..sort((a, b) => a.time.compareTo(b.time));
        fromCache = true;
      } catch (e) {
        debugPrint('Önbellekteki geçmiş verisi okunamadı: $e');
      }
    }
    isLoading = false;
    notifyListeners();
  }

  void clear() {
    dayData = [];
    previousDayData = [];
    truncated = false;
    notifyListeners();
  }
}
