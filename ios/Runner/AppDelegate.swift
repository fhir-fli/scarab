import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate {
  private let vault = KeyVault()

  /// A plain view laid over the app while it is not active. Intended as the
  /// iOS counterpart of Android's FLAG_SECURE (MainActivity.kt): the app
  /// switcher's snapshot should show no record. Hypothesis until it is
  /// built and checked on an iPhone (see KeyVault.swift).
  private var cover: UIView?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    GeneratedPluginRegistrant.register(with: self)
    if let controller = window?.rootViewController as? FlutterViewController {
      FlutterMethodChannel(
        name: KeyVault.channel, binaryMessenger: controller.binaryMessenger
      ).setMethodCallHandler { [vault] call, result in
        vault.handle(call, result: result)
      }
    }
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  override func applicationWillResignActive(_ application: UIApplication) {
    if cover == nil, let window {
      let view = UIView(frame: window.bounds)
      view.backgroundColor = .systemBackground
      view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
      window.addSubview(view)
      cover = view
    }
    super.applicationWillResignActive(application)
  }

  override func applicationDidBecomeActive(_ application: UIApplication) {
    cover?.removeFromSuperview()
    cover = nil
    super.applicationDidBecomeActive(application)
  }
}
