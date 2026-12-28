import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate {
  private let vault = KeyVault()
  private let clipboard = ScarabClipboard()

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
    keepRecordsOutOfBackups()
    if let controller = window?.rootViewController as? FlutterViewController {
      FlutterMethodChannel(
        name: KeyVault.channel, binaryMessenger: controller.binaryMessenger
      ).setMethodCallHandler { [vault] call, result in
        vault.handle(call, result: result)
      }
      FlutterMethodChannel(
        name: ScarabClipboard.channel, binaryMessenger: controller.binaryMessenger
      ).setMethodCallHandler { [clipboard] call, result in
        clipboard.handle(call, result: result)
      }
    }
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  /// Keeps Application Support/scarab_data (the records and the account
  /// list, lib/main.dart) out of iCloud and computer backups, as the vault
  /// is (KeyVault.swift): the keys never leave this phone, so a backup
  /// restored on another one would bring the account list back without
  /// them. Set on the folder, which covers the files in it: the account
  /// list is replaced by a rename on each write, which would drop a flag
  /// set on the file. Not yet built or run on an iPhone.
  private func keepRecordsOutOfBackups() {
    do {
      var dir = try FileManager.default.url(
        for: .applicationSupportDirectory, in: .userDomainMask,
        appropriateFor: nil, create: true
      ).appendingPathComponent("scarab_data", isDirectory: true)
      try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
      var values = URLResourceValues()
      values.isExcludedFromBackup = true
      try dir.setResourceValues(values)
    } catch {
      NSLog("Scarab could not keep its records out of backups: \(error)")
    }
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
