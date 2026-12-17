import 'package:flutter/material.dart';

import '../../models/panel.dart';

/// Ayarlar sekmesi widget'ı.
/// UI durumunu tutmaz (StatelessWidget); tüm durum ve callback'ler ana sayfadan beslenir.
class SettingsTab extends StatelessWidget {
  final bool isDark;
  final ValueChanged<bool> onThemeChanged;

  final bool notifyPowerDrop;
  final bool notifyConnectivity;
  final bool notifyFirebaseDelay;
  final bool notifyUretimDurdu;
  final void Function(String key, bool value) onNotifyChanged;

  final VoidCallback onClearCache;
  final String cacheSizeStr;

  final VoidCallback onResetCharts;

  final String appVersion;
  final bool isOffline;
  final String lastDataTimeStr;

  final String? userEmail;
  final String? userUid;
  final VoidCallback onLogout;
  final VoidCallback? onAddDevice;

  /// Gelir hesabında kullanılan fiyat metni; [onEditBirimFiyat] null ise gösterilmez.
  final String birimFiyatStr;
  final VoidCallback? onEditBirimFiyat;

  /// Kullanıcının bu paneldeki rolü; null ise yetki bölümü gösterilmez.
  final PanelRole? role;

  /// Yalnızca sahipte dolu: kullanıcı yönetimi ekranını açar.
  final VoidCallback? onManageMembers;
  final int pendingMemberCount;

  const SettingsTab({
    super.key,
    required this.isDark,
    required this.onThemeChanged,
    required this.notifyPowerDrop,
    required this.notifyConnectivity,
    required this.notifyFirebaseDelay,
    required this.notifyUretimDurdu,
    required this.onNotifyChanged,
    required this.onClearCache,
    required this.cacheSizeStr,
    required this.onResetCharts,
    required this.appVersion,
    required this.isOffline,
    required this.lastDataTimeStr,
    this.userEmail,
    this.userUid,
    required this.onLogout,
    this.onAddDevice,
    this.birimFiyatStr = '',
    this.onEditBirimFiyat,
    this.role,
    this.onManageMembers,
    this.pendingMemberCount = 0,
  });

