import 'package:flutter/material.dart';

import '../services/auth_service.dart';
import 'auth_field.dart';

/// Hesaba yeni cihaz ekleme penceresi. Cihaz eklendiyse true döner.
Future<bool> showAddDeviceDialog(BuildContext context, {AuthService? authService}) async {
  final added = await showDialog<bool>(
    context: context,
    builder: (_) => AddDeviceDialog(authService: authService ?? AuthService()),
  );
  return added ?? false;
}

class AddDeviceDialog extends StatefulWidget {
  final AuthService authService;

  const AddDeviceDialog({super.key, required this.authService});

  @override
  State<AddDeviceDialog> createState() => _AddDeviceDialogState();
}

class _AddDeviceDialogState extends State<AddDeviceDialog> {
  final _cihazId = TextEditingController();
  final _kod = TextEditingController();
  bool _isLoading = false;
  String? _error;
  bool _onayBekliyor = false;

  @override
  void dispose() {
    _cihazId.dispose();
    _kod.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      final result = await widget.authService.addDevice(cihazId: _cihazId.text, eslestirmeKodu: _kod.text);
      if (!mounted) return;
      if (result == JoinResult.onayBekliyor) {
        setState(() => _onayBekliyor = true);
      } else {
        Navigator.of(context).pop(true);
      }
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_onayBekliyor) {
      return AlertDialog(
        title: const Text('İstek Gönderildi'),
        content: const Text('Panelin sahibi isteğinizi onaylayınca panel hesabınızda görünecek.'),
        actions: [
          FilledButton(onPressed: () => Navigator.of(context).pop(true), child: const Text('Tamam')),
        ],
      );
    }
    return AlertDialog(
      title: const Text('Cihaz Ekle'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AuthField(controller: _cihazId, label: 'Cihaz ID', icon: Icons.memory_rounded),
            const SizedBox(height: 16),
            AuthField(
              controller: _kod,
              label: 'Eşleştirme kodu',
              icon: Icons.pin_outlined,
              onSubmitted: (_) => _isLoading ? null : _submit(),
            ),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(_error!, style: TextStyle(color: Colors.red.shade700)),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _isLoading ? null : () => Navigator.of(context).pop(false),
          child: const Text('Vazgeç'),
        ),
        FilledButton(
          onPressed: _isLoading ? null : _submit,
          child: _isLoading
              ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
              : const Text('Ekle'),
        ),
      ],
    );
  }
}
