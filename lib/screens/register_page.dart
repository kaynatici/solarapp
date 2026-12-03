import 'package:flutter/material.dart';

import '../services/auth_service.dart';
import '../widgets/auth_field.dart';
import 'login_page.dart';

/// Cihaz ID ve eşleştirme kodu ile yeni hesap açma ekranı.
class RegisterPage extends StatefulWidget {
  final AuthService authService;

  const RegisterPage({super.key, required this.authService});

  @override
  State<RegisterPage> createState() => _RegisterPageState();
}

class _RegisterPageState extends State<RegisterPage> {
  final _user = TextEditingController();
  final _password = TextEditingController();
  final _password2 = TextEditingController();
  final _cihazId = TextEditingController();
  final _kod = TextEditingController();
  bool _isLoading = false;

  @override
  void dispose() {
    for (final c in [_user, _password, _password2, _cihazId, _kod]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _register() async {
    if (_password.text != _password2.text) {
      showAuthError(context, 'Şifreler eşleşmiyor.');
      return;
    }
    setState(() => _isLoading = true);
    try {
      await widget.authService.register(
        kullaniciAdi: _user.text,
        sifre: _password.text,
        cihazId: _cihazId.text,
        eslestirmeKodu: _kod.text,
      );
      // Oturum açıldı; AuthGate'in görünmesi için giriş ekranına kadar geri dön
      if (mounted) Navigator.of(context).popUntil((r) => r.isFirst);
    } catch (e) {
      if (mounted) showAuthError(context, e);
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AuthScaffold(
      subtitle: 'Cihazınızla yeni hesap oluşturun',
      showBack: true,
      children: [
        AuthField(
          controller: _user,
          label: 'Kullanıcı adı',
          icon: Icons.person_outline,
          helperText: '3-30 karakter: harf, rakam, . _ -',
          textInputAction: TextInputAction.next,
        ),
        const SizedBox(height: 16),
        AuthField(
          controller: _password,
          label: 'Şifre',
          icon: Icons.lock_outline,
          obscure: true,
          textInputAction: TextInputAction.next,
        ),
        const SizedBox(height: 16),
        AuthField(
          controller: _password2,
          label: 'Şifre (tekrar)',
          icon: Icons.lock_outline,
          obscure: true,
          textInputAction: TextInputAction.next,
        ),
        const SizedBox(height: 24),
        const Divider(),
        const SizedBox(height: 16),
        AuthField(
          controller: _cihazId,
          label: 'Cihaz ID',
          icon: Icons.memory_rounded,
          helperText: 'ESP32 kodundaki CIHAZ_ID (ör. SOLAR-0001)',
          textInputAction: TextInputAction.next,
        ),
        const SizedBox(height: 16),
        AuthField(
          controller: _kod,
          label: 'Eşleştirme kodu',
          icon: Icons.pin_outlined,
          keyboardType: TextInputType.visiblePassword,
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => _isLoading ? null : _register(),
        ),
        const SizedBox(height: 28),
        AuthSubmitButton(label: 'Kayıt Ol', isLoading: _isLoading, onPressed: _register),
      ],
    );
  }
}
