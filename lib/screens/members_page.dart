import 'dart:async';

import 'package:flutter/material.dart';

import '../models/panel.dart';
import '../services/member_service.dart';

/// Sahibin kullanıcı isteklerini onayladığı, rol verdiği ve üye çıkardığı ekran.
class MembersPage extends StatefulWidget {
  final MemberService service;
  final String panelName;
  final String currentUid;

  /// Sahibin kullanıcı adı (eski üyelik kaydında ad yoksa gösterilir).
  final String currentName;

  const MembersPage({
    super.key,
    required this.service,
    required this.panelName,
    required this.currentUid,
    this.currentName = '',
  });

  @override
  State<MembersPage> createState() => _MembersPageState();
}

class _MembersPageState extends State<MembersPage> {
  late final Stream<MembersView> _stream = widget.service.watch();

  /// İşlemi süren kullanıcı; bu sırada düğmeler kapalıdır.
  String? _busyUid;

  Future<void> _run(String uid, Future<void> Function() action, String success) async {
    setState(() => _busyUid = uid);
    String message = success;
    try {
      await action();
    } catch (e) {
      debugPrint('Üyelik işlemi başarısız: $e');
      message = 'İşlem yapılamadı. İnternet bağlantınızı kontrol edip tekrar deneyin.';
    }
    if (!mounted) return;
    setState(() => _busyUid = null);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _confirmRemove(PanelMember m) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Kullanıcıyı Çıkar'),
        content: Text(
          '${m.displayName} bu paneli artık göremez. Hesabı ve ölçümler silinmez; '
          'eşleştirme koduyla yeniden istek bırakabilir.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Vazgeç')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Çıkar'),
          ),
        ],
      ),
    );
    if (ok == true) await _run(m.uid, () => widget.service.remove(m.uid), '${m.displayName} çıkarıldı.');
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Kullanıcılar ve Yetkiler')),
      body: StreamBuilder<MembersView>(
        stream: _stream,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'Kullanıcılar yüklenemedi. Bu ekranı yalnızca panelin sahibi açabilir.',
                  textAlign: TextAlign.center,
                ),
              ),
            );
          }
          final view = snapshot.data;
          if (view == null) return const Center(child: CircularProgressIndicator());
          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 700),
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  if (view.pending.isNotEmpty) ...[
                    _header('Onay Bekleyenler'),
                    for (final m in view.pending) _pendingTile(m),
                    const SizedBox(height: 16),
                  ],
                  _header('${widget.panelName} Kullanıcıları'),
                  for (final m in view.members) _memberTile(m),
                  const SizedBox(height: 16),
                  _header('Roller'),
                  for (final r in PanelRole.values)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(4, 4, 4, 4),
                      child: Text('${r.label}: ${r.description}.'),
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _header(String text) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 8, 4, 8),
        child: Text(text, style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold)),
      );

  Widget _pendingTile(PanelMember m) => Card(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(m.displayName, style: const TextStyle(fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              OverflowBar(
                spacing: 8,
                overflowSpacing: 8,
                children: [
                  FilledButton(
                    onPressed: _busyUid != null
                        ? null
                        : () => _run(
                              m.uid,
                              () => widget.service.setRole(m.uid, PanelRole.izleyici),
                              '${m.displayName} izleyici olarak eklendi.',
                            ),
                    child: const Text('Onayla'),
                  ),
                  OutlinedButton(
                    onPressed: _busyUid != null
                        ? null
                        : () => _run(m.uid, () => widget.service.reject(m.uid), '${m.displayName} reddedildi.'),
                    child: const Text('Reddet'),
                  ),
                ],
              ),
            ],
          ),
        ),
      );

  Widget _memberTile(PanelMember m) {
    final isSelf = m.uid == widget.currentUid;
    final name = isSelf && m.ad == null && widget.currentName.isNotEmpty ? widget.currentName : m.displayName;
    // Sahiplik bu ekrandan verilmez ve bırakılmaz
    final editable = !isSelf && m.role != PanelRole.sahip;
    return Card(
      child: ListTile(
        title: Text(isSelf ? '$name (siz)' : name, maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: editable
            ? DropdownButton<PanelRole>(
                key: ValueKey('rol_${m.uid}'),
                value: m.role,
                isDense: true,
                underline: const SizedBox.shrink(),
                items: [
                  for (final r in const [PanelRole.yonetici, PanelRole.izleyici])
                    DropdownMenuItem(value: r, child: Text(r.label)),
                ],
                onChanged: _busyUid != null
                    ? null
                    : (r) {
                        if (r == null || r == m.role) return;
                        _run(m.uid, () => widget.service.setRole(m.uid, r), '$name artık ${r.label}.');
                      },
              )
            : Text(m.role.label),
        trailing: editable
            ? IconButton(
                tooltip: 'Çıkar',
                icon: const Icon(Icons.person_remove_outlined, color: Colors.red),
                onPressed: _busyUid != null ? null : () => _confirmRemove(m),
              )
            : null,
      ),
    );
  }
}
