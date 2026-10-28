import 'dart:convert';
import 'package:flutter/foundation.dart';
import '../models/solar_data.dart';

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
