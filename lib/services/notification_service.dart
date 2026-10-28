import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

class NotificationService {
  // Singleton pattern
  static final NotificationService _instance = NotificationService._internal();
  factory NotificationService() => _instance;
  NotificationService._internal();

  final FlutterLocalNotificationsPlugin _localNotifications = FlutterLocalNotificationsPlugin();

  static final StreamController<String?> selectNotificationStream = StreamController<String?>.broadcast();

  static const String _channelId = 'solar_channel';
  static const String _channelName = 'Solar Sistem Bildirimleri';
  static const String _channelDesc = 'Solar takip sistemi bildirimleri';

  int _counter = 0;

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
