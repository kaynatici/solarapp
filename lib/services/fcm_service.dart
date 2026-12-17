import 'dart:async';
import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/widgets.dart';
import 'package:solar_app/services/notification_service.dart';
import 'package:solar_app/services/solar_repository.dart';

/// FCM foreground mesajlarında mükerrer bildirimleri engellemek için
/// son görülen [maxCapacity] adet messageId'yi tutan yardımcı sınıf.
class NotificationDeduplicator {
  final int maxCapacity;
  final Set<String> _processedIds = <String>{};

  NotificationDeduplicator({this.maxCapacity = 100});

  /// Mesaj ID'si null veya boşsa her zaman işlenir (`true`).
  /// Daha önce işlendiyse `false` döner.
  /// İlk defa görülüyorsa havuza eklenir ve `true` döner.
  /// Havuz boyutu [maxCapacity] değerini aşarsa en eski ID çıkarılır.
  bool shouldProcess(String? messageId) {
    if (messageId == null || messageId.isEmpty) {
      return true;
    }
    if (_processedIds.contains(messageId)) {
      return false;
    }
    _processedIds.add(messageId);
    if (_processedIds.length > maxCapacity) {
      _processedIds.remove(_processedIds.first);
    }
    return true;
  }

  void clear() {
    _processedIds.clear();
  }

  int get count => _processedIds.length;
}

/// Bildirim tıklandığında sayfa henüz bağlanmamışsa bekleyen yönlendirme modeli.
class PendingNavigation {
  final int page;
  final String? panelId;

  const PendingNavigation({required this.page, this.panelId});

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PendingNavigation &&
          page == other.page &&
          panelId == other.panelId;

  @override
  int get hashCode => Object.hash(page, panelId);
}

/// Firebase Cloud Messaging (FCM) ve yerel bildirim iş mantığını yöneten saf servis sınıfı.
/// UI bağımlılığı (BuildContext, setState, ScaffoldMessenger vb.) içermez.
class FcmService {
  final SolarRepository repository;
  void Function(int page)? _onNavigate;
  PendingNavigation? _pendingNavigation;
  final NotificationDeduplicator deduplicator;
  final NotificationService _notificationService;
  final Future<void> Function()? _setupHandler;
  final Future<void> Function(String topic)? _topicUnsubscriber;
  final Future<void> Function()? _tokenDeleter;
  final Future<void> Function()? _tokenRemover;

  /// Eski sürümlerin abone olduğu ortak topic. Bu topic'e gönderilen her uyarı
  /// tüm kullanıcılara gidiyordu; artık bildirimler panel üyelerinin cihaz
  /// token'larına doğrudan gönderilir ve bu abonelik temizlenir.
  static const String legacyTopic = 'solar_alerts';

  int _generation = 0;
  bool _isInitialized = false;
  Future<void>? _ongoingSetup;

  bool get isInitialized => _isInitialized;
  PendingNavigation? get pendingNavigation => _pendingNavigation;
  void Function(int page)? get onNavigate => _onNavigate;

  StreamSubscription<String?>? _selectNotificationSubscription;
  StreamSubscription<RemoteMessage>? _onMessageSubscription;
  StreamSubscription<RemoteMessage>? _onMessageOpenedAppSubscription;
  StreamSubscription<String>? _onTokenRefreshSubscription;

  FcmService({
    required this.repository,
    void Function(int page)? onNavigate,
    NotificationDeduplicator? deduplicator,
    NotificationService? notificationService,
    Future<void> Function()? setupHandler,
    Future<void> Function(String topic)? topicUnsubscriber,
    Future<void> Function()? tokenDeleter,
    Future<void> Function()? tokenRemover,
  })  : _onNavigate = onNavigate,
        deduplicator = deduplicator ?? NotificationDeduplicator(),
        _notificationService = notificationService ?? NotificationService(),
        _setupHandler = setupHandler,
        _topicUnsubscriber = topicUnsubscriber,
        _tokenDeleter = tokenDeleter,
        _tokenRemover = tokenRemover;

