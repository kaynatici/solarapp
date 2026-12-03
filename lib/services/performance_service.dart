import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

import '../models/expected_production.dart';
import '../models/panel.dart';
import '../services/panel_paths.dart';

/// Spark planında sunucu kodu olmadığından saatlik özetleri ve kalibrasyonu
/// uygulama hesaplar:
///
/// * Tamamlanmış saatler ham ölçümlerden özetlenip `saatlik/{YYYY-MM-DDTHH}`
///   belgelerine yazılır (aynı saat iki kez yazılırsa sonuç değişmez). Böylece
///   kalibrasyon ve geçmiş için binlerce ham ölçüm yerine birkaç yüz özet okunur.
/// * Panel kalibre değilse son 14 günün özetlerinden katsayılar bulunur ve
///   panel belgesine yazılır.
class PerformanceService {
  final FirebaseFirestore _db;
  final Panel panel;
  final DateTime Function() _now;

  /// Uygulama uzun süre açılmazsa en fazla bu kadar geriye gidilerek özet çıkarılır.
  static const Duration backfillWindow = Duration(hours: 48);

  final List<HourSummary> _stored = [];
  bool _loaded = false;
  DateTime? _summarizedUntil;

  PerformanceService({required this.panel, FirebaseFirestore? firestore, DateTime Function()? now})
      : _db = firestore ?? FirebaseFirestore.instance,
        _now = now ?? DateTime.now;

  PanelPaths get _paths => PanelPaths(panel);
  DocumentReference<Map<String, dynamic>> get _panelRef => _db.collection('paneller').doc(panel.id);

  /// Özetleri günceller, gerekirse kalibrasyonu yapar; son 14 günün saatlerini
  /// ve içinde bulunulan (yarım) saati döner.
  Future<List<HourSummary>> refresh(Map<String, dynamic>? panelDoc) async {
    final now = _now();
    final currentHour = HourSummary.hourStartOf(now);

    if (!_loaded) {
      final since = now.subtract(const Duration(days: ExpectedModel.gunPenceresi));
      final snap = await _paths
          .saatlikRef(_db)
          .where('zaman_damgasi', isGreaterThanOrEqualTo: Timestamp.fromDate(since))
          .orderBy('zaman_damgasi')
          .get();
      _stored
        ..clear()
        ..addAll(snap.docs.map((d) => HourSummary.fromJson(d.data())).whereType<HourSummary>());
      _loaded = true;
      if (_stored.isNotEmpty) {
        _summarizedUntil = _stored.map((s) => s.start).reduce((a, b) => a.isAfter(b) ? a : b).add(const Duration(hours: 1));
      }
    }

    // 1. Eksik tamamlanmış saatleri özetle
    final earliest = currentHour.subtract(backfillWindow);
    var from = _summarizedUntil ?? earliest;
    if (from.isBefore(earliest)) from = earliest;
    if (from.isBefore(currentHour)) {
      final raw = await _rawRange(from, currentHour);
      final fresh = HourSummary.summarize(raw);
      if (fresh.isNotEmpty) {
        final batch = _db.batch();
        for (final s in fresh) {
          batch.set(_paths.saatlikRef(_db).doc(s.key), {
            ...s.toMap(),
            'zaman_damgasi': Timestamp.fromDate(s.start),
          });
        }
        try {
          await batch.commit();
        } catch (e) {
          debugPrint('Saatlik özetler yazılamadı: $e');
        }
        final keys = fresh.map((s) => s.key).toSet();
        _stored
          ..removeWhere((s) => keys.contains(s.key))
          ..addAll(fresh);
      }
      _summarizedUntil = currentHour;
    }

    // 2. Kalibrasyon (yalnızca tamamlanmış saatlerle)
    if (panelDoc != null && Calibration.fromJson(panelDoc['kalibrasyon']) == null) {
      final startMs = panelDoc['kalibrasyonBaslangicMs'];
      final windowStart = now.subtract(const Duration(days: ExpectedModel.gunPenceresi));
      final candidates = _stored.where((s) =>
          !s.start.isBefore(windowStart) &&
          (startMs is! num || s.start.millisecondsSinceEpoch >= startMs));
      final cal = fitCalibration(candidates);
      if (cal != null) {
        try {
          await _panelRef.update({'kalibrasyon': {...cal.toJson(), 'zamanMs': now.millisecondsSinceEpoch}});
        } catch (e) {
          debugPrint('Kalibrasyon kaydedilemedi: $e');
        }
      }
    }

    // 3. İçinde bulunulan saat
    final partial = HourSummary.summarize(await _rawRange(currentHour, now.add(const Duration(minutes: 5))));

    final startMs = panelDoc?['kalibrasyonBaslangicMs'];
    final windowStart = now.subtract(const Duration(days: ExpectedModel.gunPenceresi));
    return [
      ..._stored.where((s) =>
          !s.start.isBefore(windowStart) &&
          // Kalibrasyon sıfırlandıysa ilerleme yeniden sayılır
          (Calibration.fromJson(panelDoc?['kalibrasyon']) != null ||
              startMs is! num ||
              s.start.millisecondsSinceEpoch >= startMs)),
      ...partial,
    ]..sort((a, b) => a.start.compareTo(b.start));
  }

  /// Kalibrasyonu siler; yalnızca bundan sonraki saatlerle yeniden öğrenilir.
  Future<void> resetCalibration() => _panelRef.update({
        'kalibrasyon': FieldValue.delete(),
        'kalibrasyonBaslangicMs': _now().millisecondsSinceEpoch,
      });

  Future<List<Map<String, dynamic>>> _rawRange(DateTime start, DateTime endExclusive) async {
    final snap = await _paths
        .dakikalikRef(_db)
        .where('zaman_damgasi', isGreaterThanOrEqualTo: Timestamp.fromDate(start))
        .where('zaman_damgasi', isLessThan: Timestamp.fromDate(endExclusive))
        .orderBy('zaman_damgasi')
        .get();
    return snap.docs.map((d) => d.data()).toList();
  }
}
