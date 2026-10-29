import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/solar_data.dart';

/// Çoklu panel destekli SharedPreferences önbellek anahtar üreticisi.
class PanelCacheKeys {
  static const String flagMigratedV2 = 'cache_migrated_v2';

  static String history(String panelId) => 'cached_${panelId}_history';
  static String enerji(String panelId) => 'cached_${panelId}_enerji';
  static String enerjiSaat(String panelId) => 'cached_${panelId}_enerji_saat';
  static String notifications(String panelId) => 'cached_${panelId}_notifications';
  static String lastSyncTime(String panelId) => 'cached_${panelId}_last_sync_time';
  static String historyInterval(String panelId, String date) => 'cached_${panelId}_history_interval_$date';
}

/// Tek panel dönemindeki un-prefixed önbellek anahtarlarını bir defaya mahsus
/// 'legacy' panel önekine taşır. İdempotenttir; 'cache_migrated_v2' bayrağına bakar.
Future<void> migrateCacheToV2(SharedPreferences prefs) async {
  if (prefs.getBool(PanelCacheKeys.flagMigratedV2) == true) {
    return;
  }

  const legacyId = 'legacy';

  // 1. cached_history -> cached_legacy_history
  final oldHistory = prefs.getString('cached_history');
  if (oldHistory != null) {
    await prefs.setString(PanelCacheKeys.history(legacyId), oldHistory);
    await prefs.remove('cached_history');
  }

  // 2. cached_enerji -> cached_legacy_enerji
  final oldEnerji = prefs.getDouble('cached_enerji');
  if (oldEnerji != null) {
    await prefs.setDouble(PanelCacheKeys.enerji(legacyId), oldEnerji);
    await prefs.remove('cached_enerji');
  }

  // 3. cached_enerji_saat -> cached_legacy_enerji_saat
  final oldEnerjiSaat = prefs.getInt('cached_enerji_saat');
  if (oldEnerjiSaat != null) {
    await prefs.setInt(PanelCacheKeys.enerjiSaat(legacyId), oldEnerjiSaat);
    await prefs.remove('cached_enerji_saat');
  }

  // 4. cached_notifications & cached_db_notifications -> cached_legacy_notifications (birleşir)
  final oldNotif = prefs.getString('cached_notifications') ?? prefs.getString('cached_db_notifications');
  if (oldNotif != null) {
    await prefs.setString(PanelCacheKeys.notifications(legacyId), oldNotif);
  }
  await prefs.remove('cached_notifications');
  await prefs.remove('cached_db_notifications');

  // 5. last_sync_time -> cached_legacy_last_sync_time
  final oldSyncTime = prefs.getString('last_sync_time');
  if (oldSyncTime != null) {
    await prefs.setString(PanelCacheKeys.lastSyncTime(legacyId), oldSyncTime);
    await prefs.remove('last_sync_time');
  }

  // 6. cached_history_interval_${date} -> cached_legacy_history_interval_${date}
  final allKeys = prefs.getKeys().toList();
  const intervalPrefix = 'cached_history_interval_';
  for (final key in allKeys) {
    if (key.startsWith(intervalPrefix)) {
      final date = key.substring(intervalPrefix.length);
      final value = prefs.getString(key);
      if (value != null) {
        await prefs.setString(PanelCacheKeys.historyInterval(legacyId, date), value);
      }
      await prefs.remove(key);
    }
  }

  // Bayrağı işaretle
  await prefs.setBool(PanelCacheKeys.flagMigratedV2, true);
}

/// 'cached_' ile başlayan tüm anahtarları ve 'last_sync_time'ı temizler.
/// chartConfigs, tema ve notify* ayarları korunur.
Future<void> clearAllCachedData(SharedPreferences prefs) async {
  final keys = prefs.getKeys().toList();
  for (final key in keys) {
    if (key.startsWith('cached_') || key == 'last_sync_time') {
      await prefs.remove(key);
    }
  }
}

/// SolarData listesini SharedPreferences üzerinde saklanmak üzere JSON string'e dönüştürür.
String encodeCachedHistory(Iterable<SolarData?> history) {
  final validList = history.whereType<SolarData>().map((e) => e.toJson()).toList();
  return jsonEncode(validList);
}

/// SharedPreferences'tan okunan JSON string'i güvenli biçimde [SolarData] listesine dönüştürür.
///
/// Bozuk JSON, geçersiz tipler veya null girişlerde uygulama çökmez; hata [debugPrint] ile
/// günlüğe kaydedilir ve boş liste döndürülür.
/// FIX A gereği: Zaman damgası (`zaman_damgasi`) bulunmayan veya null olan kayıtlar atlanır
/// (böylece varsayılan `DateTime.now()` atanarak veri bayatlık kontrolü yanıltılmaz).
List<SolarData> parseCachedHistory(String? jsonStr) {
  if (jsonStr == null || jsonStr.trim().isEmpty) {
    return [];
  }

  try {
    final decoded = jsonDecode(jsonStr);
    if (decoded is! List) {
      debugPrint('parseCachedHistory: Beklenen List yerine ${decoded.runtimeType} geldi.');
      return [];
    }

    final List<SolarData> result = [];
    for (final item in decoded) {
      if (item is! Map) {
        debugPrint('parseCachedHistory: Liste elemanı Map değil (${item.runtimeType}), atlandı.');
        continue;
      }
      final map = Map<String, dynamic>.from(item);

      final data = SolarData.fromJsonOrNull(map);
      if (data == null) {
        debugPrint('parseCachedHistory: Geçersiz veya zaman damgası bozuk kayıt atlandı: $map');
        continue;
      }
      result.add(data);
    }
    return result;
  } catch (e) {
    debugPrint('parseCachedHistory: JSON ayrıştırma hatası: $e');
    return [];
  }
}
