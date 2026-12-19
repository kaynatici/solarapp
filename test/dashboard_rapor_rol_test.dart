import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:solar_app/models/panel.dart';
import 'package:solar_app/models/report_constants.dart';
import 'package:solar_app/screens/solar_dashboard_page.dart';
import 'package:solar_app/services/fcm_service.dart';
import 'package:solar_app/services/solar_repository.dart';

class _Repo implements SolarRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Fcm extends FcmService {
  _Fcm({required super.repository});

  @override
  Future<void> setupFCM() async {}

  @override
  void cancelSubscriptions() {}

  @override
  Future<void> unsubscribeAndDeleteToken() async {}
}

/// Rolün rapor sınırı sayfada controller'a ve Raporlar sekmesine doğru bağlanır.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  final panel = Panel(
    id: 'panel_a',
    ad: 'Çatı',
    enlem: 39.9,
    boylam: 32.8,
    birimFiyat: 2.5,
    olcumAraligiDk: 10,
    uyeUidler: const ['u1'],
    olusturmaTarihi: DateTime(2026, 1, 1),
    eskiYol: false,
  );

  Future<void> raporlaraGit(WidgetTester tester, PanelRole role) async {
    tester.view.physicalSize = const Size(1200, 3000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    final repo = _Repo();
    await tester.pumpWidget(MaterialApp(
      home: SolarDashboardPage(
        repository: repo,
        fcmService: _Fcm(repository: repo),
        panel: panel,
        userPanels: [panel],
        role: role,
      ),
    ));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.text('Raporlar').first);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
  }

  Future<void> temizle(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  }

  ChoiceChip chip(WidgetTester tester, String type) =>
      tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, type));

  testWidgets('İzleyici sayfada yıllık raporu seçemez ve sınır mesajını görür', (tester) async {
    await raporlaraGit(tester, PanelRole.izleyici);
    expect(chip(tester, ReportType.yillik).onSelected, isNull);
    expect(chip(tester, ReportType.aylik).onSelected, isNotNull);
    expect(find.textContaining('İzleyiciler en fazla $kIzleyiciMaxRaporAy aylık rapor'), findsOneWidget);
    expect(find.text('Raporu Hesapla'), findsOneWidget, reason: 'izleyici de hesaplar');
    await temizle(tester);
  });

  testWidgets('Sahip ve yönetici sayfada tüm rapor türlerini seçer', (tester) async {
    for (final role in [PanelRole.sahip, PanelRole.yonetici]) {
      await raporlaraGit(tester, role);
      for (final type in ReportType.values) {
        expect(chip(tester, type).onSelected, isNotNull, reason: '${role.name}: $type');
      }
      expect(find.textContaining('İzleyiciler en fazla'), findsNothing);
      await temizle(tester);
    }
  });
}
