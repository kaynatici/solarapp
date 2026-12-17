// Firestore sınıfları yalnızca get() seçeneklerini yakalamak için taklit edilir.
// ignore_for_file: subtype_of_sealed_class, must_be_immutable
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:solar_app/models/panel.dart';
import 'package:solar_app/services/panel_paths.dart';
import 'package:solar_app/services/report_service.dart';
import 'package:solar_app/services/solar_repository.dart';

class _Snapshot extends Fake implements QuerySnapshot<Map<String, dynamic>> {
  @override
  List<QueryDocumentSnapshot<Map<String, dynamic>>> get docs => const [];
}

/// Sorgu zincirinde hep kendini döndürür, get() kaynağını kaydeder.
class _Collection implements CollectionReference<Map<String, dynamic>> {
  final List<Source?> sources = [];

  @override
  Future<QuerySnapshot<Map<String, dynamic>>> get([GetOptions? options]) async {
    sources.add(options?.source);
    return _Snapshot();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => this;
}

class _Firestore extends Fake implements FirebaseFirestore {
  final _Collection col = _Collection();

  @override
  CollectionReference<Map<String, dynamic>> collection(String collectionPath) => col;
}

void main() {
  const paths = PanelPaths(Panel(
    id: 'P1',
    ad: 'P',
    enlem: 0,
    boylam: 0,
    birimFiyat: 1,
    olcumAraligiDk: 10,
    uyeUidler: [],
  ));

  Future<List<Source?>> rawSources({required bool serverOnly}) async {
    final db = _Firestore();
    final repo = SolarRepository(firestore: db, paths: paths)..dbUsesIntTimestamp = false;
    await ReportService.fetchReportData(
      firestore: db,
      repository: repo,
      start: DateTime(2025),
      end: DateTime(2025, 1, 2),
      serverOnly: serverOnly,
    );
    return db.col.sources;
  }

  test('Rapor ham verisi yalnızca sunucudan okunur', () async {
    expect(await rawSources(serverOnly: true), [Source.server]);
  });

  test('Geçmiş sekmesi çevrimdışı önbelleği kullanabilir', () async {
    expect(await rawSources(serverOnly: false), [Source.serverAndCache]);
  });

  test('Günlük özetler yalnızca sunucudan okunur', () async {
    final db = _Firestore();
    await ReportService.loadDailySummaries(
      paths: paths,
      firestore: db,
      startKey: '2025-01-01',
      endKey: '2025-01-31',
    );
    expect(db.col.sources, [Source.server]);
  });
}
