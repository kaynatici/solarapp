import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:solar_app/models/panel.dart';
import 'package:solar_app/screens/auth_gate.dart';
import 'package:solar_app/screens/solar_dashboard_page.dart';
import 'package:solar_app/services/fcm_service.dart';
import 'package:solar_app/services/panel_repository.dart';
import 'package:solar_app/services/solar_repository.dart';

class MockUser implements User {
  @override
  final String uid;
  @override
  final String? email;

  MockUser({required this.uid, this.email});

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class FakePanelRepository extends PanelRepository {
  List<Panel> panelsToReturn;
  Object? errorToThrow;

  FakePanelRepository({this.panelsToReturn = const [], this.errorToThrow});

  @override
  Future<List<Panel>> fetchPanelsForUser(String uid) async {
    if (errorToThrow != null) throw errorToThrow!;
    return panelsToReturn;
  }
}

class MockSolarRepository implements SolarRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class MockFcmService extends FcmService {
  MockFcmService({required super.repository});

  @override
  Future<void> setupFCM() async {}

  @override
  void cancelSubscriptions() {}

  @override
  Future<void> unsubscribeAndDeleteToken() async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  final panelA = Panel(
    id: 'panel_a',
    ad: 'Çatı Güneş Paneli A',
    enlem: 39.9,
    boylam: 32.8,
    birimFiyat: 2.5,
    olcumAraligiDk: 1,
    uyeUidler: const ['user_1'],
    olusturmaTarihi: DateTime(2026, 1, 1),
    eskiYol: false,
  );

  final panelB = Panel(
    id: 'panel_b',
    ad: 'Bahçe Güneş Paneli B',
    enlem: 40.1,
    boylam: 29.0,
    birimFiyat: 3.0,
    olcumAraligiDk: 1,
    uyeUidler: const ['user_1'],
    olusturmaTarihi: DateTime(2026, 1, 1),
    eskiYol: false,
  );

  testWidgets('Tek panel varken panel rozeti/satırı HİÇ çizilmez', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1200, 3000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final mockRepo = MockSolarRepository();
    final mockFcm = MockFcmService(repository: mockRepo);

    await tester.pumpWidget(
      MaterialApp(
        home: SolarDashboardPage(
          repository: mockRepo,
          fcmService: mockFcm,
          panel: panelA,
          userPanels: [panelA],
        ),
      ),
    );

    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(seconds: 1));

    // Tek panelde rozet veya panel adı header'da HİÇ çizilmez
    expect(find.text('Çatı Güneş Paneli A'), findsNothing);
    expect(find.byKey(const ValueKey('panel_selector_button')), findsNothing);

