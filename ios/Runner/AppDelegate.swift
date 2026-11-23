import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "PlumeLinks") {
      PlumeLinks.shared.attach(messenger: registrar.messenger())
    }
  }
}

/// Passes plumegps:// links to Dart over the "plume/links" channel
/// (see lib/services/deep_links.dart).
final class PlumeLinks {
  static let shared = PlumeLinks()
  private var channel: FlutterMethodChannel?
  private var initialLink: String?

  func attach(messenger: FlutterBinaryMessenger) {
    let c = FlutterMethodChannel(name: "plume/links", binaryMessenger: messenger)
    c.setMethodCallHandler { [weak self] call, result in
      if call.method == "initialLink" {
        result(self?.initialLink)
        self?.initialLink = nil
      } else {
        result(FlutterMethodNotImplemented)
      }
    }
    channel = c
  }

  func open(_ url: URL) {
    if let c = channel {
      c.invokeMethod("onLink", arguments: url.absoluteString)
    } else {
      initialLink = url.absoluteString
    }
  }
}
