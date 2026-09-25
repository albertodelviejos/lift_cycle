import Flutter
import Foundation
import WatchConnectivity

/// Connects the Flutter workout screen with the Apple Watch app.
/// Flutter -> watch: "update" publishes the current workout as application context.
/// Watch -> Flutter: messages ("completeSet", "skipRest") arrive as "fromWatch" calls.
final class WatchBridge: NSObject, WCSessionDelegate {
  private let channel: FlutterMethodChannel

  init(messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(name: "liftcycle/watch", binaryMessenger: messenger)
    super.init()
    channel.setMethodCallHandler { [weak self] call, result in
      guard call.method == "update" else {
        result(FlutterMethodNotImplemented)
        return
      }
      self?.publish(call.arguments as? [String: Any] ?? ["active": false])
      result(nil)
    }
    if WCSession.isSupported() {
      WCSession.default.delegate = self
      WCSession.default.activate()
    }
  }

  private func publish(_ context: [String: Any]) {
    let session = WCSession.default
    guard WCSession.isSupported(), session.activationState == .activated,
          session.isPaired, session.isWatchAppInstalled else { return }
    var clean = WatchBridge.plist(context)
    clean["sentAt"] = Date().timeIntervalSince1970
    try? session.updateApplicationContext(clean)
  }

  /// Values must be property-list types; Flutter's NSNull breaks the transfer.
  static func plist(_ value: [String: Any]) -> [String: Any] {
    value.compactMapValues { item -> Any? in
      if item is NSNull { return nil }
      if let nested = item as? [String: Any] { return plist(nested) }
      return item
    }
  }

  private func forward(_ message: [String: Any]) {
    DispatchQueue.main.async { [channel] in
      channel.invokeMethod("fromWatch", arguments: message)
    }
  }

  func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {}
  func sessionDidBecomeInactive(_ session: WCSession) {}
  func sessionDidDeactivate(_ session: WCSession) { session.activate() }

  func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
    forward(message)
  }

  func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
    forward(userInfo)
  }
}