    // Timer temizliği
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('320 px genişlik ve 40 karakterlik panel adıyla header taşmaz (RenderFlex overflow yok)', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(320, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final panelLong = Panel(
      id: 'panel_long',
      ad: '1234567890123456789012345678901234567890', // Tam 40 karakter
      enlem: 39.9,
      boylam: 32.8,
      birimFiyat: 2.5,
      olcumAraligiDk: 1,
      uyeUidler: const ['user_1'],
      olusturmaTarihi: DateTime(2026, 1, 1),
      eskiYol: false,
    );

    final mockRepo = MockSolarRepository();
    final mockFcm = MockFcmService(repository: mockRepo);

    await tester.pumpWidget(
      MaterialApp(
        home: SolarDashboardPage(
          repository: mockRepo,
          fcmService: mockFcm,
          panel: panelLong,
          userPanels: [panelLong, panelB],
        ),
      ),
    );

    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(seconds: 1));

    expect(tester.takeException(), isNull);
    expect(find.byKey(const ValueKey('panel_selector_button')), findsOneWidget);

    // Timer temizliği
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('Birden çok panel varken panel seçici butonu çıkar ve tıklandığında Panel Seçin modalı açılır', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1200, 3000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final mockRepo = MockSolarRepository();
    final mockFcm = MockFcmService(repository: mockRepo);
    Panel? changedPanel;

    await tester.pumpWidget(
      MaterialApp(
        home: SolarDashboardPage(
          repository: mockRepo,
          fcmService: mockFcm,
          panel: panelA,
          userPanels: [panelA, panelB],
          onPanelChanged: (p) => changedPanel = p,
        ),
      ),
    );

    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(seconds: 1));

    // Aktif panel adı ve seçici butonu mevcut
    expect(find.text('Çatı Güneş Paneli A'), findsOneWidget);
    final selectorFinder = find.byKey(const ValueKey('panel_selector_button'));
    expect(selectorFinder, findsOneWidget);

    // Butona tıkla
    await tester.tap(selectorFinder);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    // Modal açıldı: "Panel Seçin" başlığı ve her iki panel adı var
    expect(find.text('Panel Seçin'), findsOneWidget);
    expect(find.text('Çatı Güneş Paneli A'), findsNWidgets(2)); // Header + Modal
    expect(find.text('Bahçe Güneş Paneli B'), findsOneWidget);

    // Seçili panelde radio_button_checked, diğerinde radio_button_off var
    expect(find.byIcon(Icons.radio_button_checked), findsOneWidget);
    expect(find.byIcon(Icons.radio_button_off), findsOneWidget);

    // Bahçe Paneli B'ye tıkla
    await tester.tap(find.byKey(const ValueKey('panel_item_panel_b')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    // Modal kapandı ve callback çağrıldı
    expect(find.text('Panel Seçin'), findsNothing);
    expect(changedPanel, equals(panelB));

    // Timer temizliği
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('Aynı seçili panele tıklandığında callback tetiklenmez, modal kapanır', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1200, 3000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final mockRepo = MockSolarRepository();
    final mockFcm = MockFcmService(repository: mockRepo);
    Panel? changedPanel;

    await tester.pumpWidget(
      MaterialApp(
        home: SolarDashboardPage(
          repository: mockRepo,
          fcmService: mockFcm,
          panel: panelA,
          userPanels: [panelA, panelB],
          onPanelChanged: (p) => changedPanel = p,
        ),
      ),
    );

    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(seconds: 1));

    // Modal aç
    await tester.tap(find.byKey(const ValueKey('panel_selector_button')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    // Zaten seçili olan A paneline tıkla
    await tester.tap(find.byKey(const ValueKey('panel_item_panel_a')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    // Modal kapandı, ancak callback çağrılmadı
    expect(find.text('Panel Seçin'), findsNothing);
    expect(changedPanel, isNull);

    // Timer temizliği
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('AuthGate entegrasyonu: panel değiştirildiğinde SharedPreferences güncellenir ve yeni panelle dashboard yeniden kurulur', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1200, 3000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final mockFcm = MockFcmService(repository: MockSolarRepository());
    final user = MockUser(uid: 'uid_multi', email: 'multi@example.com');
    final prefs = await SharedPreferences.getInstance();

    await tester.pumpWidget(
      MaterialApp(
        home: AuthGate(
          user: user,
          panelRepository: FakePanelRepository(panelsToReturn: [panelA, panelB]),
          fcmService: mockFcm,
          userDocFetcher: (uid) async => {'email': 'multi@example.com', 'yetkili': true},
        ),
      ),
    );

    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(seconds: 1));

    // İlk olarak panelA seçili
    expect(find.text('Çatı Güneş Paneli A'), findsOneWidget);
    expect(PanelRepository().getSelectedPanelId(prefs), equals('panel_a'));

    // Panel seçiciyi aç
    await tester.tap(find.byKey(const ValueKey('panel_selector_button')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('Panel Seçin'), findsOneWidget);

    // Bahçe Paneli B'yi seç
    await tester.tap(find.byKey(const ValueKey('panel_item_panel_b')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(seconds: 1));

    // SharedPreferences güncellendi
    expect(PanelRepository().getSelectedPanelId(prefs), equals('panel_b'));
    // Dashboard yeni panelle yeniden çizildi
    expect(find.text('Bahçe Güneş Paneli B'), findsOneWidget);

    // Timer temizliği
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });
}
