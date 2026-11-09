import 'dart:typed_data';

/// The phone's own protected storage for small secrets: on Android a key in
/// the hardware keystore that will only work after the person proves they
/// can unlock the phone, every time it is used.
///
/// Scarab keeps one thing here per account: that account's copy of the
/// store key, already locked under the account's PIN ([PinWrap]). So
/// reading it needs both the phone's screen lock (enforced by the phone's
/// security hardware, which also limits guessing) and the PIN (checked by
/// the decryption itself). This is the pairing OWASP MASWE-0020 names under
/// "Resist Credential Guessing": "combine app-defined credentials with a
/// biometric or device-credential constraint so every attempt also requires
/// an OS-throttled factor" (mas.owasp.org/MASWE/MASVS-AUTH/MASWE-0020, read
/// 2026-11-09). Biometrics are never offered (bumblebee ARCHITECTURE §7).
abstract interface class KeyVault {
  /// Whether this phone can hold the vault: a screen lock is set and the
  /// key lives in security hardware.
  Future<VaultStatus> status();

  /// Stores [secret] under [name], encrypted by the hardware key. Asks the
  /// person to confirm the phone's screen lock.
  Future<void> put(String name, Uint8List secret);

  /// The secret stored under [name], or null when there is none. Asks the
  /// person to confirm the phone's screen lock.
  Future<Uint8List?> get(String name);

  /// Removes [name]. Needs no confirmation: removing only loses access.
  Future<void> remove(String name);
}

/// What the phone offers the vault.
class VaultStatus {
  const VaultStatus({
    required this.screenLockSet,
    required this.securityLevel,
    this.platform = '',
  });

  /// A PIN, pattern or password is set on the phone.
  final bool screenLockSet;

  /// Where the hardware key lives.
  final VaultSecurityLevel securityLevel;

  /// A short description of the platform, for the refusal message.
  final String platform;

  /// The vault can be used: a screen lock is set and the key is held in
  /// security hardware.
  bool get usable =>
      screenLockSet &&
      (securityLevel == VaultSecurityLevel.strongBox ||
          securityLevel == VaultSecurityLevel.trustedEnvironment ||
          // Only DevelopmentKeyVault reports this, and main.dart uses it in
          // debug builds only.
          securityLevel == VaultSecurityLevel.development);
}

/// Where the vault's key is held, strongest first.
enum VaultSecurityLevel {
  /// A separate secure chip (Android StrongBox).
  strongBox,

  /// The processor's isolated secure area (Android TEE).
  trustedEnvironment,

  /// Software only. Not accepted on a phone.
  software,

  /// A developer build on a desktop, with no security hardware at all.
  development,

  /// No vault on this platform.
  none,
}

/// The person dismissed the phone's screen-lock prompt.
class VaultCancelled implements Exception {
  const VaultCancelled();

  @override
  String toString() => 'The phone screen lock was not confirmed.';
}

/// The hardware key can no longer be used: the phone's screen lock was
/// removed or reset, and Android destroys such keys when that happens
/// ("irreversibly invalidated once the secure lock screen is disabled",
/// KeyGenParameterSpec.Builder.setUserAuthenticationRequired, read
/// 2026-11-09). Every account's copy of the store key is gone with it.
class VaultKeyInvalidated implements Exception {
  const VaultKeyInvalidated();

  @override
  String toString() =>
      "This phone's screen lock was removed or reset, so the key that "
      'protected the records is gone.';
}

/// The vault failed for a reason other than the two above.
class VaultFailure implements Exception {
  const VaultFailure(this.message);

  final String message;

  @override
  String toString() => 'VaultFailure: $message';
}

/// A platform with no vault: a release build anywhere scarab has no
/// platform code for one. Nothing can be stored.
class NoKeyVault implements KeyVault {
  const NoKeyVault(this.platform);

  final String platform;

  @override
  Future<VaultStatus> status() async => VaultStatus(
    screenLockSet: false,
    securityLevel: VaultSecurityLevel.none,
    platform: platform,
  );

  @override
  Future<void> put(String name, Uint8List secret) =>
      throw const VaultFailure('No key vault on this platform');

  @override
  Future<Uint8List?> get(String name) =>
      throw const VaultFailure('No key vault on this platform');

  @override
  Future<void> remove(String name) async {}
}
