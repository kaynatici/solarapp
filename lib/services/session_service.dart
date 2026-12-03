import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:shared_preferences/shared_preferences.dart';

import 'fcm_service.dart';
import 'panel_repository.dart';

/// Oturum kapatma: sıra önemlidir, çünkü Firestore'daki cihaz token'ı yalnızca
/// oturum açıkken silinebilir.
class SessionService {
  final FirebaseAuth? _auth;

  SessionService({FirebaseAuth? auth}) : _auth = auth;

  FirebaseAuth get _firebaseAuth => _auth ?? FirebaseAuth.instance;

  Future<void> logout(FcmService fcm) async {
    final user = _firebaseAuth.currentUser;

    // 1. Bildirim dinleyicilerini durdur; bu cihazın token'ını Firestore'dan ve cihazdan sil.
    fcm.cancelSubscriptions();
    await fcm.unsubscribeAndDeleteToken();

    // 2. Kullanıcıya özel panel önbelleğini temizle (kullanıcılar arası sızıntı olmasın).
    if (user != null) {
      try {
        final prefs = await SharedPreferences.getInstance();
        await PanelRepository().clearCachedPanels(prefs, user.uid);
      } catch (e) {
        debugPrint('Panel önbelleği temizlenemedi (yutuldu): $e');
      }
    }

    // 3. Oturumu kapat; yönlendirmeyi main.dart'taki authStateChanges yapar.
    await _firebaseAuth.signOut();
  }
}
