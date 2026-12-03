import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:solar_app/models/panel.dart';
import 'package:solar_app/screens/access_pending_page.dart';
import 'package:solar_app/screens/auth_gate.dart';
import 'package:solar_app/screens/solar_dashboard_page.dart';
import 'package:solar_app/services/auth_service.dart';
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
  int setupFcmCallCount = 0;

  MockFcmService({required super.repository});

  @override
  Future<void> setupFCM() async {
    setupFcmCallCount++;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const legacyPanel = Panel(
    id: Panel.legacyId,
    ad: 'Test Legacy Panel',
    enlem: 37.0,
    boylam: 36.0,
    birimFiyat: 2.8,
    olcumAraligiDk: 10,
    uyeUidler: ['u1'],
    eskiYol: true,
  );

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('Belge yokken ilk kayıt oluşturulur ve yetkisiz sayılır; FCM kurulmaz', (WidgetTester tester) async {
    bool createCalled = false;
    Map<String, dynamic>? createdData;

    final mockFcm = MockFcmService(repository: MockSolarRepository());
    final user = MockUser(uid: 'uid_new', email: 'new@example.com');

    await tester.pumpWidget(
      MaterialApp(
        home: AuthGate(
          user: user,
          panelRepository: FakePanelRepository(),
          fcmService: mockFcm,
          userDocFetcher: (uid) async => null, // Belge yok
          userDocCreator: (uid, data) async {
            createCalled = true;
            createdData = data;
          },
        ),
      ),
    );

    await tester.pumpAndSettle();

    expect(createCalled, isTrue);
    expect(createdData?['email'], equals('new@example.com'));
    expect(createdData?.containsKey('yetkili'), isFalse);
    expect(find.byType(AccessPendingPage), findsOneWidget);
    expect(find.byType(SolarDashboardPage), findsNothing);
    expect(mockFcm.setupFcmCallCount, equals(0));
  });

  testWidgets('yetkili alanı gerekmez: panel üyeliği olan kullanıcı panoya girer', (WidgetTester tester) async {
    final mockFcm = MockFcmService(repository: MockSolarRepository());
    final user = MockUser(uid: 'uid_member', email: 'member@solarapp.local');

    await tester.pumpWidget(
      MaterialApp(
        home: AuthGate(
          user: user,
          panelRepository: FakePanelRepository(panelsToReturn: [legacyPanel]),
          fcmService: mockFcm,
          userDocFetcher: (uid) async => {'email': 'member@solarapp.local'},
        ),
      ),
    );

    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(seconds: 1));

    expect(find.byType(SolarDashboardPage), findsOneWidget);
    expect(mockFcm.setupFcmCallCount, equals(1));

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('Üyelik değişince (kayıt/cihaz ekleme) paneller yeniden yüklenir', (WidgetTester tester) async {
    final mockFcm = MockFcmService(repository: MockSolarRepository());
    final repo = FakePanelRepository();
    final user = MockUser(uid: 'uid_join', email: 'join@solarapp.local');

    await tester.pumpWidget(
      MaterialApp(
        home: AuthGate(
          user: user,
          panelRepository: repo,
          fcmService: mockFcm,
          userDocFetcher: (uid) async => {'email': 'join@solarapp.local'},
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(AccessPendingPage), findsOneWidget);

    repo.panelsToReturn = [legacyPanel];
    AuthService.uyelikDegisti.value++;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(SolarDashboardPage), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('panel listesi boş iken AccessPendingPage gösterilir; FCM kurulmaz', (WidgetTester tester) async {
    final mockFcm = MockFcmService(repository: MockSolarRepository());
    final user = MockUser(uid: 'uid_no_panel', email: 'no_panel@example.com');

    await tester.pumpWidget(
      MaterialApp(
        home: AuthGate(
          user: user,
          panelRepository: FakePanelRepository(panelsToReturn: []), // Boş panel listesi
          fcmService: mockFcm,
          userDocFetcher: (uid) async => {'email': 'no_panel@example.com', 'yetkili': true},
        ),
      ),
    );

    await tester.pumpAndSettle();

    expect(find.byType(AccessPendingPage), findsOneWidget);
    expect(find.byType(SolarDashboardPage), findsNothing);
    expect(mockFcm.setupFcmCallCount, equals(0));
  });

  testWidgets('en az bir panel varken SolarDashboardPage açılır ve FCM bir kez kurulur', (WidgetTester tester) async {
    final mockFcm = MockFcmService(repository: MockSolarRepository());
    final user = MockUser(uid: 'uid_auth', email: 'auth@example.com');

    await tester.pumpWidget(
      MaterialApp(
        home: AuthGate(
          user: user,
          panelRepository: FakePanelRepository(panelsToReturn: [legacyPanel]),
          fcmService: mockFcm,
          userDocFetcher: (uid) async => {'email': 'auth@example.com', 'yetkili': true},
        ),
      ),
    );

    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(seconds: 1));

    expect(find.byType(SolarDashboardPage), findsOneWidget);
    expect(mockFcm.setupFcmCallCount, equals(1));

    // Dashboard'u temizle (periodic timer'ı iptal etmek için)
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('Panel sorgusu unavailable hatası verirse ve önbellek varsa önbellekten açılır', (WidgetTester tester) async {
    final mockFcm = MockFcmService(repository: MockSolarRepository());
    final user = MockUser(uid: 'uid_cached_unavail', email: 'cached@example.com');

    final prefs = await SharedPreferences.getInstance();
    await PanelRepository().saveCachedPanels(prefs, 'uid_cached_unavail', [legacyPanel]);

    await tester.pumpWidget(
      MaterialApp(
        home: AuthGate(
          user: user,
          panelRepository: FakePanelRepository(
            errorToThrow: FirebaseException(plugin: 'cloud_firestore', code: 'unavailable'),
          ),
          fcmService: mockFcm,
          userDocFetcher: (uid) async => {'email': 'cached@example.com', 'yetkili': true},
        ),
      ),
    );

    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(seconds: 1));

    expect(find.byType(SolarDashboardPage), findsOneWidget);

    // Dashboard'u temizle (periodic timer'ı iptal etmek için)
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('Panel sorgusu deadline-exceeded hatası verirse ve önbellek varsa önbellekten açılır', (WidgetTester tester) async {
    final mockFcm = MockFcmService(repository: MockSolarRepository());
    final user = MockUser(uid: 'uid_cached_deadline', email: 'deadline@example.com');

    final prefs = await SharedPreferences.getInstance();
    await PanelRepository().saveCachedPanels(prefs, 'uid_cached_deadline', [legacyPanel]);

    await tester.pumpWidget(
      MaterialApp(
        home: AuthGate(
          user: user,
          panelRepository: FakePanelRepository(
            errorToThrow: FirebaseException(plugin: 'cloud_firestore', code: 'deadline-exceeded'),
          ),
          fcmService: mockFcm,
          userDocFetcher: (uid) async => {'email': 'deadline@example.com', 'yetkili': true},
        ),
      ),
    );

    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(seconds: 1));

    expect(find.byType(SolarDashboardPage), findsOneWidget);

    // Dashboard'u temizle (periodic timer'ı iptal etmek için)
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('Panel sorgusu permission-denied verirse: önbellek silinir, kullanılmaz ve hata ekranı gösterilir', (WidgetTester tester) async {
    final mockFcm = MockFcmService(repository: MockSolarRepository());
    final user = MockUser(uid: 'uid_perm_denied', email: 'perm@example.com');

    final prefs = await SharedPreferences.getInstance();
    await PanelRepository().saveCachedPanels(prefs, 'uid_perm_denied', [legacyPanel]);
    expect(PanelRepository().getCachedPanels(prefs, 'uid_perm_denied'), isNotEmpty);

    await tester.pumpWidget(
      MaterialApp(
        home: AuthGate(
          user: user,
          panelRepository: FakePanelRepository(
            errorToThrow: FirebaseException(plugin: 'cloud_firestore', code: 'permission-denied'),
          ),
          fcmService: mockFcm,
          userDocFetcher: (uid) async => {'email': 'perm@example.com', 'yetkili': true},
        ),
      ),
    );

    await tester.pumpAndSettle();

    expect(find.byType(SolarDashboardPage), findsNothing);
    expect(find.byType(AccessPendingPage), findsOneWidget);
    expect(find.text('Tekrar Dene'), findsOneWidget);
    expect(mockFcm.setupFcmCallCount, equals(0));

    // Önbelleğin silindiğini doğrula
    expect(PanelRepository().getCachedPanels(prefs, 'uid_perm_denied'), isEmpty);
  });

  testWidgets('Panel sorgusu bilinmeyen hata verirse: önbellek kullanılmaz ve hata ekranı gösterilir', (WidgetTester tester) async {
    final mockFcm = MockFcmService(repository: MockSolarRepository());
    final user = MockUser(uid: 'uid_unknown_err', email: 'unknown@example.com');

    final prefs = await SharedPreferences.getInstance();
    await PanelRepository().saveCachedPanels(prefs, 'uid_unknown_err', [legacyPanel]);

    await tester.pumpWidget(
      MaterialApp(
        home: AuthGate(
          user: user,
          panelRepository: FakePanelRepository(
            errorToThrow: Exception('Bilinmeyen dahili hata'),
          ),
          fcmService: mockFcm,
          userDocFetcher: (uid) async => {'email': 'unknown@example.com', 'yetkili': true},
        ),
      ),
    );

    await tester.pumpAndSettle();

    expect(find.byType(SolarDashboardPage), findsNothing);
    expect(find.byType(AccessPendingPage), findsOneWidget);
    expect(find.text('Tekrar Dene'), findsOneWidget);
    expect(mockFcm.setupFcmCallCount, equals(0));
  });

  testWidgets('Başarılı sorgu önbelleği günceller; çıkarılan panel listeden kaybolur ve ilk panele düşer', (WidgetTester tester) async {
    final mockFcm = MockFcmService(repository: MockSolarRepository());
    final user = MockUser(uid: 'uid_updated_cache', email: 'updated@example.com');

    final panelA = Panel(
      id: 'panel_a',
      ad: 'Panel A',
      enlem: 39.0,
      boylam: 32.0,
      birimFiyat: 2.0,
      olcumAraligiDk: 1,
      uyeUidler: const ['uid_updated_cache'],
      olusturmaTarihi: DateTime(2026, 1, 1),
      eskiYol: false,
    );
    final panelB = Panel(
      id: 'panel_b',
      ad: 'Panel B (Çıkarılacak)',
      enlem: 40.0,
      boylam: 29.0,
      birimFiyat: 3.0,
      olcumAraligiDk: 1,
      uyeUidler: const ['uid_updated_cache'],
      olusturmaTarihi: DateTime(2026, 1, 1),
      eskiYol: false,
    );

    final prefs = await SharedPreferences.getInstance();
    // Önceden panelB seçilmiş ve önbellekte her iki panel var
    await PanelRepository().saveCachedPanels(prefs, 'uid_updated_cache', [panelA, panelB]);
    await PanelRepository().setSelectedPanelId(prefs, 'panel_b');

    // Sunucu sorgusu yalnızca panelA döndürüyor (kullanıcı panelB'den çıkarılmış)
    await tester.pumpWidget(
      MaterialApp(
        home: AuthGate(
          user: user,
          panelRepository: FakePanelRepository(panelsToReturn: [panelA]),
          fcmService: mockFcm,
          userDocFetcher: (uid) async => {'email': 'updated@example.com', 'yetkili': true},
        ),
      ),
    );

    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(seconds: 1));

    expect(find.byType(SolarDashboardPage), findsOneWidget);

    // Önbellek yalnızca panelA ile güncellendi
    final updatedCache = PanelRepository().getCachedPanels(prefs, 'uid_updated_cache');
    expect(updatedCache.length, equals(1));
    expect(updatedCache.first.id, equals('panel_a'));

    // Seçili panel artık listede olmayan panelB yerine panelA'ya düştü
    expect(PanelRepository().getSelectedPanelId(prefs), equals('panel_a'));

    // Dashboard'u temizle
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('Panel sorgusu ağ hatası verirse ve önbellek YOKSA hata mesajı + Tekrar Dene gösterilir (yetkisiz sayılmaz)', (WidgetTester tester) async {
    final mockFcm = MockFcmService(repository: MockSolarRepository());
    final user = MockUser(uid: 'uid_net_err', email: 'network_err@example.com');

    await tester.pumpWidget(
      MaterialApp(
        home: AuthGate(
          user: user,
          panelRepository: FakePanelRepository(
            errorToThrow: FirebaseException(plugin: 'cloud_firestore', code: 'unavailable'),
          ),
          fcmService: mockFcm,
          userDocFetcher: (uid) async => {'email': 'network_err@example.com', 'yetkili': true},
        ),
      ),
    );

    await tester.pumpAndSettle();

    expect(find.byType(AccessPendingPage), findsOneWidget);
    expect(find.text('Tekrar Dene'), findsOneWidget);
    expect(mockFcm.setupFcmCallCount, equals(0));
  });

  testWidgets('yetkili kullanıcıda FCM bir kez kurulur, panel değişiminde tekrar kurulmaz', (WidgetTester tester) async {
    final mockFcm = MockFcmService(repository: MockSolarRepository());
    final user = MockUser(uid: 'uid_fcm_once', email: 'fcm_once@example.com');

    final panel1 = Panel(
      id: 'panel_1',
      ad: 'Panel 1',
      enlem: 39.0,
      boylam: 32.0,
      birimFiyat: 2.0,
      olcumAraligiDk: 1,
      uyeUidler: const ['uid_fcm_once'],
      olusturmaTarihi: DateTime(2026, 1, 1),
      eskiYol: false,
    );
    final panel2 = Panel(
      id: 'panel_2',
      ad: 'Panel 2',
      enlem: 40.0,
      boylam: 29.0,
      birimFiyat: 3.0,
      olcumAraligiDk: 1,
      uyeUidler: const ['uid_fcm_once'],
      olusturmaTarihi: DateTime(2026, 1, 1),
      eskiYol: false,
    );

    await tester.pumpWidget(
      MaterialApp(
        home: AuthGate(
          user: user,
          panelRepository: FakePanelRepository(panelsToReturn: [panel1, panel2]),
          fcmService: mockFcm,
          userDocFetcher: (uid) async => {'email': 'fcm_once@example.com', 'yetkili': true},
        ),
      ),
    );

    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(seconds: 1));

    // İlk açılışta setupFCM tam 1 kez çağrıldı
    expect(mockFcm.setupFcmCallCount, equals(1));

    // SolarDashboardPage'in onPanelChanged callback'ini çağırarak panel2'ye geçiş yapalım
    final dashboardFinder = find.byType(SolarDashboardPage);
    expect(dashboardFinder, findsOneWidget);
    final dashboard = tester.widget<SolarDashboardPage>(dashboardFinder);
    dashboard.onPanelChanged?.call(panel2);

    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(seconds: 1));

    // Panel değişti ancak setupFCM tekrar çağrılmadı (hâlâ 1)
    expect(mockFcm.setupFcmCallCount, equals(1));

    // Dashboard'u temizle
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });
}
