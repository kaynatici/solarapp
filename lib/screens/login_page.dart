import 'package:flutter/material.dart';

import '../services/auth_service.dart';
import '../widgets/auth_field.dart';
import 'register_page.dart';

class LoginPage extends StatefulWidget {
  final AuthService? authService;

  const LoginPage({super.key, this.authService});

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final TextEditingController _userController = TextEditingController();
  final TextEditingController _passwordController = TextEditingController();
  bool _isLoading = false;

  late final AuthService _auth = widget.authService ?? AuthService();

  @override
  void dispose() {
    _userController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _login() async {
    setState(() => _isLoading = true);
    try {
      await _auth.login(_userController.text, _passwordController.text);
      // Yönlendirmeyi main.dart içindeki authStateChanges dinleyicisi yapar
    } catch (e) {
      if (mounted) showAuthError(context, e);
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  void _openRegister() {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => RegisterPage(authService: _auth)),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AuthScaffold(
      subtitle: 'Hesabınıza giriş yapın',
      children: [
        AuthField(
          controller: _userController,
          label: 'Kullanıcı adı',
          icon: Icons.person_outline,
          textInputAction: TextInputAction.next,
        ),
        const SizedBox(height: 20),
        AuthField(
          controller: _passwordController,
          label: 'Şifre',
          icon: Icons.lock_outline,
          obscure: true,
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => _isLoading ? null : _login(),
        ),
        const SizedBox(height: 32),
        AuthSubmitButton(label: 'Giriş Yap', isLoading: _isLoading, onPressed: _login),
        const SizedBox(height: 16),
        TextButton(
          onPressed: _isLoading ? null : _openRegister,
          child: const Text('Hesabınız yok mu? Cihaz ID ile kayıt olun'),
        ),
      ],
    );
  }
}

/// Giriş ve kayıt ekranlarının ortak iskeleti (logo, başlık, kart).
class AuthScaffold extends StatelessWidget {
  final String subtitle;
  final List<Widget> children;
  final bool showBack;

  const AuthScaffold({super.key, required this.subtitle, required this.children, this.showBack = false});

  @override
  Widget build(BuildContext context) {
    final bool isDark = Theme.of(context).brightness == Brightness.dark;
    const Color kPrimary = Color(0xFF00897B);
    final Color kTextDark = isDark ? const Color(0xFFE0E0E0) : const Color(0xFF263238);

    return Scaffold(
      resizeToAvoidBottomInset: true,
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: showBack ? AppBar(backgroundColor: Colors.transparent, elevation: 0) : null,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: isDark ? const Color(0xFF004D40) : const Color(0xFFE0F2F1),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.wb_sunny_rounded, color: kPrimary, size: 60),
                ),
                const SizedBox(height: 24),
                Text(
                  'Solar Dashboard',
                  style: TextStyle(fontSize: 28, fontWeight: FontWeight.w900, color: kTextDark),
                ),
                const SizedBox(height: 8),
                Text(subtitle, style: const TextStyle(color: Colors.grey, fontSize: 16)),
                const SizedBox(height: 32),
                Container(
                  constraints: const BoxConstraints(maxWidth: 400),
                  padding: const EdgeInsets.all(28),
                  decoration: BoxDecoration(
                    color: Theme.of(context).cardColor,
                    borderRadius: BorderRadius.circular(24),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: isDark ? 0.2 : 0.05),
                        blurRadius: 20,
                        offset: const Offset(0, 10),
                      ),
                    ],
                  ),
                  child: Column(children: children),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
