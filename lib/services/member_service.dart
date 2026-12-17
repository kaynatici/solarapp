import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';

import '../models/panel.dart';

/// Panelin bir üyesi veya katılma isteği bırakan bir kullanıcı.
class PanelMember {
  final String uid;

  /// Kullanıcı adı; eski üyelik kayıtlarında yoktur.
  final String? ad;
  final PanelRole role;

  const PanelMember({required this.uid, this.ad, required this.role});

  String get displayName => (ad == null || ad!.isEmpty) ? 'Kullanıcı ${uid.length > 6 ? uid.substring(0, 6) : uid}' : ad!;
}

/// Üyeler (katılma sırasıyla) ve onay bekleyen istekler.
class MembersView {
  final List<PanelMember> members;
  final List<PanelMember> pending;

  const MembersView({required this.members, required this.pending});

  /// [panel] panel belgesi, [adlar] `uyelikler` belgelerinin uid -> ad eşlemesi.
  factory MembersView.from(Map<String, dynamic> panel, Map<String, String?> adlar) {
    final list = PanelMembership.of(panel);
    return MembersView(
      members: [
        for (final uid in list.uyeUidler) PanelMember(uid: uid, ad: adlar[uid], role: list.roleOf(uid)),
      ],
      pending: [
        for (final e in adlar.entries)
          if (!list.uyeUidler.contains(e.key)) PanelMember(uid: e.key, ad: e.value, role: PanelRole.izleyici),
      ],
    );
  }
}

/// Panel belgesindeki `uyeUidler` ve `roller` alanları; değişiklikler yeni bir
/// kopya üretir ve güvenlik kurallarının beklediği tam eşlemeyi yazar.
class PanelMembership {
  final List<String> uyeUidler;
  final Map<String, String>? roller;

  const PanelMembership(this.uyeUidler, this.roller);

  factory PanelMembership.of(Map<String, dynamic> panel) => PanelMembership(
        (panel['uyeUidler'] as List<dynamic>? ?? const []).map((e) => e.toString()).toList(),
        PanelRole.parseMap(panel['roller']),
      );

  PanelRole roleOf(String uid) => PanelRole.of(uid, uyeUidler: uyeUidler, roller: roller);

  PanelMembership _copy(List<String> uids, [Map<String, PanelRole> changes = const {}]) =>
      PanelMembership(uids, {for (final u in uids) u: (changes[u] ?? roleOf(u)).name});

  /// [uid]'yi (gerekirse listenin sonuna ekleyerek) [role] yapar.
  PanelMembership withRole(String uid, PanelRole role) =>
      _copy([...uyeUidler, if (!uyeUidler.contains(uid)) uid], {uid: role});

  PanelMembership without(String uid) => _copy(uyeUidler.where((u) => u != uid).toList());

  Map<String, dynamic> toUpdate() => {'uyeUidler': uyeUidler, 'roller': roller};
}

/// Panel kullanıcılarını yönetir. Yalnızca sahip kullanabilir (kurallar denetler).
class MemberService {
  final String panelId;
  final FirebaseFirestore? _firestore;

  MemberService({required this.panelId, FirebaseFirestore? firestore}) : _firestore = firestore;

  FirebaseFirestore get _db => _firestore ?? FirebaseFirestore.instance;
  DocumentReference<Map<String, dynamic>> get _panel => _db.collection('paneller').doc(panelId);
  CollectionReference<Map<String, dynamic>> get _uyelikler => _panel.collection('uyelikler');

  /// Üyeleri ve istekleri canlı izler.
  Stream<MembersView> watch() {
    Map<String, dynamic>? panel;
    Map<String, String?>? adlar;
    final subs = <StreamSubscription<Object?>>[];
    late final StreamController<MembersView> controller;

    void emit() {
      if (panel != null && adlar != null) controller.add(MembersView.from(panel!, adlar!));
    }

    controller = StreamController<MembersView>(
      onListen: () {
        subs.add(_panel.snapshots().listen((d) {
          panel = d.data();
          emit();
        }, onError: controller.addError));
        subs.add(_uyelikler.snapshots().listen((s) {
          adlar = {for (final d in s.docs) d.id: d.data()['ad']?.toString()};
          emit();
        }, onError: controller.addError));
      },
      onCancel: () => Future.wait([for (final s in subs) s.cancel()]),
    );
    return controller.stream;
  }

  /// İsteği onaylar veya üyenin rolünü değiştirir.
  Future<void> setRole(String uid, PanelRole role) => _change((m) => m.withRole(uid, role));

  /// İsteği reddeder; kullanıcı doğru kodla yeniden istek bırakabilir.
  Future<void> reject(String uid) => _uyelikler.doc(uid).delete().timeout(_timeout);

  /// Üyeyi panelden çıkarır; erişimi hemen kesilir.
  Future<void> remove(String uid) => _change((m) => m.without(uid), deleteUid: uid);

  static const Duration _timeout = Duration(seconds: 15);

  // Aynı anda yapılan değişiklikler birbirini ezmesin diye güncel belge okunup yazılır.
  Future<void> _change(PanelMembership Function(PanelMembership current) apply, {String? deleteUid}) =>
      _db.runTransaction((tx) async {
        final doc = await tx.get(_panel);
        tx.update(_panel, apply(PanelMembership.of(doc.data() ?? const {})).toUpdate());
        if (deleteUid != null) tx.delete(_uyelikler.doc(deleteUid));
      }, timeout: _timeout);
}
