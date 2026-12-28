import Flutter
import UIKit

/// The iPhone counterpart of ScarabClipboard.kt, for the two things Scarab
/// asks of the phone's clipboard (lib/core/security/scarab_clipboard.dart):
/// a mark that changes with every copy by any app (UIPasteboard
/// changeCount), and the recovery code, the one thing Scarab puts there.
/// The code is kept on this phone only (localOnly, so not to other Apple
/// devices) and the phone drops it after 60 seconds (expirationDate).
/// Not yet built or run on an iPhone (see KeyVault.swift).
final class ScarabClipboard {
  static let channel = "scarab/clipboard"

  /// How long the recovery code stays on the clipboard.
  static let clearAfter: TimeInterval = 60

  /// The changeCount just after the recovery code went there, or nil.
  private var ours: Int?

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let board = UIPasteboard.general
    switch call.method {
    case "systemMark":
      result(board.changeCount)
    case "copySensitive":
      guard let text = call.arguments as? String else {
        result(FlutterError(code: "bad-argument", message: nil, details: nil))
        return
      }
      board.setItems(
        [["public.utf8-plain-text": text]],
        options: [
          .localOnly: true,
          .expirationDate: Date().addingTimeInterval(Self.clearAfter),
        ]
      )
      ours = board.changeCount
      result(nil)
    case "clearIfOurs":
      if let ours, board.changeCount == ours {
        board.items = []
      }
      ours = nil
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }
}
