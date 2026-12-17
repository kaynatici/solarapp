import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../widgets/scale_button.dart';

/// Yetkilendirilmemiş kullanıcılar veya yetki kontrolü hatası durumunda
/// gösterilen bekleme ve bilgilendirme ekranı.
class AccessPendingPage extends StatelessWidget {
  final String email;
  final VoidCallback onRecheck;
  final VoidCallback? onLogout;
  final String? errorMessage;
  final bool isChecking;

  /// Sahibin onayını bekleyen panellerin kimlikleri.
  final List<String> pendingPanels;

  /// Verilirse "Cihaz Ekle" butonu gösterilir.
  final VoidCallback? onAddDevice;

  const AccessPendingPage({
    super.key,
    required this.email,
    required this.onRecheck,
    this.onLogout,
    this.errorMessage,
    this.isChecking = false,
    this.onAddDevice,
    this.pendingPanels = const [],
  });

  @override
  Widget build(BuildContext context) {
    final bool isDark = Theme.of(context).brightness == Brightness.dark;
    const Color kPrimary = Color(0xFF00897B);
    final Color kTextDark = isDark ? const Color(0xFFE0E0E0) : const Color(0xFF263238);
    final Color kCardBg = Theme.of(context).cardColor;

    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Container(
                  constraints: const BoxConstraints(maxWidth: 420),
                  padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 40),
                  decoration: BoxDecoration(
                    color: kCardBg,
                    borderRadius: BorderRadius.circular(24),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: isDark ? 0.3 : 0.06),
                        blurRadius: 20,
                        offset: const Offset(0, 10),
                      ),
                    ],
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (errorMessage != null) ...[
                        Container(
                          padding: const EdgeInsets.all(20),
                          decoration: BoxDecoration(
                            color: isDark ? const Color(0xFF421C1C) : const Color(0xFFFFEBEE),
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            Icons.cloud_off_rounded,
                            color: Colors.red.shade700,
                            size: 54,
                          ),
                        ),
                        const SizedBox(height: 24),
                        Text(
                          'Bağlantı Hatası',
                          style: TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.w800,
                            color: kTextDark,
                          ),
                        ),
                        const SizedBox(height: 12),
                        Text(
                          'Yetki kontrolü yapılırken bir hata oluştu:\n$errorMessage',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: isDark ? Colors.grey[400] : Colors.grey[700],
                            fontSize: 14,
                            height: 1.4,
                          ),
                        ),
                        const SizedBox(height: 28),
                        ScaleButton(
                          onTap: isChecking ? null : onRecheck,
                          child: Container(
                            width: double.infinity,
                            height: 52,
                            decoration: BoxDecoration(
                              color: kPrimary,
                              borderRadius: BorderRadius.circular(16),
                            ),
                            child: Center(
                              child: isChecking
                                  ? const SizedBox(
                                      width: 22,
                                      height: 22,
                                      child: CircularProgressIndicator(
                                        color: Colors.white,
                                        strokeWidth: 2.5,
                                      ),
                                    )
                                  : const Row(
                                      mainAxisAlignment: MainAxisAlignment.center,
                                      children: [
                                        Icon(Icons.refresh_rounded, color: Colors.white, size: 20),
                                        SizedBox(width: 8),
                                        Text(
                                          'Tekrar Dene',
                                          style: TextStyle(
                                            color: Colors.white,
                                            fontSize: 16,
                                            fontWeight: FontWeight.bold,
                                          ),
                                        ),
                                      ],
                                    ),
                            ),
                          ),
                        ),
                      ] else ...[
                        Container(
                          padding: const EdgeInsets.all(20),
                          decoration: BoxDecoration(
                            color: isDark ? const Color(0xFF3E2E07) : const Color(0xFFFFF8E1),
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            pendingPanels.isEmpty ? Icons.developer_board_rounded : Icons.hourglass_top_rounded,
                            color: const Color(0xFFF57F17),
                            size: 54,
                          ),
                        ),
                        const SizedBox(height: 24),
                        Text(
                          pendingPanels.isEmpty ? 'Bağlı Cihaz Yok' : 'Onay Bekleniyor',
                          style: TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.w800,
                            color: kTextDark,
                          ),
                        ),
                        const SizedBox(height: 12),
                        if (email.isNotEmpty) ...[
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                            decoration: BoxDecoration(
                              color: isDark ? Colors.grey[850] : Colors.grey[100],
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: isDark ? Colors.grey[800]! : Colors.grey[300]!,
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.account_circle_outlined,
                                  size: 18,
                                  color: isDark ? Colors.grey[400] : Colors.grey[600],
                                ),
                                const SizedBox(width: 8),
                                Flexible(
                                  child: Text(
                                    email,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontWeight: FontWeight.w600,
                                      fontSize: 14,
                                      color: kTextDark,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 16),
                        ],
                        Text(
                          pendingPanels.isEmpty
                              ? 'Hesabınıza bağlı bir panel bulunamadı. Cihaz ID ve eşleştirme kodunuzla cihaz ekleyebilirsiniz.'
                              : '${pendingPanels.join(', ')} için isteğiniz gönderildi. Panelin sahibi onaylayınca verileri görebilirsiniz.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: isDark ? Colors.grey[300] : const Color(0xFF455A64),
                            fontSize: 15,
                            height: 1.5,
                          ),
                        ),
                        const SizedBox(height: 28),
                        if (onAddDevice != null) ...[
                          SizedBox(
                            width: double.infinity,
                            height: 52,
                            child: FilledButton.icon(
                              style: FilledButton.styleFrom(
                                backgroundColor: kPrimary,
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                              ),
                              onPressed: isChecking ? null : onAddDevice,
                              icon: const Icon(Icons.add_link_rounded),
                              label: const Text('Cihaz Ekle', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                            ),
                          ),
                          const SizedBox(height: 12),
                        ],
                        ScaleButton(
                          onTap: isChecking ? null : onRecheck,
                          child: Container(
                            width: double.infinity,
                            height: 52,
                            decoration: BoxDecoration(
                              color: kPrimary,
                              borderRadius: BorderRadius.circular(16),
                            ),
                            child: Center(
                              child: isChecking
                                  ? const SizedBox(
                                      width: 22,
                                      height: 22,
                                      child: CircularProgressIndicator(
                                        color: Colors.white,
                                        strokeWidth: 2.5,
                                      ),
                                    )
                                  : const Row(
                                      mainAxisAlignment: MainAxisAlignment.center,
                                      children: [
                                        Icon(Icons.refresh_rounded, color: Colors.white, size: 20),
                                        SizedBox(width: 8),
                                        Text(
                                          'Tekrar Kontrol Et',
                                          style: TextStyle(
                                            color: Colors.white,
                                            fontSize: 16,
                                            fontWeight: FontWeight.bold,
                                          ),
                                        ),
                                      ],
                                    ),
                            ),
                          ),
                        ),
                      ],
                      const SizedBox(height: 12),
                      ScaleButton(
                        onTap: () {
                          if (onLogout != null) {
                            onLogout!();
                          } else {
                            FirebaseAuth.instance.signOut();
                          }
                        },
                        child: Container(
                          width: double.infinity,
                          height: 50,
                          decoration: BoxDecoration(
                            border: Border.all(
                              color: Colors.red.shade300,
                              width: 1.5,
                            ),
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(Icons.logout_rounded, color: Colors.red.shade700, size: 20),
                              const SizedBox(width: 8),
                              Text(
                                'Çıkış Yap',
                                style: TextStyle(
                                  color: Colors.red.shade700,
                                  fontSize: 15,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
