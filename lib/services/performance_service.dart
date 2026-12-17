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

  /// İzleyiciler özet ve kalibrasyon yazamaz; yalnızca kendi ekranları için hesaplar.
  final bool canWrite;

  /// Uygulama uzun süre açılmazsa en fazla bu kadar geriye gidilerek özet çıkarılır.
  static const Duration backfillWindow = Duration(days: 7);

  /// Cihaz bekletilmiş ölçümleri geç gönderebilir: bu süre içindeki eksik
  /// saatler, saatte bir yeniden özetlenir.
  static const Duration recheckWindow = Duration(hours: 48);
  static const Duration writeTimeout = Duration(seconds: 10);

  /// Kayda geçen özetler yalnızca sunucudaki veriden hesaplanır; çevrimdışı
  /// önbellek eksik olabilir.
  static const GetOptions _server = GetOptions(source: Source.server);

  final List<HourSummary> _stored = [];
  bool _loaded = false;

  /// Özetlerin en son güncellendiği saat.
  DateTime? _summarizedAt;

  PerformanceService({
    required this.panel,
    this.canWrite = true,
    FirebaseFirestore? firestore,
    DateTime Function()? now,
  })
      : _db = firestore ?? FirebaseFirestore.instance,
        _now = now ?? DateTime.now;

  PanelPaths get _paths => PanelPaths(panel);
  DocumentReference<Map<String, dynamic>> get _panelRef => _db.collection('paneller').doc(panel.id);

  /// Ham ölçümlerden (yeniden) özetlenecek saatler, bitişik olanlar birleştirilmiş
  /// [başlangıç, bitiş) aralıkları olarak.
  ///
  /// Hiç özetlenmemiş saatler [backfillWindow] kadar, beklenenden az kayıtlı
  /// saatler ise [recheckWindow] kadar geriye gidilerek seçilir.
  static List<({DateTime start, DateTime end})> hoursToSummarize({
    required Iterable<HourSummary> stored,
    required DateTime currentHour,
    required int intervalMinutes,
  }) {
    const hour = Duration(hours: 1);
    final counts = {for (final s in stored) s.start: s.kayit};
    final last = counts.keys.fold<DateTime?>(null, (m, t) => m == null || t.isAfter(m) ? t : m);
    final expected = 60 / (intervalMinutes < 1 ? 1 : intervalMinutes);
    final recheckFrom = currentHour.subtract(recheckWindow);

    final ranges = <({DateTime start, DateTime end})>[];
    for (var h = currentHour.subtract(backfillWindow); h.isBefore(currentHour); h = h.add(hour)) {
      final isNew = last == null || h.isAfter(last);
      final isIncomplete = !h.isBefore(recheckFrom) && (counts[h] ?? 0) < expected * 0.9;
      if (!isNew && !isIncomplete) continue;
      if (ranges.isNotEmpty && ranges.last.end == h) {
        ranges.last = (start: ranges.last.start, end: h.add(hour));
      } else {
        ranges.add((start: h, end: h.add(hour)));
      }
    }
    return ranges;
  }

  /// Özetleri günceller, gerekirse kalibrasyonu yapar; son 14 günün saatlerini
  /// ve içinde bulunulan (yarım) saati döner.
  ///
  /// Sunucuya ulaşılamazsa hiçbir şey yazılmaz, eldeki özetler döner.
  Future<List<HourSummary>> refresh(Map<String, dynamic>? panelDoc) async {
    try {
      return await _refresh(panelDoc);
    } on FirebaseException catch (e) {
      if (e.code != 'unavailable') rethrow;
      final now = _now();
      final stored = _loaded ? _stored : await _loadStored(now, const GetOptions(source: Source.cache));
      return _visible(stored, panelDoc, now);
    }
  }

  Future<List<HourSummary>> _loadStored(DateTime now, GetOptions options) async {
    final since = now.subtract(const Duration(days: ExpectedModel.gunPenceresi));
    final snap = await _paths
        .saatlikRef(_db)
        .where('zaman_damgasi', isGreaterThanOrEqualTo: Timestamp.fromDate(since))
        .orderBy('zaman_damgasi')
        .get(options);
    return snap.docs.map((d) => HourSummary.fromJson(d.data())).whereType<HourSummary>().toList();
  }

  Future<List<HourSummary>> _refresh(Map<String, dynamic>? panelDoc) async {
    final now = _now();
    final currentHour = HourSummary.hourStartOf(now);

    if (!_loaded) {
      final docs = await _loadStored(now, _server);
      _stored
        ..clear()
        ..addAll(docs);
      _loaded = true;
    }

    // 1. Eksik tamamlanmış saatleri özetle (saatte bir)
    if (_summarizedAt != currentHour) {
      final ranges = hoursToSummarize(
        stored: _stored,
        currentHour: currentHour,
        intervalMinutes: panel.olcumAraligiDk,
      );
      final counts = {for (final s in _stored) s.start: s.kayit};
      final fresh = <HourSummary>[];
      for (final r in ranges) {
        final hours = HourSummary.summarize(await _rawRange(r.start, r.end));
        // Yalnızca yeni kayıt gelen saatler yazılır
        fresh.addAll(hours.where((h) => h.kayit > (counts[h.start] ?? 0)));
      }
      if (fresh.isNotEmpty) {
        if (canWrite) {
          final batch = _db.batch();
          for (final s in fresh) {
            batch.set(_paths.saatlikRef(_db).doc(s.key), {
              ...s.toMap(),
              'zaman_damgasi': Timestamp.fromDate(s.start),
            });
          }
          try {
            await batch.commit().timeout(writeTimeout);
          } catch (e) {
            debugPrint('Saatlik özetler yazılamadı: $e');
          }
        }
        final keys = fresh.map((s) => s.key).toSet();
        _stored
          ..removeWhere((s) => keys.contains(s.key))
          ..addAll(fresh);
      }
      _summarizedAt = currentHour;
    }

    // 2. Kalibrasyon (yalnızca tamamlanmış saatlerle)
    if (canWrite && panelDoc != null && Calibration.fromJson(panelDoc['kalibrasyon']) == null) {
      final startMs = panelDoc['kalibrasyonBaslangicMs'];
      final windowStart = now.subtract(const Duration(days: ExpectedModel.gunPenceresi));
      final candidates = _stored.where((s) =>
          !s.start.isBefore(windowStart) &&
          (startMs is! num || s.start.millisecondsSinceEpoch >= startMs));
      final cal = fitCalibration(candidates);
      if (cal != null) {
        try {
          await _panelRef.update({'kalibrasyon': {...cal.toJson(), 'zamanMs': now.millisecondsSinceEpoch}}).timeout(writeTimeout);
        } catch (e) {
          debugPrint('Kalibrasyon kaydedilemedi: $e');
        }
      }
    }

    // 3. İçinde bulunulan saat
    final partial = HourSummary.summarize(await _rawRange(currentHour, now.add(const Duration(minutes: 5))));

    return _visible([..._stored, ...partial], panelDoc, now);
  }

  /// Gösterilecek saatler: son 14 gün; kalibrasyon sıfırlandıysa ilerleme yeniden sayılır.
  static List<HourSummary> _visible(List<HourSummary> hours, Map<String, dynamic>? panelDoc, DateTime now) {
    final startMs = panelDoc?['kalibrasyonBaslangicMs'];
    final windowStart = now.subtract(const Duration(days: ExpectedModel.gunPenceresi));
    final calibrated = Calibration.fromJson(panelDoc?['kalibrasyon']) != null;
    return hours
        .where((s) =>
            !s.start.isBefore(windowStart) &&
            (calibrated || startMs is! num || s.start.millisecondsSinceEpoch >= startMs))
        .toList()
      ..sort((a, b) => a.start.compareTo(b.start));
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
        .get(_server);
    return snap.docs.map((d) => d.data()).toList();
  }
}
