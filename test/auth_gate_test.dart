import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:solar_app/models/panel.dart';
import 'package:solar_app/screens/access_pending_page.dart';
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

  testWidgets('yetkili != true iken AccessPendingPage gösterilir; FCM kurulmaz', (WidgetTester tester) async {
    final mockFcm = MockFcmService(repository: MockSolarRepository());
    final user = MockUser(uid: 'uid_unauth', email: 'unauth@example.com');

    await tester.pumpWidget(
      MaterialApp(
        home: AuthGate(
          user: user,
          panelRepository: FakePanelRepository(panelsToReturn: [legacyPanel]),
          fcmService: mockFcm,
          userDocFetcher: (uid) async => {'email': 'unauth@example.com', 'yetkili': false},
        ),
      ),
    );

    await tester.pumpAndSettle();

    expect(find.byType(AccessPendingPage), findsOneWidget);
    expect(find.byType(SolarDashboardPage), findsNothing);
    expect(mockFcm.setupFcmCallCount, equals(0));
  });

  testWidgets('yetkili == true ancak panel listesi boş iken AccessPendingPage gösterilir; FCM kurulmaz', (WidgetTester tester) async {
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

  testWidgets('yetkili == true VE en az bir panel varken SolarDashboardPage açılır ve FCM bir kez kurulur', (WidgetTester tester) async {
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

  testWidgets('Panel sorgusu ağ hatası verirse ve önbellek varsa önbellekten açılır', (WidgetTester tester) async {
    final mockFcm = MockFcmService(repository: MockSolarRepository());
    final user = MockUser(uid: 'uid_cached', email: 'cached@example.com');

    // SharedPreferences'ta önceden kaydedilmiş panel listesi var
    final prefs = await SharedPreferences.getInstance();
    await PanelRepository().saveCachedPanels(prefs, 'uid_cached', [legacyPanel]);

    await tester.pumpWidget(
      MaterialApp(
        home: AuthGate(
          user: user,
          panelRepository: FakePanelRepository(errorToThrow: Exception('Ağ hatası: Firestore unavailable')),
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

  testWidgets('Panel sorgusu ağ hatası verirse ve önbellek YOKSA hata mesajı + Tekrar Dene gösterilir (yetkisiz sayılmaz)', (WidgetTester tester) async {
    final mockFcm = MockFcmService(repository: MockSolarRepository());
    final user = MockUser(uid: 'uid_net_err', email: 'network_err@example.com');

    await tester.pumpWidget(
      MaterialApp(
        home: AuthGate(
          user: user,
          panelRepository: FakePanelRepository(errorToThrow: Exception('unavailable')),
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
}