  /// Sayfa widget'ı (`SolarDashboardPage`) başlatıldığında yönlendirme callback'ini bağlar.
  /// Varsa bekleyen yönlendirmeyi tek seferlik tüketir. initState sırasında widget ağacı
  /// inşa halindeyken setState çağrılmaması için kareden sonra (post-frame) çalıştırır.
  void attachNavigation(void Function(int page) callback) {
    _onNavigate = callback;
    if (_pendingNavigation != null) {
      final pending = _pendingNavigation!;
      _pendingNavigation = null;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_onNavigate == callback) {
          callback(pending.page);
        }
      });
      WidgetsBinding.instance.scheduleFrame();
    }
  }

  /// Sayfa dispose olduğunda ölü state'e callback gitmemesi için çözülür.
  /// [callback] verilmişse YALNIZCA aktif callback onunla eşleştiğinde çözülür;
  /// böylece yeni sayfanın initState'inde bağlanan callback eski sayfanın
  /// dispose'undaki detach çağrısıyla kazara silinmez.
  void detachNavigation([void Function(int page)? callback]) {
    if (callback == null || _onNavigate == callback) {
      _onNavigate = null;
    }
  }

  /// Bildirim kategorisine göre yönlendirilecek sekme/sayfa indeksini belirler:
  /// - 0: Anlık Sayfa
  /// - 4: Ayarlar Sayfası
  /// - Bilinmeyen / boş kategori durumunda varsayılan 0 (Anlık) döner.
  static int pageForNotificationCategory(String? rawKategori) {
    final String kategori = (rawKategori ?? '').trim().toLowerCase();

    if (kategori == 'guc_kaybi' ||
        kategori == 'guc_dususu' ||
        kategori == 'firebase_gecikmesi' ||
        kategori == 'firebase' ||
        kategori == 'panel_kritik' ||
        kategori == 'panel_uyari' ||
        kategori == 'gerilim_dusuk' ||
        kategori == 'gerilim_yuksek' ||
        kategori == 'uretim_durdu' ||
        kategori == 'kus_pisleme' ||
        kategori == 'toz_pisleme') {
      return 0; // Anlık Sayfa
    } else if (kategori == 'baglanti' || kategori == 'baglanti_kesintisi') {
      return 4; // Ayarlar Sayfası
    }
    return 0; // Varsayılan: Anlık (0)
  }

  static int pageForNotificationData(Map<String, dynamic> data) {
    final String kategori = (data['kategori'] ?? data['rule'] ?? '').toString();
    return pageForNotificationCategory(kategori);
  }

  /// FCM kurulumunu ve dinleyicilerini başlatır.
  /// Başarısızlık durumunda (getToken, izin hatası vb.) başlatma bayrağı false kalır ve tekrar denenebilir.
  /// Eşzamanlı çağrılarda kurulum yalnızca bir kez yürütülür.
  Future<void> setupFCM() {
    if (kIsWeb) return Future.value();
    if (_isInitialized) return Future.value();
    if (_ongoingSetup != null) return _ongoingSetup!;

    _ongoingSetup = _performSetupFCM();
    return _ongoingSetup!;
  }

  Future<void> _performSetupFCM() async {
    _cancelListeners();
    final int setupGeneration = _generation;

    try {
      if (_setupHandler != null) {
        await _setupHandler();
      } else {
        // NotificationService Singleton başlatılması
        await _notificationService.init();

        // Yerel bildirim (Local Notification) tıklama dinleyicisi
        _selectNotificationSubscription =
            NotificationService.selectNotificationStream.stream.listen((String? payload) {
          if (payload != null && payload.isNotEmpty) {
            try {
              final Map<String, dynamic> data = jsonDecode(payload);
              handleNotificationTap(data);
            } catch (e) {
              debugPrint("Lokal bildirim payload ayrıştırma hatası: $e");
            }
          }
        });

        // Foreground mesaj dinleyicisi (Uygulama açıkken)
        _onMessageSubscription = FirebaseMessaging.onMessage.listen((RemoteMessage message) {
          // Aynı bildirimin mükerrer gösterilmesini önleme kontrolü
          final String? messageId = message.messageId;
          if (!deduplicator.shouldProcess(messageId)) {
            debugPrint("Mükerrer foreground bildirim engellendi: $messageId");
            return;
          }

          String title = 'Bildirim';
          String body = '';

          if (message.notification != null) {
            title = message.notification!.title ?? 'Bildirim';
            body = message.notification!.body ?? '';
          } else if (message.data.isNotEmpty) {
            // Data-only mesaj ise
            title = message.data['title'] ?? 'Bildirim';
            body = message.data['body'] ?? '';
          }

          // Yerel bildirimi göster
          _notificationService.showNotification(
            messageId: messageId,
            title: title,
            body: body,
            payload: jsonEncode(message.data),
          );
        });

        // Terminated State (Uygulama kapalıyken bildirime tıklanarak açıldığında)
        RemoteMessage? initialMessage = await FirebaseMessaging.instance.getInitialMessage();
        if (initialMessage != null) {
          debugPrint("Uygulama kapalıyken bildirime tıklanarak açıldı: ${initialMessage.data}");
          handleNotificationTap(initialMessage.data);
        }

        // Background State (Uygulama arka plandayken bildirime tıklanarak açıldığında)
        _onMessageOpenedAppSubscription =
            FirebaseMessaging.onMessageOpenedApp.listen((RemoteMessage message) {
          debugPrint("Uygulama arka plandayken bildirime tıklanarak açıldı: ${message.data}");
          handleNotificationTap(message.data);
        });

        // FCM Token al ve Firestore'a kaydet (giriş yapmış kullanıcı UID'si ile)
        String? token = await FirebaseMessaging.instance.getToken();
        if (token != null) {
          await saveTokenToFirestore(token);
        }

        // Token yenilendiğinde dinle
        _onTokenRefreshSubscription =
            FirebaseMessaging.instance.onTokenRefresh.listen((newToken) async {
          await saveTokenToFirestore(newToken);
        });
      }

      // Eski ortak topic aboneliğini temizle (web'de topic API'si yoktur).
      if (_setupHandler == null && !kIsWeb) {
        try {
          await FirebaseMessaging.instance.unsubscribeFromTopic(legacyTopic);
        } catch (e) {
          debugPrint("Eski topic aboneliği temizlenemedi (yutuldu): $e");
        }
      }

      // _isInitialized = true'dan önce nesil kontrolü
      if (_generation != setupGeneration) {
        _cancelListeners();
        _isInitialized = false;
        return;
      }

      _isInitialized = true;
    } catch (e) {
      _isInitialized = false;
      _cancelListeners();
      debugPrint("FCM başlatma hatası: $e");
    } finally {
      _ongoingSetup = null;
    }
  }

  /// Bildirime tıklandığında ilgili sayfaya yönlendirir ve bildirimi okundu olarak işaretler.
  void handleNotificationTap(Map<String, dynamic> data) {
    final int hedefSayfa = pageForNotificationData(data);
    final String? panelId = data['panelId']?.toString();
    if (_onNavigate != null) {
      _onNavigate!(hedefSayfa);
    } else {
      _pendingNavigation = PendingNavigation(page: hedefSayfa, panelId: panelId);
    }

    // Bildirimi Firestore'da okundu: true olarak güncelle
    final String? docId = data['docId'] ?? data['id'];
    if (docId != null && docId.isNotEmpty) {
      repository.markNotificationAsRead(docId, panelId: panelId);
    }
  }

  /// Kullanıcı oturumu açıksa FCM token'ı Firestore'a kaydeder.
  Future<void> saveTokenToFirestore(String token) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      debugPrint("Kullanıcı oturumu olmadığı için FCM Token kaydedilemedi.");
      return;
    }
    try {
      await repository.saveFcmToken(
        user.uid,
        user.email ?? '',
        token,
      );
      debugPrint("FCM Token Firestore'a başarıyla kaydedildi (${user.uid}).");
    } catch (e) {
      debugPrint("FCM Token Firestore kaydetme hatası: $e");
    }
  }

  /// Dinleyicileri iptal eden özel metod; _isInitialized bayrağına dokunmaz.
  void _cancelListeners() {
    _selectNotificationSubscription?.cancel();
    _selectNotificationSubscription = null;
    _onMessageSubscription?.cancel();
    _onMessageSubscription = null;
    _onMessageOpenedAppSubscription?.cancel();
    _onMessageOpenedAppSubscription = null;
    _onTokenRefreshSubscription?.cancel();
    _onTokenRefreshSubscription = null;
  }

  /// Tüm FCM ve bildirim aboneliklerini iptal eder, iptal neslini artırır ve başlatma durumunu sıfırlar.
  void cancelSubscriptions() {
    _generation++;
    _cancelListeners();
    _isInitialized = false;
  }

  /// Bu cihazın token'ını kullanıcının Firestore belgesinden siler; böylece
  /// çıkış yapılan cihaza artık bildirim gönderilmez.
  Future<void> _removeTokenFromFirestore() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;
    final token = await FirebaseMessaging.instance.getToken();
    if (token == null) return;
    await repository.removeFcmToken(user.uid, token);
  }

  /// Çıkışta her adım en fazla bu kadar beklenir; bir adım zaman aşımına
  /// uğrarsa bağlantı yok sayılır ve kalanlar [logoutOfflineStepTimeout] bekler.
  static const Duration logoutStepTimeout = Duration(seconds: 4);
  static const Duration logoutOfflineStepTimeout = Duration(seconds: 1);

  /// Çıkış sırasında varsa devam eden FCM kurulumunu bekler, ardından token'ı
  /// Firestore'dan ve cihazdan siler, eski topic aboneliğinden çıkar.
  ///
  /// Firestore yazmaları internet yokken tamamlanmaz; bu yüzden adımlar süreyle
  /// sınırlıdır ve hiçbir hata çıkışı engellemez.
  Future<void> unsubscribeAndDeleteToken() async {
    var limit = logoutStepTimeout;
    Future<void> step(String name, Future<void> Function() action) async {
      try {
        await action().timeout(limit);
      } on TimeoutException {
        limit = logoutOfflineStepTimeout;
        debugPrint('Çıkış adımı zaman aşımına uğradı: $name');
      } catch (e) {
        debugPrint('Çıkış adımı başarısız (yutuldu): $name: $e');
      }
    }

    final setup = _ongoingSetup;
    if (setup != null) await step('FCM kurulumu', () => setup);
    // Token Firestore'dan, cihazdaki token silinmeden ÖNCE kaldırılmalıdır.
    await step('Firestore token silme', _tokenRemover ?? _removeTokenFromFirestore);
    if (kIsWeb) return;
    await step(
      'topic aboneliği',
      () => (_topicUnsubscriber ?? FirebaseMessaging.instance.unsubscribeFromTopic)(legacyTopic),
    );
    await step('cihaz token silme', () => (_tokenDeleter ?? FirebaseMessaging.instance.deleteToken)());
  }
}
