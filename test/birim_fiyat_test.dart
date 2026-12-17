import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:solar_app/utils/unit_format.dart';
import 'package:solar_app/widgets/birim_fiyat_dialog.dart';

void main() {
  test('Fiyat metni ve okunması', () {
    expect(birimFiyatText(2.5), '2.50 TL/kWh');
    expect(birimFiyatText(10), '10.00 TL/kWh');
    expect(birimFiyatText(2.5937), '2.5937 TL/kWh');
    expect(parseBirimFiyat(' 2,59 '), 2.59);
    expect(parseBirimFiyat('3.1'), 3.1);
    for (final bad in ['', 'abc', '0', '-1', '1001', 'NaN']) {
      expect(parseBirimFiyat(bad), isNull, reason: bad);
    }
  });

  Future<List<bool?>> open(WidgetTester tester, Future<bool> Function(double) onSave) async {
    final results = <bool?>[];
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () async => results.add(await showBirimFiyatDialog(context, current: 2.5, onSave: onSave)),
          child: const Text('aç'),
        ),
      ),
    ));
    await tester.tap(find.text('aç'));
    await tester.pumpAndSettle();
    return results;
  }

  testWidgets('Geçersiz fiyat kaydedilmez, geçerli fiyat kaydedilip pencere kapanır', (tester) async {
    final saved = <double>[];
    final results = await open(tester, (v) async {
      saved.add(v);
      return true;
    });
    expect(find.text('2.50'), findsOneWidget);

    await tester.enterText(find.byType(TextField), '0');
    await tester.tap(find.text('Kaydet'));
    await tester.pumpAndSettle();
    expect(saved, isEmpty);
    expect(find.textContaining('0 ile 1000'), findsOneWidget);

    await tester.enterText(find.byType(TextField), '3,75');
    await tester.tap(find.text('Kaydet'));
    await tester.pumpAndSettle();
    expect(saved, [3.75]);
    expect(results, [true]);
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('Kayıt hatasında pencere açık kalır ve hata gösterilir', (tester) async {
    final results = await open(tester, (_) async => throw Exception('izin yok'));
    await tester.tap(find.text('Kaydet'));
    await tester.pumpAndSettle();
    expect(find.textContaining('kaydedilemedi'), findsOneWidget);
    expect(results, isEmpty);
  });
}
