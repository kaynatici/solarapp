import 'dart:async';
import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:shared_preferences/shared_preferences.dart';
import '../models/panel.dart';

/// Kullanıcının yetkili olduğu panellerin yönetimi, Firestore sorgusu,
/// aktif panel seçimi ve çevrimdışı önbellekleme servisi.
class PanelRepository {
  final FirebaseFirestore? _firestore;

  PanelRepository({FirebaseFirestore? firestore}) : _firestore = firestore;

  FirebaseFirestore get _db => _firestore ?? FirebaseFirestore.instance;

  static const String kSelectedPanelKey = 'selected_panel_id';
  static String cachedPanelsKey(String uid) => 'cached_user_panels_$uid';

  /// Kullanıcının `uyeUidler` listesinde bulunduğu tüm panelleri çeker.
  Future<List<Panel>> fetchPanelsForUser(String uid) async {
    final snapshot = await _db
        .collection('paneller')
        .where('uyeUidler', arrayContains: uid)
        .get();

    return snapshot.docs.map((doc) => Panel.fromFirestore(doc)).toList();
  }

  /// [ids] panellerinden, kullanıcının isteği hâlâ duranları döner (sahip
  /// reddettiyse istek belgesi silinmiştir).
  Future<List<String>> fetchPendingPanels(String uid, List<String> ids) async {
    final docs = await Future.wait([
      for (final id in ids) _db.collection('paneller').doc(id).collection('uyelikler').doc(uid).get(),
    ]);
    return [
      for (var i = 0; i < ids.length; i++)
        if (docs[i].exists) ids[i],
    ];
  }

  /// Panelin elektrik birim fiyatını (TL/kWh) kaydeder; tüm üyeler aynı fiyatı görür.
  ///
  /// Sunucu onayladıysa true; bağlantı yoksa false döner ve Firestore kaydı
  /// bağlantı gelince gönderir.
  Future<bool> saveBirimFiyat(String panelId, double value) async {
    try {
      await _db.collection('paneller').doc(panelId).update({'birimFiyat': value}).timeout(const Duration(seconds: 8));
      return true;
    } on TimeoutException {
      return false;
    }
  }

  /// Aktif paneli belirleyen saf fonksiyon.
  /// 1. Kullanıcının paneli yoksa null döner.
  /// 2. [savedPanelId] varsa ve kullanıcının panelleri arasında bulunuyorsa onu seçer.
  /// 3. Kayıtlı panel silinmişse veya kullanıcı üyelikten çıkarılmışsa ilk paneli seçer (fallback).
  static Panel? resolveActivePanel({
    required List<Panel> userPanels,
    String? savedPanelId,
  }) {
    if (userPanels.isEmpty) return null;
    if (savedPanelId != null && savedPanelId.isNotEmpty) {
      final match = userPanels.where((p) => p.id == savedPanelId);
      if (match.isNotEmpty) return match.first;
    }
    return userPanels.first;
  }

  /// SharedPreferences'ta kayıtlı seçili panel kimliğini döner.
  String? getSelectedPanelId(SharedPreferences prefs) {
    return prefs.getString(kSelectedPanelKey);
  }

  /// SharedPreferences'a seçilen panel kimliğini kaydeder.
  Future<void> setSelectedPanelId(SharedPreferences prefs, String panelId) async {
    await prefs.setString(kSelectedPanelKey, panelId);
  }

  /// Panel listesini çevrimdışı kullanım için JSON formatına serileştiren saf fonksiyon.
  static String encodePanels(List<Panel> panels) {
    return jsonEncode(panels.map((p) => p.toMapWithId()).toList());
  }

  /// Çevrimdışı önbelleğe alınmış panel JSON dizisini ayrıştıran saf fonksiyon.
  /// Hata veya bozuk JSON durumunda çökmez, boş liste döner ve hatayı loglar.
  static List<Panel> parseCachedPanels(String? jsonStr) {
    if (jsonStr == null || jsonStr.trim().isEmpty) return const [];
    try {
      final decoded = jsonDecode(jsonStr);
      if (decoded is! List) {
        debugPrint('PanelRepository.parseCachedPanels: Beklenen List yerine ${decoded.runtimeType} geldi.');
        return const [];
      }
      final list = <Panel>[];
      for (final item in decoded) {
        if (item is Map<String, dynamic>) {
          final id = item['id']?.toString() ?? '';
          if (id.isNotEmpty) {
            list.add(Panel.fromJson(id, item));
          }
        } else if (item is Map) {
          final map = Map<String, dynamic>.from(item);
          final id = map['id']?.toString() ?? '';
          if (id.isNotEmpty) {
            list.add(Panel.fromJson(id, map));
          }
        }
      }
      return list;
    } catch (e) {
      debugPrint('PanelRepository.parseCachedPanels: JSON ayrıştırma hatası: $e');
      return const [];
    }
  }

  /// SharedPreferences'taki kullanıcıya özel önbelleğe alınmış panel listesini döner.
  List<Panel> getCachedPanels(SharedPreferences prefs, String uid) {
    return parseCachedPanels(prefs.getString(cachedPanelsKey(uid)));
  }

  /// Başarıyla çekilen panel listesini SharedPreferences'a kullanıcıya özel anahtarla önbelleğe yazar.
  Future<void> saveCachedPanels(SharedPreferences prefs, String uid, List<Panel> panels) async {
    await prefs.setString(cachedPanelsKey(uid), encodePanels(panels));
  }

  /// Kullanıcı oturumu kapandığında önbelleği temizler (kullanıcılar arası sızıntı engellenir).
  Future<void> clearCachedPanels(SharedPreferences prefs, String uid) async {
    await prefs.remove(cachedPanelsKey(uid));
  }
}
