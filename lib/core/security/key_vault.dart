import 'dart:typed_data';

/// The phone's own protected storage for small secrets, sealed by keys in
/// the phone's security hardware that never leave it.
///
/// Scarab keeps each account's copy of the store key here, already locked
/// under the account's PIN ([PinWrap]), twice:
///
/// - under [VaultGate.unlockedPhone], for the everyday sign-in: the
///   hardware key asks nothing but works only while the phone is unlocked,
///   so the PIN is the one thing asked. A copied file cannot be guessed
///   off the phone, as only this phone's hardware opens it.
/// - under [VaultGate.screenLock], for the biggest actions: reading it needs
///   the phone's screen lock as well as the PIN.
///
/// Grey, 2026-12-17: "It should ONLY require double locks for the biggest,
/// most important things, if it requires it every single time to login,
/// that's not a usable design." One PIN opening a key held in hardware is
/// a multi-factor cryptographic authenticator (NIST SP 800-63B-4 §3.1.7.1,
/// read 2026-12-19); the PIN is its activation secret, entered separately
/// from unlocking the phone, with at most 10 tries (§3.2.10). Which actions
/// ask for both: SessionController.stepUpActions.
///
/// A second hardware key opens only after a strong (Android Class 3)
/// fingerprint or face match, never the screen lock: it holds the copy of
/// the store key a person who turned on fingerprint or face signs in with
/// ([VaultGate.biometric]). Grey, 2026-11-29: "its standard to allow
/// biometrics, and we could allow an organization to turn it off". The
/// phone keeps the fingerprint or face; the app never receives it.
abstract interface class KeyVault {
  /// Whether this phone can hold the vault: a screen lock is set and the
  /// key lives in security hardware.
  Future<VaultStatus> status();

  /// Stores [secret] under [name], encrypted by the hardware key for
  /// [gate]. Under [VaultGate.unlockedPhone] it asks nothing. Under the
  /// screen lock it asks nothing: the secret is sealed
  /// with the public half of a key pair and only the private half, behind
  /// the screen lock, opens it (Grey, 2026-12-16: first setup should not
  /// ask twice). Under [VaultGate.biometric] it asks for the fingerprint or
  /// face, as that key is symmetric.
  Future<void> put(
    String name,
    Uint8List secret, {
    VaultGate gate = VaultGate.screenLock,
  });

  /// The secret stored under [name], or null when there is none. Under
  /// [VaultGate.screenLock] asks the person to confirm the phone's screen
  /// lock; under [VaultGate.unlockedPhone] asks nothing. Not for
  /// [VaultGate.biometric]: that is [getBiometric]. [verify]: the prompt is
  /// the check before one of the biggest actions, not a sign-in, and is
  /// titled so.
  Future<Uint8List?> get(
    String name, {
    VaultGate gate = VaultGate.screenLock,
    bool verify = false,
  });

  /// The secret stored under [name] behind the fingerprint-or-face key, or
  /// null when there is none. The phone's prompt allows [allowedFailures]
  /// unmatched fingerprints or faces, then stops with
  /// [VaultBiometricLockedOut]. [onUnmatched] runs for each one as it
  /// happens, so each is counted on disk while the prompt is still up: a
  /// prompt that ends any other way, or an app that is killed, loses none
  /// (review of 68f5104, 2026-11-29).
  Future<Uint8List?> getBiometric(
    String name, {
    required int allowedFailures,
    required Future<void> Function() onUnmatched,
  });

  /// Removes [name]. Needs no confirmation: removing only loses access.
  Future<void> remove(String name);

  /// Makes the hardware keys that [put] would otherwise make on its first
  /// call, and asks nothing. Run when a new phone shows first setup, so the
  /// keys are made while the person types their name and PIN. On the Pixel 7
  /// the screen-lock key pair took 2.0 s in StrongBox during Grey's first
  /// setup (2026-12-26 log), all of it after the second PIN until this. Keys
  /// already made are left alone. Best effort: a failure here is not
  /// reported, as [put] makes the keys again and reports its own failure.
  Future<void> prepare();
}

/// What confirms a use of the vault's hardware key.
enum VaultGate {
  /// The phone's own PIN, pattern or password.
  screenLock,

  /// Nothing is asked: the key works while the phone is unlocked, and is
  /// lost with the phone's screen lock as the [screenLock] key is.
  unlockedPhone,

  /// A strong (Class 3) fingerprint or face match only.
  biometric,
}

/// Whether the phone can confirm with a strong fingerprint or face.
enum BiometricAvailability {
  /// A Class 3 sensor with a fingerprint or face enrolled.
  available,

  /// A Class 3 sensor, but nothing enrolled in the phone's settings.
  notEnrolled,

  /// No Class 3 sensor, or none the app may use.
  none,
}

/// What the phone offers the vault.
class VaultStatus {
  const VaultStatus({
    required this.screenLockSet,
    required this.securityLevel,
    this.platform = '',
    this.biometric = BiometricAvailability.none,
  });

  /// Whether fingerprint or face can open the vault's biometric key.
  final BiometricAvailability biometric;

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

/// The person dismissed the phone's prompt.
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

/// The fingerprints or faces enrolled on the phone changed (one added, or
/// all removed), so Android invalidated the biometric key
/// (KeyGenParameterSpec.Builder.setInvalidatedByBiometricEnrollment). Only
/// the fingerprint-or-face copy of the store key is lost; the PIN or
/// password still opens it.
class VaultBiometricChanged implements Exception {
  const VaultBiometricChanged();

  @override
  String toString() => 'The fingerprints or faces on this phone changed.';
}

/// Too many fingerprints or faces were not matched: the tries the app
/// allowed this prompt, or the phone's own lockout.
class VaultBiometricLockedOut implements Exception {
  const VaultBiometricLockedOut();

  @override
  String toString() => 'Too many fingerprint or face tries.';
}

/// The vault failed for a reason other than the ones above.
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
  Future<void> put(
    String name,
    Uint8List secret, {
    VaultGate gate = VaultGate.screenLock,
  }) => throw const VaultFailure('No key vault on this platform');

  @override
  Future<Uint8List?> get(
    String name, {
    VaultGate gate = VaultGate.screenLock,
    bool verify = false,
  }) => throw const VaultFailure('No key vault on this platform');

  @override
  Future<Uint8List?> getBiometric(
    String name, {
    required int allowedFailures,
    required Future<void> Function() onUnmatched,
  }) => throw const VaultFailure('No key vault on this platform');

  @override
  Future<void> remove(String name) async {}

  @override
  Future<void> prepare() async {}
}
