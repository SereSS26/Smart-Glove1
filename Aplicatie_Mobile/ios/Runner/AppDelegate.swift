import Flutter
import UIKit
// Pentru FlutterLocalNotificationsPlugin.setPluginRegistrantCallback (butoanele din notificări).
import flutter_local_notifications

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    // Notificările (reminderele, alertele) apar și cu aplicația deschisă, iar apăsările ajung în aplicație.
    UNUserNotificationCenter.current().delegate = self as? UNUserNotificationCenterDelegate
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    // „Am luat” / „Amână” din notificare rulează și cu aplicația închisă: pluginurile trebuie
    // înregistrate și pentru motorul din fundal.
    FlutterLocalNotificationsPlugin.setPluginRegistrantCallback { registry in
      GeneratedPluginRegistrant.register(with: registry)
    }
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
  }
}
