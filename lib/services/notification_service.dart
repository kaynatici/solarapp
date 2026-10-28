import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

class NotificationService {
  // Singleton pattern
  static final NotificationService _instance = NotificationService._internal();

  /// Varsayılan singleton örneğe erişim. seed veya clock verilirse yeni oturum üretir.
  factory NotificationService({int? seed, DateTime Function()? clock}) {
    if (seed != null || clock != null) {
      return NotificationService._internal(seed: seed, clock: clock);
    }
    return _instance;
  }

  /// Bağımsız oturum/test için enjekte edilebilir tohum veya saat alan yapıcı.
  NotificationService.custom({int? seed, DateTime Function()? clock})
      : _counter = (seed ?? (clock != null ? clock().millisecondsSinceEpoch : DateTime.now().millisecondsSinceEpoch)) & 0x7FFFFFFF;

  NotificationService._internal({int? seed, DateTime Function()? clock})
      : _counter = (seed ?? (clock != null ? clock().millisecondsSinceEpoch : DateTime.now().millisecondsSinceEpoch)) & 0x7FFFFFFF;

  final FlutterLocalNotificationsPlugin _localNotifications = FlutterLocalNotificationsPlugin();

  static final StreamController<String?> selectNotificationStream = StreamController<String?>.broadcast();

  static const String _channelId = 'solar_channel';
  static const String _channelName = 'Solar Sistem Bildirimleri';
  static const String _channelDesc = 'Solar takip sistemi bildirimleri';

  int _counter;

  /// Android int32 sınırlarında (& 0x7FFFFFFF) 31-bit pozitif bildirim kimliği üretir.
  int nextNotificationId({String? messageId}) {
    if (messageId != null && messageId.isNotEmpty) {
      return messageId.hashCode & 0x7FFFFFFF;
    }
    _counter = (_counter + 1) & 0x7FFFFFFF;
    return _counter;
  }

  Future<void> init() async {
    if (kIsWeb) return;

    // Android Initialization Settings
    const AndroidInitializationSettings initializationSettingsAndroid =
        AndroidInitializationSettings('@mipmap/ic_launcher');

    // iOS/Darwin Initialization Settings
    const DarwinInitializationSettings initializationSettingsDarwin =
        DarwinInitializationSettings(
      requestAlertPermission: false,
      requestBadgePermission: false,
      requestSoundPermission: false,
    );

    const InitializationSettings initializationSettings = InitializationSettings(
      android: initializationSettingsAndroid,
      iOS: initializationSettingsDarwin,
    );

    // Initialize Local Notifications
    await _localNotifications.initialize(
      initializationSettings,
      onDidReceiveNotificationResponse: (NotificationResponse details) {
        debugPrint("Bildirim tıklandı, payload: ${details.payload}");
        selectNotificationStream.add(details.payload);
      },
    );

    // Android Yüksek Öncelikli Bildirim Kanalı Oluşturma
    const AndroidNotificationChannel channel = AndroidNotificationChannel(
      _channelId,
      _channelName,
      description: _channelDesc,
      importance: Importance.max,
      playSound: true,
      enableVibration: true,
    );

    await _localNotifications
        .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()
        ?.createNotificationChannel(channel);
  }

  Future<void> showNotification({
    int? id,
    String? messageId,
    required String title,
    required String body,
    String? payload,
  }) async {
    if (kIsWeb) return;

    final int notificationId = id ?? nextNotificationId(messageId: messageId);

    const AndroidNotificationDetails androidDetails = AndroidNotificationDetails(
      _channelId,
      _channelName,
      channelDescription: _channelDesc,
      importance: Importance.max,
      priority: Priority.high,
      ticker: 'ticker',
      playSound: true,
    );

    const DarwinNotificationDetails iosDetails = DarwinNotificationDetails(
      presentAlert: true,
      presentBadge: true,
      presentSound: true,
    );

    const NotificationDetails platformDetails = NotificationDetails(
      android: androidDetails,
      iOS: iosDetails,
    );

    await _localNotifications.show(
      notificationId,
      title,
      body,
      platformDetails,
      payload: payload,
    );
  }
}
