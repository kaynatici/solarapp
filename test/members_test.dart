import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:solar_app/models/panel.dart';
import 'package:solar_app/models/report_constants.dart' show kIzleyiciMaxRaporAy;
import 'package:solar_app/screens/access_pending_page.dart';
import 'package:solar_app/screens/dashboard/settings_tab.dart';
import 'package:solar_app/screens/members_page.dart';
import 'package:solar_app/services/auth_service.dart';
import 'package:solar_app/services/member_service.dart';
import 'package:solar_app/widgets/add_device_dialog.dart';

class _FakeService extends MemberService {
  final MembersView view;
  final calls = <String>[];
  Object? error;

  _FakeService(this.view) : super(panelId: 'P1');

  @override
  Stream<MembersView> watch() => Stream.value(view);

  Future<void> _log(String s) async {
    if (error != null) throw error!;
    calls.add(s);
  }

  @override
  Future<void> setRole(String uid, PanelRole role) => _log('rol $uid ${role.name}');

  @override
  Future<void> reject(String uid) => _log('ret $uid');

  @override
  Future<void> remove(String uid) => _log('cikar $uid');
}

class _PendingAuth extends AuthService {
  @override
  Future<JoinResult> addDevice({required String cihazId, required String eslestirmeKodu}) async =>
      JoinResult.onayBekliyor;
}

