import 'package:cloud_firestore/cloud_firestore.dart';
import '../models/panel.dart';

/// Panel nesnesine göre Firestore koleksiyon yollarını ve referanslarını üreten yardımcı sınıf.
/// Tüm yollar TEK kaynaktan (path string'leri) üretilir; CollectionReference'lar db.collection(path) kullanır.
class PanelPaths {
  final Panel panel;

  const PanelPaths(this.panel);

  /// Dakikalık ölçüm koleksiyon yolu.
  String get dakikalikPath => panel.eskiYol
      ? 'sensorVerisi/olcumler/dakikalik'
      : 'paneller/${panel.id}/dakikalik';

  /// Saatlik enerji özeti koleksiyon yolu.
  String get saatlikPath => panel.eskiYol
      ? 'sensorVerisi/olcumler/saatlik'
      : 'paneller/${panel.id}/saatlik';

  /// Günlük enerji özetleri koleksiyon yolu (Cloud Functions yazar).
  String get gunlukPath => panel.eskiYol
      ? 'sensorVerisi/olcumler/gunluk'
      : 'paneller/${panel.id}/gunluk';

  /// Bildirimler koleksiyon yolu.
  String get bildirimlerPath => panel.eskiYol
      ? 'bildirimler'
      : 'paneller/${panel.id}/bildirimler';

  /// Yalnızca kimliği bilinen bir panelin bildirim koleksiyon yolu
  /// (push bildirimi verisindeki `panelId` için).
  static String bildirimlerPathFor(String panelId) =>
      panelId == Panel.legacyId ? 'bildirimler' : 'paneller/$panelId/bildirimler';

  /// Dakikalık ölçüm koleksiyon referansı.
  CollectionReference<Map<String, dynamic>> dakikalikRef(FirebaseFirestore db) =>
      db.collection(dakikalikPath);

  /// Saatlik enerji özeti koleksiyon referansı.
  CollectionReference<Map<String, dynamic>> saatlikRef(FirebaseFirestore db) =>
      db.collection(saatlikPath);

  /// Günlük enerji özetleri koleksiyon referansı.
  CollectionReference<Map<String, dynamic>> gunlukRef(FirebaseFirestore db) =>
      db.collection(gunlukPath);

  /// Bildirimler koleksiyon referansı.
  CollectionReference<Map<String, dynamic>> bildirimlerRef(FirebaseFirestore db) =>
      db.collection(bildirimlerPath);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PanelPaths &&
          panel.id == other.panel.id &&
          panel.eskiYol == other.panel.eskiYol;

  @override
  int get hashCode => Object.hash(panel.id, panel.eskiYol);
}
