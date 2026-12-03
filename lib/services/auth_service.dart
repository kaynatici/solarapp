import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';

/// Kullanıcıya gösterilebilir hata.
class AuthFailure implements Exception {
  final String message;
  const AuthFailure(this.message);
  @override
  String toString() => message;
}

typedef CallableInvoker = Future<Map<String, dynamic>> Function(String name, Map<String, dynamic> data);
typedef EmailSignIn = Future<void> Function(String email, String password);

/// Kullanıcı adı + şifre ile giriş, cihaz ID + eşleştirme kodu ile kayıt.
///
/// Firebase Auth e-posta ister; kullanıcı adı `<ad>@solarapp.local` biçiminde
/// sentetik bir e-postaya çevrilir (sunucudaki `functions/cihaz.js` ile aynı kural).
class AuthService {
  static const String emailDomain = 'solarapp.local';
  static const String functionsRegion = 'europe-west1';
  static final RegExp _kullaniciAdiRe = RegExp(r'^[a-z0-9._-]{3,30}$');

  final CallableInvoker _call;
  final EmailSignIn _signIn;

  AuthService({CallableInvoker? call, EmailSignIn? signIn})
      : _call = call ?? _defaultCall,
        _signIn = signIn ?? _defaultSignIn;

  static Future<Map<String, dynamic>> _defaultCall(String name, Map<String, dynamic> data) async {
    final result = await FirebaseFunctions.instanceFor(region: functionsRegion).httpsCallable(name).call(data);
    final value = result.data;
    return value is Map ? Map<String, dynamic>.from(value) : const {};
  }

  static Future<void> _defaultSignIn(String email, String password) =>
      FirebaseAuth.instance.signInWithEmailAndPassword(email: email, password: password);

  /// Geçerliyse küçük harfe çevrilmiş kullanıcı adı, değilse null.
  static String? normalizeKullaniciAdi(String input) {
    final v = input.trim().toLowerCase();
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
      await _signIn(email, sifre);
    } on FirebaseAuthException catch (e) {
      throw AuthFailure(_authMessage(e.code, e.message));
    }
  }

  /// Hesabı sunucuda açar, cihaza bağlar ve oturum açar.
  Future<void> register({
    required String kullaniciAdi,
    required String sifre,
    required String cihazId,
    required String eslestirmeKodu,
  }) async {
    final ad = normalizeKullaniciAdi(kullaniciAdi);
    if (ad == null) {
      throw const AuthFailure('Kullanıcı adı 3-30 karakter olmalı; harf, rakam, nokta, tire ve alt çizgi içerebilir.');
    }
    if (sifre.length < 6) throw const AuthFailure('Şifre en az 6 karakter olmalı.');
    if (cihazId.trim().isEmpty || eslestirmeKodu.trim().isEmpty) {
      throw const AuthFailure('Cihaz ID ve eşleştirme kodu gerekli.');
    }
    await _invoke('kayitOl', {
      'kullaniciAdi': ad,
      'sifre': sifre,
      'cihazId': cihazId.trim(),
      'eslestirmeKodu': eslestirmeKodu.trim(),
    });
    await login(ad, sifre);
  }

  /// Giriş yapmış kullanıcının hesabına yeni bir cihaz (panel) ekler.
  Future<void> addDevice({required String cihazId, required String eslestirmeKodu}) async {
    if (cihazId.trim().isEmpty || eslestirmeKodu.trim().isEmpty) {
      throw const AuthFailure('Cihaz ID ve eşleştirme kodu gerekli.');
    }
    await _invoke('cihazEkle', {'cihazId': cihazId.trim(), 'eslestirmeKodu': eslestirmeKodu.trim()});
  }

  Future<Map<String, dynamic>> _invoke(String name, Map<String, dynamic> data) async {
    try {
      return await _call(name, data);
    } on FirebaseFunctionsException catch (e) {
      throw AuthFailure(functionsMessage(e.code, e.message));
    }
  }

  /// Sunucu hata kodlarını kullanıcı mesajına çevirir.
  static String functionsMessage(String code, String? serverMessage) {
    switch (code) {
      case 'already-exists':
        return 'Bu kullanıcı adı alınmış.';
      case 'not-found':
        return 'Bu ID ile kayıtlı cihaz bulunamadı. Cihazın en az bir kez veri gönderdiğinden emin olun.';
      case 'permission-denied':
        return 'Eşleştirme kodu hatalı.';
      case 'resource-exhausted':
        return 'Çok fazla hatalı deneme. Lütfen bir saat sonra tekrar deneyin.';
      case 'invalid-argument':
        return serverMessage ?? 'Girilen bilgiler geçersiz.';
      case 'unauthenticated':
        return 'Bu işlem için giriş yapmalısınız.';
      case 'unavailable':
      case 'deadline-exceeded':
        return 'Sunucuya ulaşılamadı. İnternet bağlantınızı kontrol edin.';
      default:
        return 'İşlem başarısız: ${serverMessage ?? code}';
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