  @override
  Widget build(BuildContext context) {
    const Color kPrimary = Color(0xFF00897B);
    final Color kTextDark = isDark ? const Color(0xFFE0E0E0) : const Color(0xFF263238);
    final Color kSubText = isDark ? Colors.grey[400]! : Colors.grey[600]!;

    return Column(
      children: [
        // 1. TEMA AYARLARI
        _buildSettingsSection(
          context: context,
          title: 'Tema Ayarları',
          icon: Icons.palette_outlined,
          isDark: isDark,
          children: [
            _buildSettingRow(
              context: context,
              title: 'Koyu Tema',
              subtitle: isDark ? 'Koyu mod aktif' : 'Açık mod aktif',
              trailing: Switch(
                value: isDark,
                activeThumbColor: kPrimary,
                onChanged: onThemeChanged,
              ),
            ),
          ],
        ),

        // 2. BİLDİRİM AYARLARI
        _buildSettingsSection(
          context: context,
          title: 'Bildirim Ayarları',
          icon: Icons.notifications_none_rounded,
          isDark: isDark,
          children: [
            _buildSettingRow(
              context: context,
              title: 'Güç Düşüşü Uyarısı',
              subtitle: 'Verim 3 güneşli saat boyunca %70 altında kalırsa uyar',
              trailing: Switch(
                value: notifyPowerDrop,
                activeThumbColor: kPrimary,
                onChanged: (v) => onNotifyChanged('notifyPowerDrop', v),
              ),
            ),
            const Divider(height: 1, indent: 16, endIndent: 16),
            _buildSettingRow(
              context: context,
              title: 'Bağlantı Uyarısı',
              subtitle: 'İnternet kesildiğinde uyar',
              trailing: Switch(
                value: notifyConnectivity,
                activeThumbColor: kPrimary,
                onChanged: (v) => onNotifyChanged('notifyConnectivity', v),
              ),
            ),
            const Divider(height: 1, indent: 16, endIndent: 16),
            _buildSettingRow(
              context: context,
              title: 'Firebase Gecikme Uyarısı',
              subtitle: 'Veri akışı durduğunda uyar',
              trailing: Switch(
                value: notifyFirebaseDelay,
                activeThumbColor: kPrimary,
                onChanged: (v) => onNotifyChanged('notifyFirebaseDelay', v),
              ),
            ),
            const Divider(height: 1, indent: 16, endIndent: 16),
            _buildSettingRow(
              context: context,
              title: 'Panel Üretim Durdu Uyarısı',
              subtitle: 'Güneş varken panel en az 10 dakika güç üretmezse uyar',
              trailing: Switch(
                value: notifyUretimDurdu,
                activeThumbColor: kPrimary,
                onChanged: (v) => onNotifyChanged('notifyUretimDurdu', v),
              ),
            ),
          ],
        ),

        if (role != null)
          _buildSettingsSection(
            context: context,
            title: 'Kullanıcılar ve Yetkiler',
            icon: Icons.admin_panel_settings_outlined,
            isDark: isDark,
            children: [
              ListTile(
                title: Text('Rolünüz: ${role!.label}', style: TextStyle(color: kTextDark, fontWeight: FontWeight.bold)),
                subtitle: Text(role!.description, style: TextStyle(color: kSubText)),
              ),
              if (onManageMembers != null) ...[
                const Divider(height: 1, indent: 16, endIndent: 16),
                ListTile(
                  leading: const Icon(Icons.group_outlined, color: kPrimary),
                  title: Text('Kullanıcıları Yönet', style: TextStyle(color: kTextDark, fontWeight: FontWeight.bold)),
                  subtitle: Text(
                    pendingMemberCount == 0 ? 'Rol verin veya kullanıcı çıkarın' : '$pendingMemberCount istek onay bekliyor',
                    style: TextStyle(color: pendingMemberCount == 0 ? kSubText : Colors.orange.shade800),
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: onManageMembers,
                ),
              ],
            ],
          ),

        if (onEditBirimFiyat != null)
          _buildSettingsSection(
            context: context,
            title: 'Gelir Hesabı',
            icon: Icons.payments_outlined,
            isDark: isDark,
            children: [
              ListTile(
                title: Text('Elektrik Birim Fiyatı', style: TextStyle(color: kTextDark, fontWeight: FontWeight.bold)),
                subtitle: Text(birimFiyatStr, style: TextStyle(color: kSubText)),
                trailing: TextButton(
                  onPressed: onEditBirimFiyat,
                  child: const Text('DEĞİŞTİR', style: TextStyle(color: kPrimary, fontWeight: FontWeight.bold)),
                ),
              ),
            ],
          ),

        // 3. VERİ VE CACHE
        _buildSettingsSection(
          context: context,
          title: 'Veri ve Cache',
          icon: Icons.storage_rounded,
          isDark: isDark,
          children: [
            ListTile(
              title: Text('Cache Temizle', style: TextStyle(color: kTextDark, fontWeight: FontWeight.bold)),
              subtitle: Text('Tüm kaydedilmiş verileri siler', style: TextStyle(color: kSubText)),
              trailing: TextButton(
                onPressed: onClearCache,
                child: const Text('TEMİZLE', style: TextStyle(color: Colors.red, fontWeight: FontWeight.bold)),
              ),
            ),
            const Divider(height: 1, indent: 16, endIndent: 16),
            Padding(
              padding: const EdgeInsets.all(16.0),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('Kayıtlı Veri Boyutu:', style: TextStyle(color: kTextDark)),
                  Text(cacheSizeStr, style: const TextStyle(color: kPrimary, fontWeight: FontWeight.bold)),
                ],
              ),
            ),
          ],
        ),

        // 4. GRAFİK AYARLARI
        _buildSettingsSection(
          context: context,
          title: 'Grafik Ayarları',
          icon: Icons.auto_graph_rounded,
          isDark: isDark,
          children: [
            ListTile(
              title: Text('Yapılandırmaları Sıfırla', style: TextStyle(color: kTextDark, fontWeight: FontWeight.bold)),
              subtitle: Text('Grafikleri varsayılan haline döndürür', style: TextStyle(color: kSubText)),
              trailing: TextButton(
                onPressed: onResetCharts,
                child: const Text('SIFIRLA', style: TextStyle(color: kPrimary, fontWeight: FontWeight.bold)),
              ),
            ),
          ],
        ),

        // 5. SİSTEM BİLGİLERİ
        _buildSettingsSection(
          context: context,
          title: 'Sistem Bilgileri',
          icon: Icons.info_outline_rounded,
          isDark: isDark,
          children: [
            _buildInfoRow('Uygulama Sürümü', appVersion, kTextDark, kSubText),
            _buildInfoRow('Firebase Durumu', isOffline ? 'Bağlantı Yok' : 'Aktif', kTextDark, isOffline ? Colors.red : Colors.green),
            _buildInfoRow('İnternet Durumu', isOffline ? 'Bağlı Değil' : 'Bağlı', kTextDark, isOffline ? Colors.red : Colors.green),
            _buildInfoRow('Son Veri Zamanı', lastDataTimeStr, kTextDark, kSubText),
          ],
        ),

        // 6. HAKKINDA
        _buildSettingsSection(
          context: context,
          title: 'Hakkında',
          icon: Icons.help_outline_rounded,
          isDark: isDark,
          children: [
            Padding(
              padding: const EdgeInsets.all(16.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Solar Takip Dashboard', style: TextStyle(color: kTextDark, fontWeight: FontWeight.bold, fontSize: 16)),
                  const SizedBox(height: 8),
                  Text(
                    'Bu uygulama güneş enerjisi sisteminizin verilerini gerçek zamanlı olarak izlemenizi ve raporlamanızı sağlar.',
                    style: TextStyle(color: kSubText, fontSize: 13),
                  ),
                  const SizedBox(height: 16),
                  Text('Geliştirici: Ibrahim Kaynatıcı', style: TextStyle(color: kTextDark, fontSize: 13, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 4),
                  Text('Teknolojiler: Flutter, Firebase, Firestore', style: TextStyle(color: kSubText, fontSize: 12)),
                ],
              ),
            ),
          ],
        ),

        // 7. HESAP VE OTURUM
        _buildSettingsSection(
          context: context,
          title: 'Hesap ve Oturum',
          icon: Icons.account_circle_outlined,
          isDark: isDark,
          children: [
            ListTile(
              leading: const Icon(Icons.person_outline, color: kPrimary),
              title: Text(
                userEmail ?? 'Oturum Açık',
                style: TextStyle(color: kTextDark, fontWeight: FontWeight.bold),
              ),
              subtitle: Text(
                'UID: ${userUid ?? "-"}',
                style: TextStyle(color: kSubText, fontSize: 11),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (onAddDevice != null) ...[
              const Divider(height: 1, indent: 16, endIndent: 16),
              ListTile(
                leading: const Icon(Icons.add_link_rounded, color: kPrimary),
                title: Text('Cihaz Ekle', style: TextStyle(color: kTextDark, fontWeight: FontWeight.bold)),
                subtitle: Text(
                  'Cihaz ID ve eşleştirme koduyla başka bir paneli hesabınıza bağlayın',
                  style: TextStyle(color: kSubText, fontSize: 12),
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: onAddDevice,
              ),
            ],
            const Divider(height: 1, indent: 16, endIndent: 16),
            ListTile(
              leading: const Icon(Icons.logout_rounded, color: Colors.red),
              title: const Text(
                'Çıkış Yap',
                style: TextStyle(color: Colors.red, fontWeight: FontWeight.bold),
              ),
              subtitle: Text(
                'Mevcut cihazdaki kullanıcı oturumunu sonlandırır',
                style: TextStyle(color: kSubText, fontSize: 12),
              ),
              trailing: const Icon(Icons.chevron_right, color: Colors.red),
              onTap: onLogout,
            ),
          ],
        ),
        const SizedBox(height: 40),
      ],
    );
  }

  Widget _buildSettingsSection({
    required BuildContext context,
    required String title,
    required IconData icon,
    required bool isDark,
    required List<Widget> children,
  }) {
    return Container(
      margin: const EdgeInsets.only(bottom: 20),
      decoration: BoxDecoration(
        color: Theme.of(context).cardColor,
        borderRadius: BorderRadius.circular(24),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.2 : 0.04),
            blurRadius: 20,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      // ListTile'ların dokunma efektleri (ink splash) arka plan rengini taşıyan
      // DecoratedBox'ın altında kalmasın diye içerik kendi Material'ına alınır.
      child: Material(
        type: MaterialType.transparency,
        borderRadius: BorderRadius.circular(24),
        clipBehavior: Clip.antiAlias,
        child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
            child: Row(
              children: [
                Icon(icon, color: const Color(0xFF00897B), size: 22),
                const SizedBox(width: 12),
                Text(
                  title,
                  style: TextStyle(
                    color: isDark ? const Color(0xFFE0E0E0) : const Color(0xFF263238),
                    fontSize: 17,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
          ),
          ...children,
        ],
        ),
      ),
    );
  }

  Widget _buildSettingRow({
    required BuildContext context,
    required String title,
    required String subtitle,
    required Widget trailing,
  }) {
    final bool isDark = Theme.of(context).brightness == Brightness.dark;
    return ListTile(
      title: Text(
        title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(color: isDark ? const Color(0xFFE0E0E0) : const Color(0xFF263238), fontWeight: FontWeight.w600),
      ),
      subtitle: Text(
        subtitle,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(color: isDark ? Colors.grey[400] : Colors.grey[600], fontSize: 12),
      ),
      trailing: trailing,
    );
  }

  Widget _buildInfoRow(String label, String value, Color labelColor, Color valueColor) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(child: Text(label, style: TextStyle(color: labelColor, fontSize: 14), overflow: TextOverflow.ellipsis)),
          const SizedBox(width: 8),
          Text(value, style: TextStyle(color: valueColor, fontWeight: FontWeight.bold, fontSize: 14)),
        ],
      ),
    );
  }
}
