// Firestore sınıfları yalnızca sorgu akışını denetlemek için taklit edilir.
// ignore_for_file: subtype_of_sealed_class, must_be_immutable
import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:solar_app/services/live_series_service.dart';
import 'package:solar_app/services/solar_repository.dart';

class _Metadata extends Fake implements SnapshotMetadata {
  @override
  bool get isFromCache => false;
}

class _Snapshot extends Fake implements QuerySnapshot<Map<String, dynamic>> {
  @override
  List<QueryDocumentSnapshot<Map<String, dynamic>>> get docs => const [];

  @override
  SnapshotMetadata get metadata => _Metadata();
}

class _Collection implements CollectionReference<Map<String, dynamic>> {
  final List<StreamController<QuerySnapshot<Map<String, dynamic>>>> listeners = [];
  Completer<void>? gate;

  @override
  Future<QuerySnapshot<Map<String, dynamic>>> get([GetOptions? options]) async {
    await gate?.future;
    return _Snapshot();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) {
    if (invocation.memberName == #snapshots) {
      final c = StreamController<QuerySnapshot<Map<String, dynamic>>>();
      listeners.add(c);
      return c.stream;
    }
    return this;
  }
}

class _Firestore extends Fake implements FirebaseFirestore {
  final _Collection col = _Collection();

  @override
  CollectionReference<Map<String, dynamic>> collection(String collectionPath) => col;
}

void main() {
  (LiveSeriesService, _Collection) make() {
    final db = _Firestore();
    final repo = SolarRepository(firestore: db)..dbUsesIntTimestamp = false;
    return (LiveSeriesService(firestore: db, repository: repo), db.col);
  }

  test('Yeniden deneme aralığı artar ve 10 dakikada sabitlenir', () {
    expect([0, 1, 2, 4, 5, 50].map((i) => LiveSeriesService.retryDelay(i).inSeconds), [30, 60, 120, 480, 600, 600]);
  });

  testWidgets('Sunucu hatasıyla kapanan dinleyici yeniden kurulur; internet kesintisi sayılmaz', (tester) async {
    final (service, col) = make();
    await service.initialize();
    expect(col.listeners.length, 1);

    col.listeners.last.addError(FirebaseException(plugin: 'cloud_firestore', code: 'resource-exhausted'));
    await tester.pump();
    expect(service.isConnected, isTrue);
    await tester.pump(const Duration(seconds: 29));
    expect(col.listeners.length, 1);
    await tester.pump(const Duration(seconds: 2));
    expect(col.listeners.length, 2);

    // Çıkışta bekleyen deneme iptal edilir
    col.listeners.last.addError(FirebaseException(plugin: 'cloud_firestore', code: 'resource-exhausted'));
    await tester.pump();
    service.stopListening();
    await tester.pump(const Duration(minutes: 20));
    expect(col.listeners.length, 2);
    service.dispose();
  });

  testWidgets('Yükleme sürerken kapatılan servis dinleyici açmaz', (tester) async {
    final (service, col) = make();
    col.gate = Completer<void>();
    final loading = service.initialize();
    await tester.pump();
    service.dispose();
    col.gate!.complete();
    await loading;
    expect(col.listeners, isEmpty);
  });
}
