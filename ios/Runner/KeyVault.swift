import Flutter
import Foundation
import LocalAuthentication
import Security

/// The app's vault on iOS (Dart: lib/core/security/key_vault.dart; Android:
/// android/app/src/main/kotlin/dev/fhirfli/scarab/KeyVault.kt).
///
/// NOT YET BUILT OR RUN: written 2026-11-25 on a Linux machine, which
/// cannot compile Swift for iOS. It must be built in Xcode and tested on an
/// iPhone before any use (SCREEN-SIGN-IN.md).
///
/// One P-256 key made inside the Secure Enclave, which never leaves it.
/// Its access control is `.privateKeyUsage` with `.devicePasscode`: the
/// private key works only after the person enters the iPhone's passcode,
/// each time (Face ID and Touch ID are not offered, as on Android: bumblebee
/// ARCHITECTURE §7). It is stored `WhenPasscodeSetThisDeviceOnly`, so iOS
/// deletes it if the passcode is removed and never copies it to a backup
/// or another device. Apple: "kSecAttrAccessibleWhenPasscodeSetThisDeviceOnly
/// ... If the user removes the passcode, the item is deleted" (developer
/// documentation, to be read and quoted before release).
///
/// Secrets are sealed with ECIES to the public key
/// (`eciesEncryptionCofactorVariableIVX963SHA256AESGCM`), so sealing needs
/// no passcode; opening needs the private key, so it asks. Sealed secrets
/// are files in Application Support/vault, excluded from backup and with
/// complete file protection.
///
/// A second Secure Enclave key, for the everyday sign-in (Grey, 2026-12-17:
/// two prompts at every sign-in is "not a usable design"), has
/// `.privateKeyUsage` alone: opening asks nothing, so the Scarab PIN is the
/// one thing a sign-in asks. It is also `WhenPasscodeSetThisDeviceOnly`, so
/// removing the passcode deletes it as it deletes the first key. Gate
/// "unlockedPhone" in the Dart vault.
final class KeyVault: NSObject {
  static let channel = "scarab/key_vault"
  private static let tag = "dev.fhirfli.scarab.vault".data(using: .utf8)!
  private static let signInTag = "dev.fhirfli.scarab.signin".data(using: .utf8)!
  private static let algorithm: SecKeyAlgorithm =
    .eciesEncryptionCofactorVariableIVX963SHA256AESGCM
  private static let namePattern = try! NSRegularExpression(
    pattern: "^[A-Za-z0-9_-]{1,80}$")

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any] ?? [:]
    do {
      switch call.method {
      case "status":
        result(status())
      case "put":
        let name = try validName(args["name"])
        guard let secret = args["secret"] as? FlutterStandardTypedData else {
          throw VaultError.failure("no secret")
        }
        try put(name: name, secret: secret.data, signIn: args["gate"] as? String == "unlockedPhone")
        result(nil)
      case "get":
        let name = try validName(args["name"])
        get(name: name, signIn: args["gate"] as? String == "unlockedPhone", result: result)
      case "remove":
        let name = try validName(args["name"])
        try? FileManager.default.removeItem(at: try file(name))
        result(nil)
      case "prepare":
        // Makes both Secure Enclave keys if missing, as put would on its
        // first call; asks nothing, as no key is used.
        for (tag, signIn) in [(KeyVault.tag, false), (KeyVault.signInTag, true)] {
          if try existingKey(tag: tag) == nil {
            _ = try makeKey(tag: tag, signIn: signIn)
          }
        }
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    } catch VaultError.invalidated(let m) {
      result(FlutterError(code: "invalidated", message: m, details: nil))
    } catch {
      result(FlutterError(code: "failure", message: "\(error)", details: nil))
    }
  }

  private func status() -> [String: Any] {
    let lockSet = LAContext().canEvaluatePolicy(.deviceOwnerAuthentication, error: nil)
    let version = ProcessInfo.processInfo.operatingSystemVersion
    let platform = "iOS \(version.majorVersion).\(version.minorVersion)"
    // The Secure Enclave is "strongbox": a separate security processor,
    // as StrongBox is on Android. A simulator has none.
    #if targetEnvironment(simulator)
      let level = "software"
    #else
      let level = lockSet ? "strongbox" : "none"
    #endif
    return ["screenLockSet": lockSet, "securityLevel": level, "platform": platform]
  }

  private func put(name: String, secret: Data, signIn: Bool) throws {
    let tag = signIn ? KeyVault.signInTag : KeyVault.tag
    let key = try existingKey(tag: tag) ?? makeKey(tag: tag, signIn: signIn)
    guard let pub = SecKeyCopyPublicKey(key) else {
      throw VaultError.failure("no public key")
    }
    var error: Unmanaged<CFError>?
    guard
      let sealed = SecKeyCreateEncryptedData(
        pub, KeyVault.algorithm, secret as CFData, &error) as Data?
    else {
      throw error!.takeRetainedValue() as Error
    }
    let url = try file(name)
    let tmp = url.appendingPathExtension("tmp")
    try sealed.write(to: tmp, options: [.atomic, .completeFileProtection])
    if FileManager.default.fileExists(atPath: url.path) {
      _ = try FileManager.default.replaceItemAt(url, withItemAt: tmp)
    } else {
      try FileManager.default.moveItem(at: tmp, to: url)
    }
  }

  private func get(name: String, signIn: Bool, result: @escaping FlutterResult) {
    let url: URL
    let sealed: Data
    do {
      url = try file(name)
      guard FileManager.default.fileExists(atPath: url.path) else {
        result(nil)
        return
      }
      sealed = try Data(contentsOf: url)
    } catch {
      result(FlutterError(code: "failure", message: "\(error)", details: nil))
      return
    }
    // Something was stored but the key that sealed it is gone: iOS deletes
    // a passcode-bound key when the passcode is removed.
    let context = LAContext()
    context.localizedReason = "Enter this iPhone's passcode to open Scarab"
    guard
      let key = try? existingKey(
        tag: signIn ? KeyVault.signInTag : KeyVault.tag, context: signIn ? nil : context)
    else {
      result(FlutterError(code: "invalidated", message: "vault key missing", details: nil))
      return
    }
    // The passcode prompt is shown by the Secure Enclave operation itself;
    // run it off the main thread.
    DispatchQueue.global(qos: .userInitiated).async {
      var error: Unmanaged<CFError>?
      let plain = SecKeyCreateDecryptedData(
        key, KeyVault.algorithm, sealed as CFData, &error) as Data?
      DispatchQueue.main.async {
        if let plain {
          result(FlutterStandardTypedData(bytes: plain))
          return
        }
        let e = error?.takeRetainedValue()
        let code = e.map { CFErrorGetCode($0) } ?? 0
        if code == Int(errSecUserCanceled) || code == LAError.userCancel.rawValue
          || code == LAError.appCancel.rawValue || code == LAError.systemCancel.rawValue
        {
          result(FlutterError(code: "cancelled", message: "passcode not entered", details: nil))
        } else if code == Int(errSecDecode) || code == Int(errSecParam) {
          // Sealed by an earlier key under the same tag.
          result(FlutterError(code: "invalidated", message: "sealed by a destroyed key", details: nil))
        } else {
          result(FlutterError(code: "failure", message: "\(String(describing: e))", details: nil))
        }
      }
    }
  }

  private func existingKey(tag: Data, context: LAContext? = nil) throws -> SecKey? {
    var query: [String: Any] = [
      kSecClass as String: kSecClassKey,
      kSecAttrApplicationTag as String: tag,
      kSecAttrKeyType as String: kSecAttrKeyTypeECSECPrimeRandom,
      kSecReturnRef as String: true,
    ]
    if let context { query[kSecUseAuthenticationContext as String] = context }
    var item: CFTypeRef?
    let status = SecItemCopyMatching(query as CFDictionary, &item)
    if status == errSecItemNotFound { return nil }
    guard status == errSecSuccess, let item else {
      throw VaultError.failure("key lookup failed: \(status)")
    }
    return (item as! SecKey)
  }

  private func makeKey(tag: Data, signIn: Bool) throws -> SecKey {
    var error: Unmanaged<CFError>?
    guard
      let access = SecAccessControlCreateWithFlags(
        kCFAllocatorDefault,
        kSecAttrAccessibleWhenPasscodeSetThisDeviceOnly,
        signIn ? [.privateKeyUsage] : [.privateKeyUsage, .devicePasscode],
        &error)
    else {
      throw error!.takeRetainedValue() as Error
    }
    var attributes: [String: Any] = [
      kSecAttrKeyType as String: kSecAttrKeyTypeECSECPrimeRandom,
      kSecAttrKeySizeInBits as String: 256,
      kSecPrivateKeyAttrs as String: [
        kSecAttrIsPermanent as String: true,
        kSecAttrApplicationTag as String: tag,
        kSecAttrAccessControl as String: access,
      ],
    ]
    #if !targetEnvironment(simulator)
      attributes[kSecAttrTokenID as String] = kSecAttrTokenIDSecureEnclave
    #endif
    guard let key = SecKeyCreateRandomKey(attributes as CFDictionary, &error) else {
      throw error!.takeRetainedValue() as Error
    }
    return key
  }

  private func validName(_ value: Any?) throws -> String {
    guard let name = value as? String,
      KeyVault.namePattern.firstMatch(
        in: name, range: NSRange(name.startIndex..., in: name)) != nil
    else {
      throw VaultError.failure("bad vault name")
    }
    return name
  }

  private func file(_ name: String) throws -> URL {
    var dir = try FileManager.default.url(
      for: .applicationSupportDirectory, in: .userDomainMask,
      appropriateFor: nil, create: true
    ).appendingPathComponent("vault", isDirectory: true)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    var values = URLResourceValues()
    values.isExcludedFromBackup = true
    try dir.setResourceValues(values)
    return dir.appendingPathComponent(name)
  }
}

enum VaultError: Error {
  case failure(String)
  case invalidated(String)
}
