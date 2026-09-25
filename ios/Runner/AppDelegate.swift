import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate {
  private var watchBridge: WatchBridge?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    GeneratedPluginRegistrant.register(with: self)
    let launched = super.application(application, didFinishLaunchingWithOptions: launchOptions)
    if let controller = window?.rootViewController as? FlutterViewController {
      watchBridge = WatchBridge(messenger: controller.binaryMessenger)
    }
    return launched
  }
}
