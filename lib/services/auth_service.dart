import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';

import '../models/panel.dart';

/// Kullanıcıya gösterilebilir hata.
class AuthFailure implements Exception {
  final String message;
  const AuthFailure(this.message);
  @override
  String toString() => message;
}

/// Panele katılma sonucu: panelin ilk üyesi hemen katılır, sonrakiler sahibin
/// onayını bekler.
enum JoinResult { katildi, onayBekliyor }

/// Firebase'e erişen işlemler; testlerde sahtesi verilir.
abstract class AuthBackend {
  Future<void> signIn(String email, String password);

  /// Hesabı açar (ve oturum açar), yeni kullanıcının uid'sini döner.
  Future<String> signUp(String email, String password);

  /// Oturumdaki kullanıcının uid'si.
  String? get currentUid;

  /// Oturumdaki kullanıcıyı siler (yarım kalan kaydı geri almak için).
  Future<void> deleteCurrentUser();

  /// Eşleştirme kodunu kanıtlayıp panele katılır veya katılma isteği bırakır.
  /// Kurallar kodu doğrular.
  Future<JoinResult> joinPanel({required String uid, required String panelId, required String kod});
}

class FirebaseAuthBackend implements AuthBackend {
  final FirebaseAuth? _auth;
  final FirebaseFirestore? _firestore;

  FirebaseAuthBackend({FirebaseAuth? auth, FirebaseFirestore? firestore})
      : _auth = auth,
        _firestore = firestore;

  FirebaseAuth get _a => _auth ?? FirebaseAuth.instance;
  FirebaseFirestore get _db => _firestore ?? FirebaseFirestore.instance;

  @override
  Future<void> signIn(String email, String password) =>
      _a.signInWithEmailAndPassword(email: email, password: password);

  @override
  Future<String> signUp(String email, String password) async {
    final cred = await _a.createUserWithEmailAndPassword(email: email, password: password);
    return cred.user!.uid;
  }

  @override
  String? get currentUid => _a.currentUser?.uid;

  @override
  Future<void> deleteCurrentUser() async => _a.currentUser?.delete();

  @override
  Future<JoinResult> joinPanel({required String uid, required String panelId, required String kod}) async {
    const server = GetOptions(source: Source.server);
    final panel = _db.collection('paneller').doc(panelId);
    final uyelik = panel.collection('uyelikler').doc(uid);

    // Daha önce katılmış veya istek bırakmış olabilir
    if ((await uyelik.get(server)).exists) {
      try {
        await panel.get(server);
        return JoinResult.katildi;
      } on FirebaseException catch (e) {
        if (e.code != 'permission-denied') rethrow;
        return JoinResult.onayBekliyor;
      }
    }

    final kanit = {
      'kod': kod,
      'zaman': FieldValue.serverTimestamp(),
      'ad': AuthService.displayName(_a.currentUser?.email),
    };
    // Panelin üyesi olup olmadığı üye olmadan okunamaz: önce ilk üye (sahip) olarak
    // denenir, kurallar reddederse istek bırakılır. Kod yanlışsa ikisi de reddedilir.
    try {
      await (_db.batch()
            ..set(uyelik, kanit)
            ..update(panel, {
              'uyeUidler': [uid],
              'roller': {uid: PanelRole.sahip.name},
            }))
          .commit();
      return JoinResult.katildi;
    } on FirebaseException catch (e) {
      if (e.code != 'permission-denied') rethrow;
    }
    await (_db.batch()
          ..set(uyelik, kanit)
          ..set(
            _db.collection('kullanicilar').doc(uid),
            {
              'bekleyenPaneller': FieldValue.arrayUnion([panelId])
            },
            SetOptions(merge: true),
          ))
        .commit();
    return JoinResult.onayBekliyor;
  }
}

/// Kullanıcı adı + şifre ile giriş, cihaz ID + eşleştirme kodu ile kayıt.
///
/// Firebase Auth e-posta ister; kullanıcı adı `<ad>@solarapp.local` biçiminde
/// sentetik bir e-postaya çevrilir. Cihazlar `cihaz-<id>@solarapp.local`
/// hesaplarını kullandığından bu önek kullanıcı adlarında yasaktır.
class AuthService {
  static const String emailDomain = 'solarapp.local';
  static const String cihazOneki = 'cihaz-';
  static final RegExp _kullaniciAdiRe = RegExp(r'^[a-z0-9._-]{3,30}$');

  /// Üyelik değiştiğinde (kayıt, cihaz ekleme) artar; AuthGate panelleri yeniden yükler.
  static final ValueNotifier<int> uyelikDegisti = ValueNotifier(0);

  final AuthBackend _backend;

  AuthService({AuthBackend? backend}) : _backend = backend ?? FirebaseAuthBackend();

  /// Geçerliyse küçük harfe çevrilmiş kullanıcı adı, değilse null.
  static String? normalizeKullaniciAdi(String input) {
    final v = input.trim().toLowerCase();
    if (v.startsWith(cihazOneki)) return null;
    return _kullaniciAdiRe.hasMatch(v) ? v : null;
  }

  static String emailFor(String kullaniciAdi) => '$kullaniciAdi@$emailDomain';

  /// Oturumdaki e-postadan ekranda gösterilecek ad.
  static String displayName(String? email) {
    if (email == null || email.isEmpty) return '';
    final suffix = '@$emailDomain';
    return email.endsWith(suffix) ? email.substring(0, email.length - suffix.length) : email;
  }

