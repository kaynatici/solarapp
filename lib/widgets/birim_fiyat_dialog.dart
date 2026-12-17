import 'package:flutter/material.dart';

import '../utils/unit_format.dart';

/// Elektrik birim fiyatını değiştirme penceresi.
///
/// [onSave]'in sonucunu döner (sunucu onayladıysa true, bağlantı bekliyorsa
/// false); vazgeçilirse null.
Future<bool?> showBirimFiyatDialog(
  BuildContext context, {
  required double current,
  required Future<bool> Function(double value) onSave,
}) =>
    showDialog<bool>(
      context: context,
      builder: (_) => BirimFiyatDialog(current: current, onSave: onSave),
    );

class BirimFiyatDialog extends StatefulWidget {
  final double current;
  final Future<bool> Function(double value) onSave;

  const BirimFiyatDialog({super.key, required this.current, required this.onSave});

  @override
  State<BirimFiyatDialog> createState() => _BirimFiyatDialogState();
}

class _BirimFiyatDialogState extends State<BirimFiyatDialog> {
  late final _controller = TextEditingController(text: birimFiyatText(widget.current).split(' ').first);
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_saving) return;
    final value = parseBirimFiyat(_controller.text);
    if (value == null) {
      setState(() => _error = '0 ile 1000 arasında bir fiyat girin (ör. 2,59).');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final confirmed = await widget.onSave(value);
      if (mounted) Navigator.of(context).pop(confirmed);
    } catch (e) {
      debugPrint('Birim fiyat kaydedilemedi: $e');
      if (mounted) {
        setState(() {
          _saving = false;
          _error = 'Birim fiyat kaydedilemedi. Lütfen tekrar deneyin.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Elektrik Birim Fiyatı'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: _controller,
              autofocus: true,
              enabled: !_saving,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                labelText: 'Fiyat',
                suffixText: 'TL/kWh',
                errorText: _error,
                errorMaxLines: 3,
              ),
              onSubmitted: (_) => _submit(),
            ),
            const SizedBox(height: 12),
            Text(
              'Geçmiş dönemler dahil tüm gelir hesapları bu fiyatla yapılır. '
              'Paneli kullanan herkes için geçerlidir.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(),
          child: const Text('Vazgeç'),
        ),
        FilledButton(
          onPressed: _saving ? null : _submit,
          child: _saving
              ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
              : const Text('Kaydet'),
        ),
      ],
    );
  }
}