void main() {
  group('Roller', () {
    test('roller alanı yoksa ilk üye sahip, diğerleri izleyicidir', () {
      const uids = ['u1', 'u2'];
      expect(PanelRole.of('u1', uyeUidler: uids), PanelRole.sahip);
      expect(PanelRole.of('u2', uyeUidler: uids), PanelRole.izleyici);
      expect(PanelRole.of('u3', uyeUidler: uids), PanelRole.izleyici);
      expect(PanelRole.of(null, uyeUidler: uids), PanelRole.izleyici);
    });

    test('roller alanı okunur; bilinmeyen veya eksik rol izleyici sayılır, üye olmayana rol verilmez', () {
      final p = Panel.fromJson('P1', {
        'uyeUidler': ['u1', 'u2', 'u3'],
        'roller': {'u1': 'izleyici', 'u2': 'sahip', 'u3': 'kral', 'u9': 'sahip'},
      });
      expect(['u1', 'u2', 'u3', 'u9'].map(p.roleOf),
          [PanelRole.izleyici, PanelRole.sahip, PanelRole.izleyici, PanelRole.izleyici]);
      // Çevrimdışı önbellekte ve fiyat değişince korunur
      expect(Panel.fromJson('P1', p.toMapWithId()).roleOf('u2'), PanelRole.sahip);
      expect(p.withBirimFiyat(3).roleOf('u2'), PanelRole.sahip);
    });

    test('yetkiler: izleyici değiştiremez, raporu ay sınırlıdır', () {
      expect(PanelRole.values.where((r) => r.canEdit), [PanelRole.sahip, PanelRole.yonetici]);
      expect(PanelRole.values.map((r) => r.maxReportMonths), [null, null, kIzleyiciMaxRaporAy]);
    });
  });

  group('PanelMembership', () {
    final eski = PanelMembership.of({
      'uyeUidler': ['u1', 'u2']
    });

    test('onay listenin sonuna ekler ve tüm rolleri yazar', () {
      expect(eski.withRole('u3', PanelRole.izleyici).toUpdate(), {
        'uyeUidler': ['u1', 'u2', 'u3'],
        'roller': {'u1': 'sahip', 'u2': 'izleyici', 'u3': 'izleyici'},
      });
    });

    test('rol değişikliği ve çıkarma', () {
      final m = eski.withRole('u2', PanelRole.yonetici);
      expect(m.toUpdate()['roller'], {'u1': 'sahip', 'u2': 'yonetici'});
      expect(m.without('u2').toUpdate(), {
        'uyeUidler': ['u1'],
        'roller': {'u1': 'sahip'},
      });
    });
  });

  final view = MembersView.from({
    'uyeUidler': ['u1', 'u2'],
    'roller': {'u1': 'sahip', 'u2': 'izleyici'},
  }, {
    'u1': null,
    'u2': 'ayse',
    'u3': 'mehmet',
  });

  test('MembersView üyeleri ve bekleyenleri ayırır', () {
    expect(view.members.map((m) => m.uid), ['u1', 'u2']);
    expect(view.pending.single.displayName, 'mehmet');
    expect(const PanelMember(uid: 'abcdefgh', role: PanelRole.izleyici).displayName, 'Kullanıcı abcdef');
  });

  Future<_FakeService> pump(WidgetTester tester) async {
    final service = _FakeService(view);
    await tester.pumpWidget(MaterialApp(
      home: MembersPage(service: service, panelName: 'Çatı', currentUid: 'u1', currentName: 'ali'),
    ));
    await tester.pumpAndSettle();
    return service;
  }

  testWidgets('Sahip isteği onaylar, reddeder, rol verir ve onaylayarak çıkarır', (tester) async {
    final s = await pump(tester);
    expect(find.text('ali (siz)'), findsOneWidget);
    expect(find.byTooltip('Çıkar'), findsOneWidget, reason: 'sahip kendini çıkaramaz');

    await tester.tap(find.text('Onayla'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Reddet'));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('rol_u2')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Yönetici').last);
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Çıkar'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Vazgeç'));
    await tester.pumpAndSettle();
    expect(s.calls, ['rol u3 izleyici', 'ret u3', 'rol u2 yonetici']);

    await tester.tap(find.byTooltip('Çıkar'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Çıkar'));
    await tester.pumpAndSettle();
    expect(s.calls.last, 'cikar u2');
  });

  testWidgets('İşlem başarısızsa mesaj gösterilir ve düğmeler yeniden açılır', (tester) async {
    final s = await pump(tester)
      ..error = Exception('ağ');
    await tester.tap(find.text('Onayla'));
    await tester.pumpAndSettle();
    expect(find.textContaining('İşlem yapılamadı'), findsOneWidget);
    s.error = null;
    await tester.tap(find.text('Onayla'));
    await tester.pumpAndSettle();
    expect(s.calls, ['rol u3 izleyici']);
  });

  testWidgets('Onay bekleyen kullanıcı bilgilendirilir', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: AccessPendingPage(email: 'mehmet', onRecheck: () {}, pendingPanels: const ['SOLAR-1']),
    ));
    expect(find.text('Onay Bekleniyor'), findsOneWidget);
    expect(find.textContaining('SOLAR-1 için isteğiniz gönderildi'), findsOneWidget);

    await tester.pumpWidget(MaterialApp(home: Scaffold(body: AddDeviceDialog(authService: _PendingAuth()))));
    await tester.tap(find.text('Ekle'));
    await tester.pumpAndSettle();
    expect(find.text('İstek Gönderildi'), findsOneWidget);
  });

  testWidgets('Ayarlar: rol gösterilir, kullanıcı yönetimi yalnızca sahipte açılır', (tester) async {
    tester.view.physicalSize = const Size(800, 3000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    Future<void> settings(PanelRole role, VoidCallback? onManage, int pending) => tester.pumpWidget(MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: SettingsTab(
                isDark: false,
                onThemeChanged: (_) {},
                notifyPowerDrop: true,
                notifyConnectivity: true,
                notifyFirebaseDelay: true,
                notifyUretimDurdu: true,
                onNotifyChanged: (_, _) {},
                onClearCache: () {},
                cacheSizeStr: '',
                onResetCharts: () {},
                appVersion: '',
                isOffline: false,
                lastDataTimeStr: '',
                onLogout: () {},
                role: role,
                onManageMembers: onManage,
                pendingMemberCount: pending,
              ),
            ),
          ),
        ));
    await settings(PanelRole.izleyici, null, 0);
    expect(find.text('Rolünüz: İzleyici'), findsOneWidget);
    expect(find.text('Kullanıcıları Yönet'), findsNothing);

    bool opened = false;
    await settings(PanelRole.sahip, () => opened = true, 2);
    expect(find.text('2 istek onay bekliyor'), findsOneWidget);
    await tester.tap(find.text('Kullanıcıları Yönet'));
    expect(opened, isTrue);
  });
}