  Future<void> login(String kullaniciAdi, String sifre) async {
    final raw = kullaniciAdi.trim();
    if (raw.isEmpty || sifre.isEmpty) {
      throw const AuthFailure('Lütfen kullanıcı adı ve şifrenizi girin.');
    }
    // '@' içeriyorsa eski usul e-posta hesabıdır
    final String email;
    if (raw.contains('@')) {
      email = raw;
    } else {
      final ad = normalizeKullaniciAdi(raw);
      if (ad == null) throw const AuthFailure('Kullanıcı adı veya şifre hatalı.');
      email = emailFor(ad);
    }
    try {
      await _backend.signIn(email, sifre);
    } on FirebaseAuthException catch (e) {
      throw AuthFailure(_authMessage(e.code, e.message));
    }
  }

  /// Hesabı açar ve cihaza bağlar. Eşleştirme başarısız olursa hesap silinir.
  Future<JoinResult> register({
    required String kullaniciAdi,
    required String sifre,
    required String cihazId,
    required String eslestirmeKodu,
  }) async {
    final ad = normalizeKullaniciAdi(kullaniciAdi);
    if (ad == null) {
      throw const AuthFailure(
          'Kullanıcı adı 3-30 karakter olmalı; harf, rakam, nokta, tire ve alt çizgi içerebilir ("cihaz-" ile başlayamaz).');
    }
    if (sifre.length < 6) throw const AuthFailure('Şifre en az 6 karakter olmalı.');
    final id = cihazId.trim();
    final kod = eslestirmeKodu.trim();
    if (id.isEmpty || kod.isEmpty) {
      throw const AuthFailure('Cihaz ID ve eşleştirme kodu gerekli.');
    }

    final String uid;
    try {
      uid = await _backend.signUp(emailFor(ad), sifre);
    } on FirebaseAuthException catch (e) {
      throw AuthFailure(_signUpMessage(e.code, e.message));
    }

    final JoinResult result;
    try {
      result = await _backend.joinPanel(uid: uid, panelId: id, kod: kod);
    } on FirebaseException catch (e) {
      // Cihaza bağlanamayan hesap bırakılmaz; kullanıcı adı tekrar kullanılabilsin
      try {
        await _backend.deleteCurrentUser();
      } catch (err) {
        debugPrint('Yarım kalan hesap silinemedi: $err');
      }
      throw AuthFailure(pairingMessage(e.code));
    }
    uyelikDegisti.value++;
    return result;
  }

  /// Giriş yapmış kullanıcının hesabına yeni bir cihaz (panel) ekler.
  Future<JoinResult> addDevice({required String cihazId, required String eslestirmeKodu}) async {
    final id = cihazId.trim();
    final kod = eslestirmeKodu.trim();
    if (id.isEmpty || kod.isEmpty) {
      throw const AuthFailure('Cihaz ID ve eşleştirme kodu gerekli.');
    }
    final uid = _backend.currentUid;
    if (uid == null) throw const AuthFailure('Bu işlem için giriş yapmalısınız.');
    final JoinResult result;
    try {
      result = await _backend.joinPanel(uid: uid, panelId: id, kod: kod);
    } on FirebaseException catch (e) {
      throw AuthFailure(pairingMessage(e.code));
    }
    uyelikDegisti.value++;
    return result;
  }

  /// Eşleştirme hatalarını kullanıcı mesajına çevirir.
  ///
  /// Kurallar "cihaz yok" ile "kod yanlış" durumlarını bilerek ayırt etmez.
  static String pairingMessage(String code) {
    switch (code) {
      case 'permission-denied':
      case 'not-found':
        return 'Cihaz ID veya eşleştirme kodu hatalı. Cihazın en az bir kez internete bağlandığından emin olun.';
      case 'unavailable':
      case 'deadline-exceeded':
        return 'Sunucuya ulaşılamadı. İnternet bağlantınızı kontrol edin.';
      default:
        return 'Cihaz eklenemedi ($code).';
    }
  }

  static String _signUpMessage(String code, String? message) {
    switch (code) {
      case 'email-already-in-use':
        return 'Bu kullanıcı adı alınmış.';
      case 'weak-password':
        return 'Şifre çok zayıf; en az 6 karakter kullanın.';
      case 'operation-not-allowed':
        return 'Firebase projesinde E-posta/Şifre girişi etkin değil.';
      case 'network-request-failed':
        return 'Ağ bağlantısı hatası. İnternet bağlantınızı kontrol edin.';
      default:
        return 'Kayıt başarısız: ${message ?? code}';
    }
  }

  static String _authMessage(String code, String? message) {
    switch (code) {
      case 'user-not-found':
      case 'wrong-password':
      case 'invalid-credential':
      case 'invalid-email':
        return 'Kullanıcı adı veya şifre hatalı.';
      case 'user-disabled':
        return 'Bu hesap devre dışı bırakılmış.';
      case 'too-many-requests':
        return 'Çok fazla başarısız deneme. Lütfen biraz sonra tekrar deneyin.';
      case 'network-request-failed':
        return 'Ağ bağlantısı hatası. İnternet bağlantınızı kontrol edin.';
      default:
        return 'Giriş yapılamadı: ${message ?? code}';
    }
  }
}
