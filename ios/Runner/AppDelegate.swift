import Flutter
import UIKit
import UserNotifications
import FirebaseMessaging
import flutter_local_notifications

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate, MessagingDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    // flutter_local_notifications: arka planda bildirim göstermek için gerekli
    FlutterLocalNotificationsPlugin.setPluginRegistrantCallback { registry in
      GeneratedPluginRegistrant.register(with: registry)
    }

    // Ön plandayken gelen bildirimleri yönetmek için delegate ataması
    if #available(iOS 10.0, *) {
      UNUserNotificationCenter.current().delegate = self
    }

    // APNs (Apple Push Notification service) kaydını başlatır
    application.registerForRemoteNotifications()

    // Firebase Messaging delegesini bağlar (manuel APNs eşleştirmesi için)
    Messaging.messaging().delegate = self

    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
  }

  // APNs token alındığında Firebase'e ilet (FirebaseAppDelegateProxyEnabled = false olduğu için zorunlu)
  override func application(
    _ application: UIApplication,
    didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data
  ) {
    Messaging.messaging().apnsToken = deviceToken
    super.application(application, didRegisterForRemoteNotificationsWithDeviceToken: deviceToken)
  }

  // Firebase Messaging Registration Token alındığında tetiklenir
  func messaging(_ messaging: Messaging, didReceiveRegistrationToken fcmToken: String?) {
    let dataDict: [String: String] = ["token": fcmToken ?? ""]
    NotificationCenter.default.post(
      name: Notification.Name("FCMToken"),
      object: nil,
      userInfo: dataDict
    )
    debugPrint("FCM Registration Token: \(fcmToken ?? "")")
  }

  // Uygulama ön plandayken gelen yerel/push bildirimleri gösterir
  override func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    willPresent notification: UNNotification,
    withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
  ) {
    FlutterLocalNotificationsPlugin.instance?.userNotificationCenter(
      center,
      willPresent: notification
    )
    completionHandler([.alert, .badge, .sound])
  }

  // Kullanıcı gelen bildirime tıkladığında tetiklenir
  override func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    didReceive response: UNNotificationResponse,
    withCompletionHandler completionHandler: @escaping () -> Void
  ) {
    FlutterLocalNotificationsPlugin.instance?.userNotificationCenter(
      center,
      didReceive: response
    )
    completionHandler()
  }
}
