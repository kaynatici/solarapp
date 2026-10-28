import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import 'access_pending_page.dart';
import 'solar_dashboard_page.dart';

/// Kullanıcının Firestore 'kullanicilar/{uid}' belgesindeki 'yetkili' alanını
/// kontrol eden ve yetki durumuna göre SolarDashboardPage veya AccessPendingPage'e
/// yönlendiren bekçi (gate) widget'ı.
class AuthGate extends StatefulWidget {
  final User user;
  final FirebaseFirestore? firestore;

  const AuthGate({
    super.key,
    required this.user,
    this.firestore,
  });

  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> {
  bool _isLoading = true;
  bool _isAuthorized = false;
  String? _errorMessage;

  FirebaseFirestore get _firestore => widget.firestore ?? FirebaseFirestore.instance;

  @override
  void initState() {
    super.initState();
    _checkAuthorization();
  }

  @override
  void didUpdateWidget(covariant AuthGate oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.user.uid != widget.user.uid) {
      _checkAuthorization();
    }
  }

  Future<void> _checkAuthorization() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final doc = await _firestore
          .collection('kullanicilar')
          .doc(widget.user.uid)
          .get();

      if (!mounted) return;

      if (!doc.exists) {
        // Belge yokken yönetici Firebase Console'da bekleyen kullanıcıyı görüp onaylayabilsin
        // diye {email, olusturmaTarihi} ile ilk kayıt oluşturulur.
        // 'yetkili' alanı ASLA gönderilmez; oluşturma hatası oluşsa bile yutulur, ekran akışı bozulmaz.
        try {
          await _firestore.collection('kullanicilar').doc(widget.user.uid).set({
            'email': widget.user.email ?? '',
            'olusturmaTarihi': FieldValue.serverTimestamp(),
          });
        } catch (e) {
          debugPrint("İlk kullanıcı belgesi oluşturma hatası (yutuldu): $e");
        }
      }

      final data = doc.data();
      final isAuth = doc.exists && data != null && data['yetkili'] == true;

      setState(() {
        _isAuthorized = isAuth;
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = e.toString();
        _isLoading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return const Scaffold(
        body: Center(
          child: CircularProgressIndicator(color: Color(0xFF00897B)),
        ),
      );
    }

    if (_errorMessage != null) {
      return AccessPendingPage(
        email: widget.user.email ?? '',
        errorMessage: _errorMessage,
        onRecheck: _checkAuthorization,
        onLogout: () => FirebaseAuth.instance.signOut(),
      );
    }

    if (_isAuthorized) {
      return const SolarDashboardPage();
    }

    return AccessPendingPage(
      email: widget.user.email ?? '',
      onRecheck: _checkAuthorization,
      onLogout: () => FirebaseAuth.instance.signOut(),
    );
  }
}
