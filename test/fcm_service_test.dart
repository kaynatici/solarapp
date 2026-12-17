import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:solar_app/models/panel.dart';
import 'package:solar_app/screens/solar_dashboard_page.dart';
import 'package:solar_app/services/fcm_service.dart';
import 'package:solar_app/services/notification_service.dart';
import 'package:solar_app/services/solar_repository.dart';

class MockSolarRepository implements SolarRepository {
  final List<String> readDocIds = [];

  @override
  bool? get dbUsesIntTimestamp => true;

  @override
  Future<bool> detectTimestampType() async => true;

  final List<String?> readPanelIds = [];

  @override
  Future<void> markNotificationAsRead(String docId, {String? panelId}) async {
    readDocIds.add(docId);
    readPanelIds.add(panelId);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class TestLifecyclePage extends StatefulWidget {
  final String panelId;
  final FcmService fcmService;
  final ValueChanged<int> onPageReceived;

  const TestLifecyclePage({
    super.key,
    required this.panelId,
    required this.fcmService,
    required this.onPageReceived,
  });

  @override
  State<TestLifecyclePage> createState() => _TestLifecyclePageState();
}

class _TestLifecyclePageState extends State<TestLifecyclePage> {
  void _callback(int page) {
    widget.onPageReceived(page);
  }

  @override
  void initState() {
    super.initState();
    widget.fcmService.attachNavigation(_callback);
  }

  @override
  void dispose() {
    widget.fcmService.detachNavigation(_callback);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Text(widget.panelId);
  }
}

void main() {
  group('FcmService pageForNotificationCategory Tests', () {
    test('Anlık sayfaya (0) giden kategorileri doğru eşler', () {
      final anlikKategoriler = [
        'guc_kaybi',
        'guc_dususu',
        'firebase_gecikmesi',
        'firebase',
        'panel_kritik',
        'panel_uyari',
        'gerilim_dusuk',
        'gerilim_yuksek',
        'uretim_durdu',
        'kus_pisleme',
        'toz_pisleme',
      ];

      for (final kategori in anlikKategoriler) {
        expect(
          FcmService.pageForNotificationCategory(kategori),
          equals(0),
          reason: '$kategori 0 dönmeli',
        );
      }
    });

    test('Ayarlar sayfasına (4) giden kategorileri doğru eşler', () {
      expect(FcmService.pageForNotificationCategory('baglanti'), equals(4));
      expect(FcmService.pageForNotificationCategory('baglanti_kesintisi'), equals(4));
    });

    test('Bilinmeyen, boş ve null kategorilerde varsayılan 0 döner', () {
      expect(FcmService.pageForNotificationCategory(null), equals(0));
      expect(FcmService.pageForNotificationCategory(''), equals(0));
      expect(FcmService.pageForNotificationCategory('   '), equals(0));
      expect(FcmService.pageForNotificationCategory('bilinmeyen_kategori'), equals(0));
      expect(FcmService.pageForNotificationCategory('rapor_hazir'), equals(0));
    });

    test('Büyük/küçük harf duyarsızlığı çalışır', () {
      expect(FcmService.pageForNotificationCategory('GUC_KAYBI'), equals(0));
      expect(FcmService.pageForNotificationCategory('BAGLANTI'), equals(4));
      expect(FcmService.pageForNotificationCategory('Baglanti_Kesintisi'), equals(4));
      expect(FcmService.pageForNotificationCategory('Panel_Kritik'), equals(0));
    });

    test('pageForNotificationData kategori ve rule alanlarını doğru ayrıştırır', () {
      expect(FcmService.pageForNotificationData({'kategori': 'baglanti'}), equals(4));
      expect(FcmService.pageForNotificationData({'rule': 'baglanti_kesintisi'}), equals(4));
      expect(FcmService.pageForNotificationData({'rule': 'uretim_durdu'}), equals(0));
      expect(FcmService.pageForNotificationData({}), equals(0));
    });
  });

  group('NotificationDeduplicator Tests', () {
    test('Aynı ID ikinci kez çağrıldığında reddedilir', () {
      final deduplicator = NotificationDeduplicator();

      expect(deduplicator.shouldProcess('msg_1'), isTrue);
      expect(deduplicator.shouldProcess('msg_1'), isFalse);
      expect(deduplicator.shouldProcess('msg_2'), isTrue);
      expect(deduplicator.shouldProcess('msg_2'), isFalse);
    });

    test('Null veya boş ID her zaman işlenir', () {
      final deduplicator = NotificationDeduplicator();

      expect(deduplicator.shouldProcess(null), isTrue);
      expect(deduplicator.shouldProcess(null), isTrue);
      expect(deduplicator.shouldProcess(''), isTrue);
      expect(deduplicator.shouldProcess(''), isTrue);
    });

    test('Kapasiteyi (100) aşınca en eski ID havuzdan düşer ve tekrar işlenebilir', () {
      final deduplicator = NotificationDeduplicator(maxCapacity: 3);

      expect(deduplicator.shouldProcess('id_1'), isTrue);
      expect(deduplicator.shouldProcess('id_2'), isTrue);
      expect(deduplicator.shouldProcess('id_3'), isTrue);

      // Kapasite doldu (3 eleman)
      expect(deduplicator.count, equals(3));
      expect(deduplicator.shouldProcess('id_1'), isFalse);

      // 4. eleman eklendiğinde en eski 'id_1' düşmeli
      expect(deduplicator.shouldProcess('id_4'), isTrue);
      expect(deduplicator.count, equals(3));

      // 'id_1' artık havuzda olmadığı için tekrar kabul edilir
      expect(deduplicator.shouldProcess('id_1'), isTrue);
    });

    test('clear metodu havuzu sıfırlar', () {
      final deduplicator = NotificationDeduplicator();

      deduplicator.shouldProcess('test_id');
      expect(deduplicator.count, equals(1));

      deduplicator.clear();
      expect(deduplicator.count, equals(0));
      expect(deduplicator.shouldProcess('test_id'), isTrue);
    });
  });

  group('FcmService handleNotificationTap Tests', () {
    test('handleNotificationTap sayfayı onNavigate ile yönlendirir ve docId varsa okundu işaretler', () async {
      final mockRepo = MockSolarRepository();
      int? navigatedPage;

      final fcmService = FcmService(
        repository: mockRepo,
        onNavigate: (page) => navigatedPage = page,
      );

      fcmService.handleNotificationTap({
        'kategori': 'baglanti',
        'docId': 'doc_123',
      });

      expect(navigatedPage, equals(4));
      expect(mockRepo.readDocIds, contains('doc_123'));
    });

    test('docId yoksa ama id varsa id alanından okundu işaretler', () async {
      final mockRepo = MockSolarRepository();
      int? navigatedPage;

      final fcmService = FcmService(
        repository: mockRepo,
        onNavigate: (page) => navigatedPage = page,
      );

      fcmService.handleNotificationTap({
        'kategori': 'guc_kaybi',
        'id': 'legacy_id_456',
      });

      expect(navigatedPage, equals(0));
      expect(mockRepo.readDocIds, contains('legacy_id_456'));
    });
  });

  group('FcmService Navigation Attach/Detach & Pending Navigation Tests (2d)', () {
    testWidgets('Sayfa bağlanmamışken bildirim tıklanırsa pendingNavigation oluşturulur; bağlanınca bir kare sonra tek seferlik tüketilir', (WidgetTester tester) async {
      await tester.pumpWidget(const SizedBox());
      final mockRepo = MockSolarRepository();
      final fcmService = FcmService(repository: mockRepo);

      // Henüz sayfa bağlı değil
      fcmService.handleNotificationTap({'kategori': 'baglanti', 'panelId': 'panel_42'});

      expect(fcmService.pendingNavigation, equals(const PendingNavigation(page: 4, panelId: 'panel_42')));

      // Sayfa bağlandığında callback hemen çağrılmaz (frame sonrasına planlanır)
      int? navigatedPage;
      fcmService.attachNavigation((page) => navigatedPage = page);

      expect(fcmService.pendingNavigation, isNull);
      expect(navigatedPage, isNull); // Henüz frame geçmedi

      // Bir kare ilerlet (post-frame callback tetiklenir)
      await tester.pump();

      expect(navigatedPage, equals(4)); // Post-frame callback ile çalıştı
    });

    testWidgets('attachNavigation sonrası kareden önce detach edilirse callback iptal edilir', (WidgetTester tester) async {
      await tester.pumpWidget(const SizedBox());
      final mockRepo = MockSolarRepository();
      final fcmService = FcmService(repository: mockRepo);

      fcmService.handleNotificationTap({'kategori': 'baglanti'});
      int? navigatedPage;
      fcmService.attachNavigation((page) => navigatedPage = page);
      fcmService.detachNavigation();

      await tester.pump();
      expect(navigatedPage, isNull);
    });

    test('detachNavigation sonrası tıklamalarda ölü callback çağrılmaz ve beklemeye alınır', () {
      final mockRepo = MockSolarRepository();
      int callCount = 0;
      final fcmService = FcmService(
        repository: mockRepo,
        onNavigate: (_) => callCount++,
      );

      // Bağlıyken çalışır
      fcmService.handleNotificationTap({'kategori': 'baglanti'});
      expect(callCount, equals(1));

      // Detach edilir
      fcmService.detachNavigation();

      // Detach sonrası ölü callback çağrılmaz
      fcmService.handleNotificationTap({'kategori': 'baglanti'});
      expect(callCount, equals(1));
      expect(fcmService.pendingNavigation, isNotNull);
    });

    testWidgets('KANIT: ValueKey değişiminde yeni sayfanın initStatei eski sayfanın disposedan önce çalışır, detachNavigation yeni callbacki siler', (WidgetTester tester) async {
      final mockRepo = MockSolarRepository();
      final fcmService = FcmService(repository: mockRepo);
      // 1. Panel 1 ile render et
      await tester.pumpWidget(
        MaterialApp(
          home: TestLifecyclePage(
            key: const ValueKey('panel_1'),
            panelId: 'panel_1',
            fcmService: fcmService,
            onPageReceived: (_) {},
          ),
        ),
      );

      // 2. Panel 2'ye geç (yeni ValueKey)
      int? newNavigatedPage;
      await tester.pumpWidget(
        MaterialApp(
          home: TestLifecyclePage(
            key: const ValueKey('panel_2'),
            panelId: 'panel_2',
            fcmService: fcmService,
            onPageReceived: (page) => newNavigatedPage = page,
          ),
        ),
      );

      // 3. Bildirime tıklanır
      fcmService.handleNotificationTap({'kategori': 'baglanti'});

      // detachNavigation(callback) sayesinde eski sayfanın dispose'u yeni sayfanın callback'ini silmez
      expect(newNavigatedPage, equals(4));
    });

    test('eski sayfanın detachNavigation(callback1) çağrısı aktif callback2yi silmez', () {
      final mockRepo = MockSolarRepository();
      final fcmService = FcmService(repository: mockRepo);
      int callCount1 = 0;
      int callCount2 = 0;
      void cb1(int p) => callCount1++;
      void cb2(int p) => callCount2++;

      fcmService.attachNavigation(cb1);
      // Yeni sayfa bağlandı
      fcmService.attachNavigation(cb2);

      // Eski sayfa dispose oldu ve cb1'i detach etti
      fcmService.detachNavigation(cb1);

      // cb2 hâlâ aktif olmalı
      fcmService.handleNotificationTap({'kategori': 'baglanti'});
      expect(callCount1, equals(0));
      expect(callCount2, equals(1));
    });

    test('kendi callbackini sildikten sonra bildirim tıklaması pendingNavigationa düşer', () {
      final mockRepo = MockSolarRepository();
      final fcmService = FcmService(repository: mockRepo);
      int callCount = 0;
      void cb(int p) => callCount++;

      fcmService.attachNavigation(cb);
      fcmService.detachNavigation(cb);

      fcmService.handleNotificationTap({'kategori': 'baglanti'});
      expect(callCount, equals(0));
      expect(fcmService.pendingNavigation, equals(const PendingNavigation(page: 4)));
    });

    test('aynı callback iki kez attach veya detach edilirse bir şey bozulmaz', () {
      final mockRepo = MockSolarRepository();
      final fcmService = FcmService(repository: mockRepo);
      int callCount = 0;
      void cb(int p) => callCount++;

      fcmService.attachNavigation(cb);
      fcmService.attachNavigation(cb); // İkinci attach

      fcmService.handleNotificationTap({'kategori': 'baglanti'});
      expect(callCount, equals(1));

      fcmService.detachNavigation(cb);
      fcmService.detachNavigation(cb); // İkinci detach

      fcmService.handleNotificationTap({'kategori': 'baglanti'});
      expect(callCount, equals(1)); // Artık çağrılmaz
      expect(fcmService.pendingNavigation, isNotNull);
    });
  });

  group('FcmService setupFCM Dayanıklılık ve Yeniden Deneme Tests (Düzeltme C)', () {
    test('getToken/izin hatası durumunda bayrak false kalır ve ikinci çağrı yeniden dener', () async {
      final mockRepo = MockSolarRepository();
      int handlerCallCount = 0;
      bool shouldThrow = true;

      final fcmService = FcmService(
        repository: mockRepo,
        setupHandler: () async {
          handlerCallCount++;
          if (shouldThrow) {
            throw Exception('FCM getToken izin hatası');
          }
        },
      );

      // İlk çağrı hata fırlatır
      await fcmService.setupFCM();
      expect(handlerCallCount, equals(1));
      expect(fcmService.isInitialized, isFalse);

      // İkinci çağrıda hata çözüldü
      shouldThrow = false;
      await fcmService.setupFCM();
      expect(handlerCallCount, equals(2));
      expect(fcmService.isInitialized, isTrue);
    });

    test('başarılı kurulum sonrasında ikinci çağrı no-op olur', () async {
      final mockRepo = MockSolarRepository();
      int handlerCallCount = 0;

      final fcmService = FcmService(
        repository: mockRepo,
        setupHandler: () async {
          handlerCallCount++;
        },
      );

      await fcmService.setupFCM();
      expect(handlerCallCount, equals(1));
      expect(fcmService.isInitialized, isTrue);

      // İkinci çağrı: no-op olmalı
      await fcmService.setupFCM();
      expect(handlerCallCount, equals(1));
      expect(fcmService.isInitialized, isTrue);
    });

    test('eşzamanlı iki setupFCM çağrısında kurulum yalnızca bir kez yürütülür', () async {
      final mockRepo = MockSolarRepository();
      int handlerCallCount = 0;
      final completer = Completer<void>();

      final fcmService = FcmService(
        repository: mockRepo,
        setupHandler: () async {
          handlerCallCount++;
          await completer.future;
        },
      );

      // İki çağrı eşzamanlı başlatılır
      final future1 = fcmService.setupFCM();
      final future2 = fcmService.setupFCM();

      // Kurulum tamamlanır
      completer.complete();
      await Future.wait([future1, future2]);

      expect(handlerCallCount, equals(1));
      expect(fcmService.isInitialized, isTrue);
    });

    test('cancelSubscriptions bayrağı sıfırlar ve tekrar kuruluma izin verir', () async {
      final mockRepo = MockSolarRepository();
      int handlerCallCount = 0;

      final fcmService = FcmService(
        repository: mockRepo,
        setupHandler: () async => handlerCallCount++,
      );

      await fcmService.setupFCM();
      expect(fcmService.isInitialized, isTrue);
      expect(handlerCallCount, equals(1));

      fcmService.cancelSubscriptions();
      expect(fcmService.isInitialized, isFalse);

      await fcmService.setupFCM();
      expect(fcmService.isInitialized, isTrue);
      expect(handlerCallCount, equals(2));
    });
  });

  group('FcmService Bağlantı Dönünce Yeniden Kurulum Tests (Düzeltme B)', () {
    testWidgets(
      'kurulum hata verir, bağlantı dönünce ikinci çağrı başarılı olur; bağlantı gidip gelince kuruluysa ikinci kez kurulmaz',
      (WidgetTester tester) async {
        SharedPreferences.setMockInitialValues({});
        final mockRepo = MockSolarRepository();
        int fcmSetupCallCount = 0;
        bool shouldFcmThrow = true;
        bool currentInternet = false;

        final fcmService = FcmService(
          repository: mockRepo,
          setupHandler: () async {
            fcmSetupCallCount++;
            if (shouldFcmThrow) {
              throw Exception('FCM çevrimdışı hatası');
            }
          },
        );

        // 1. İlk kurulum çevrimdışıyken hata fırlatır
        await fcmService.setupFCM();
        expect(fcmSetupCallCount, equals(1));
        expect(fcmService.isInitialized, isFalse);

        final panelA = Panel(
          id: 'panel_a',
          ad: 'Panel A',
          enlem: 39.0,
          boylam: 35.0,
          birimFiyat: 2.5,
          olcumAraligiDk: 5,
          uyeUidler: const ['test_uid'],
          eskiYol: false,
        );

        // 2. Dashboard başlatılır (internetChecker false döner -> isOffline = true)
        await tester.pumpWidget(
          MaterialApp(
            home: SolarDashboardPage(
              repository: mockRepo,
              fcmService: fcmService,
              panel: panelA,
              userPanels: [panelA],
              internetChecker: () async => currentInternet,
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        final dashboardState = tester.state(find.byType(SolarDashboardPage)) as dynamic;
        dashboardState.setState(() {
          dashboardState.isOffline = true;
        });
        await tester.pump();

        // Çevrimdışı iken bağlantı kontrolü çalışsa bile setupFCM çağrılmamalıdır
        await tester.pump(const Duration(seconds: 11));
        expect(fcmSetupCallCount, equals(1));
        expect(fcmService.isInitialized, isFalse);

        // 3. Bağlantı geri gelir (currentInternet = true, hata çözüldü)
        currentInternet = true;
        shouldFcmThrow = false;

        // 10 saniyelik periyodik timer tetiklenir -> _checkInternetConnection çalışır
        await tester.pump(const Duration(seconds: 11));

        // İkinci çağrı başarılı olmalı ve isInitialized true olmalı
        expect(fcmSetupCallCount, equals(2));
        expect(fcmService.isInitialized, isTrue);

        // 4. Bağlantı gidip gelsin:
        // isOffline = true simüle edilir
        dashboardState.setState(() {
          dashboardState.isOffline = true;
        });
        await tester.pump();

        // Bağlantı tekrar kontrol edilir (zaten kurulu olduğu için no-op olmalı)
        await tester.pump(const Duration(seconds: 11));

        // Kurulum tekrar çalıştırılmamalı, sayaç 2 kalmalı
        expect(fcmSetupCallCount, equals(2));
        expect(fcmService.isInitialized, isTrue);

        // Test biterken widget dispose edilir (timer iptali)
        await tester.pumpWidget(const SizedBox());
      },
    );
  });

  group('FcmService İptal Nesli ve Çıkış Bekleme Tests (Düzeltme C)', () {
    test('kurulum sürerken cancelSubscriptions çağrılırsa isInitialized false kalır', () async {
      final mockRepo = MockSolarRepository();
      final setupCompleter = Completer<void>();

      late final FcmService fcmService;
      fcmService = FcmService(
        repository: mockRepo,
        setupHandler: () async {
          await setupCompleter.future;
        },
      );

      final setupFuture = fcmService.setupFCM();
      // Kurulum devam ederken iptal edilir (nesil artar)
      fcmService.cancelSubscriptions();

      setupCompleter.complete();
      await setupFuture;

      expect(fcmService.isInitialized, isFalse);
    });

    test('kurulum sürerken unsubscribeAndDeleteToken çağrılırsa önce kurulumu bekler, sonra çıkar', () async {
      final mockRepo = MockSolarRepository();
      final setupCompleter = Completer<void>();
      bool setupCompleted = false;
      bool unsubCalled = false;
      bool tokenDeleted = false;
      bool tokenRemoved = false;

      final fcmService = FcmService(
        repository: mockRepo,
        setupHandler: () async {
          await setupCompleter.future;
          setupCompleted = true;
        },
        topicUnsubscriber: (topic) async {
          expect(setupCompleted, isTrue);
          unsubCalled = true;
        },
        tokenRemover: () async {
          expect(setupCompleted, isTrue);
          // Firestore'daki token, cihazdaki token silinmeden önce kaldırılmalı
          expect(tokenDeleted, isFalse);
          tokenRemoved = true;
        },
        tokenDeleter: () async {
          expect(setupCompleted, isTrue);
          tokenDeleted = true;
        },
      );

      final setupFuture = fcmService.setupFCM();
      final unsubFuture = fcmService.unsubscribeAndDeleteToken();

      expect(unsubCalled, isFalse);
      expect(tokenDeleted, isFalse);

      setupCompleter.complete();
      await Future.wait([setupFuture, unsubFuture]);

      expect(setupCompleted, isTrue);
      expect(unsubCalled, isTrue);
      expect(tokenRemoved, isTrue);
      expect(tokenDeleted, isTrue);
    });

    testWidgets('İnternet yokken hiç tamamlanmayan adımlar çıkışı en fazla 7 saniye bekletir', (tester) async {
      Future<void> asla() => Completer<void>().future;
      final fcmService = FcmService(
        repository: MockSolarRepository(),
        setupHandler: asla,
        tokenRemover: asla,
        topicUnsubscriber: (_) => asla(),
        tokenDeleter: asla,
      );
      unawaited(fcmService.setupFCM());
      bool done = false;
      unawaited(fcmService.unsubscribeAndDeleteToken().then((_) => done = true));

      await tester.pump(const Duration(seconds: 3));
      expect(done, isFalse);
      for (int i = 0; i < 4; i++) {
        await tester.pump(const Duration(seconds: 1));
      }
      expect(done, isTrue);
    });

    test('Firestore token silme hatası çıkışı engellemez', () async {
      bool tokenDeleted = false;
      final fcmService = FcmService(
        repository: MockSolarRepository(),
        setupHandler: () async {},
        tokenRemover: () async => throw Exception('izin hatası'),
        topicUnsubscriber: (_) async {},
        tokenDeleter: () async => tokenDeleted = true,
      );
      await fcmService.unsubscribeAndDeleteToken();
      expect(tokenDeleted, isTrue);
    });

    test('bildirime tıklanınca okundu işareti bildirimin kendi paneline yapılır', () {
      final mockRepo = MockSolarRepository();
      final fcmService = FcmService(repository: mockRepo, setupHandler: () async {});
      fcmService.handleNotificationTap({'docId': 'b1', 'panelId': 'panel_7'});
      expect(mockRepo.readDocIds, ['b1']);
      expect(mockRepo.readPanelIds, ['panel_7']);
    });

    test('kurulum hata fırlatsa bile unsubscribeAndDeleteToken hatayı yutar ve çıkışı tamamlar', () async {
      final mockRepo = MockSolarRepository();
      final setupCompleter = Completer<void>();
      bool unsubCalled = false;

      final fcmService = FcmService(
        repository: mockRepo,
        setupHandler: () async {
          await setupCompleter.future;
          throw Exception('Ağ hatası');
        },
        topicUnsubscriber: (topic) async {
          unsubCalled = true;
        },
        tokenRemover: () async {},
        tokenDeleter: () async {},
      );

      final setupFuture = fcmService.setupFCM();
      final unsubFuture = fcmService.unsubscribeAndDeleteToken();

      setupCompleter.complete();
      await Future.wait([setupFuture, unsubFuture]);

      expect(unsubCalled, isTrue);
      expect(fcmService.isInitialized, isFalse);
    });
  });

  group('NotificationService ID Üretimi Tests', () {
    test('Aynı başlık ve metinle messageId olmadan iki çağrı farklı id alır', () {
      final service = NotificationService();
      final id1 = service.nextNotificationId();
      final id2 = service.nextNotificationId();
      expect(id1, isNot(equals(id2)));
    });

    test('Aynı messageId verildiğinde her zaman aynı id döner', () {
      final service = NotificationService();
      final id1 = service.nextNotificationId(messageId: 'fcm_msg_1001');
      final id2 = service.nextNotificationId(messageId: 'fcm_msg_1001');
      expect(id1, equals(id2));
    });

    test('Farklı messageId verildiğinde farklı id üretir', () {
      final service = NotificationService();
      final id1 = service.nextNotificationId(messageId: 'fcm_msg_1');
      final id2 = service.nextNotificationId(messageId: 'fcm_msg_2');
      expect(id1, isNot(equals(id2)));
    });

    test('Tüm id değerleri >= 0 ve signed 32-bit pozitif int (<= 0x7FFFFFFF) sınırındadır', () {
      final service = NotificationService();
      for (int i = 0; i < 1000; i++) {
        final id = service.nextNotificationId();
        expect(id, greaterThanOrEqualTo(0));
        expect(id, lessThanOrEqualTo(0x7FFFFFFF));
      }

      final testIds = [
        'msg_negative_hash',
        'random_string_123',
        '!@#\$%^&*()',
        'very_long_message_id_string_with_lots_of_characters_to_test_hash_boundary',
      ];
      for (final msgId in testIds) {
        final id = service.nextNotificationId(messageId: msgId);
        expect(id, greaterThanOrEqualTo(0));
        expect(id, lessThanOrEqualTo(0x7FFFFFFF));
      }
    });

    test('İki ayrı oturum (iki örnek) enjekte edilen saat/tohum ile farklı başlangıç id\'si üretir', () {
      final session1 = NotificationService.custom(
        clock: () => DateTime(2026, 1, 1, 10, 0, 0),
      );
      final session2 = NotificationService.custom(
        clock: () => DateTime(2026, 1, 1, 10, 0, 5),
      );

      final id1 = session1.nextNotificationId();
      final id2 = session2.nextNotificationId();

      expect(id1, isNot(equals(id2)));
      expect(id1, greaterThanOrEqualTo(0));
      expect(id1, lessThanOrEqualTo(0x7FFFFFFF));
      expect(id2, greaterThanOrEqualTo(0));
      expect(id2, lessThanOrEqualTo(0x7FFFFFFF));
    });

    test('İki ayrı oturum doğrudan tohum (seed) ile farklı başlangıç id\'si üretir', () {
      final session1 = NotificationService.custom(seed: 100);
      final session2 = NotificationService.custom(seed: 500);

      final id1 = session1.nextNotificationId();
      final id2 = session2.nextNotificationId();

      expect(id1, equals(101));
      expect(id2, equals(501));
      expect(id1, isNot(equals(id2)));
      expect(id1, greaterThanOrEqualTo(0));
      expect(id1, lessThanOrEqualTo(0x7FFFFFFF));
      expect(id2, greaterThanOrEqualTo(0));
      expect(id2, lessThanOrEqualTo(0x7FFFFFFF));
    });
  });
}
