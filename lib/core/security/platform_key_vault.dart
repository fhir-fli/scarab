import 'package:flutter/services.dart';
import 'package:scarab/core/security/key_vault.dart';

/// The vault on a phone, through the app's own platform code
/// (Android: `android/app/src/main/kotlin/dev/fhirfli/scarab/KeyVault.kt`;
/// iOS: `ios/Runner/KeyVault.swift`, not yet built or run).
class PlatformKeyVault implements KeyVault {
  const PlatformKeyVault();

  /// The words of the phone's own prompt, in the reader's language. The
  /// app sets them whenever it builds (bumblebee ADR-015: no language is
  /// built into the code; the platform code falls back to English only if
  /// none came).
  static VaultPromptWords words = const VaultPromptWords();

  static const _channel = MethodChannel('scarab/key_vault');

  @override
  Future<VaultStatus> status() async {
    final s = await _call<Map<Object?, Object?>>('status', const {});
    return VaultStatus(
      screenLockSet: s?['screenLockSet'] == true,
      securityLevel: switch (s?['securityLevel']) {
        'strongbox' => VaultSecurityLevel.strongBox,
        'tee' => VaultSecurityLevel.trustedEnvironment,
        'software' => VaultSecurityLevel.software,
        _ => VaultSecurityLevel.none,
      },
      platform: s?['platform'] as String? ?? '',
      biometric: switch (s?['biometric']) {
        'available' => BiometricAvailability.available,
        'notEnrolled' => BiometricAvailability.notEnrolled,
        _ => BiometricAvailability.none,
      },
    );
  }

  @override
  Future<void> put(
    String name,
    Uint8List secret, {
    VaultGate gate = VaultGate.screenLock,
  }) => _call<void>('put', {
    'name': name,
    'secret': secret,
    'gate': gate.name,
    // Only the fingerprint-or-face store shows a prompt. Turning fingerprint
    // or face on is not a sign-in, but its prompt is held to the same five
    // (NIST SP 800-63B-4 §3.2.3, read 2026-11-29).
    if (gate == VaultGate.biometric) ...{
      'allowed': 5,
      ...words.toArgs(gate),
    },
  });

  @override
  Future<Uint8List?> get(
    String name, {
    VaultGate gate = VaultGate.screenLock,
    bool verify = false,
  }) {
    if (gate == VaultGate.biometric) {
      throw ArgumentError.value(gate, 'gate', 'use getBiometric');
    }
    return _call<Uint8List>('get', {
      'name': name,
      'gate': gate.name,
      if (gate == VaultGate.screenLock) ...words.toArgs(gate, verify: verify),
    });
  }

  /// Runs for each unmatched fingerprint or face the platform code reports
  /// ('unmatched') while a prompt is up.
  static Future<void> Function()? _onUnmatched;

  @override
  Future<Uint8List?> getBiometric(
    String name, {
    required int allowedFailures,
    required Future<void> Function() onUnmatched,
  }) async {
    // One fingerprint prompt at a time, as the phone allows one prompt
    // (KeyVault.kt confirm). A second call here would take the open
    // prompt's counter and, when refused, clear it, so the open prompt's
    // unmatched tries were no longer written (review of #72).
    if (_onUnmatched != null) throw const VaultCancelled();
    _onUnmatched = onUnmatched;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'unmatched') await _onUnmatched?.call();
      return null;
    });
    try {
      return await _call<Uint8List>('get', {
        'name': name,
        'gate': VaultGate.biometric.name,
        'allowed': allowedFailures,
        ...words.toArgs(VaultGate.biometric),
      });
    } finally {
      _onUnmatched = null;
    }
  }

  @override
  Future<void> remove(String name) => _call<void>('remove', {'name': name});

  @override
  Future<void> prepare() => _call<void>('prepare', const {});

  static Future<T?> _call<T>(String method, Map<String, Object> args) async {
    try {
      return await _channel.invokeMethod<T>(method, args);
    } on MissingPluginException {
      throw const VaultFailure('This platform has no key vault.');
    } on PlatformException catch (e) {
      throw switch (e.code) {
        'cancelled' => const VaultCancelled(),
        'biometricLockedOut' => const VaultBiometricLockedOut(),
        'biometricChanged' => const VaultBiometricChanged(),
        'invalidated' => const VaultKeyInvalidated(),
        _ => VaultFailure('${e.code}: ${e.message}'),
      };
    }
  }
}

/// What the phone's own screen-lock or fingerprint prompt says.
class VaultPromptWords {
  const VaultPromptWords({
    this.title = 'Sign in to Scarab',
    this.verifyTitle = "Verify it's you",
    this.screenLock = 'Use the code that unlocks this phone',
    this.screenLockNote = 'This is not your Scarab PIN or password.',
    this.biometric = 'Use your fingerprint or face',
    this.usePin = 'Use PIN or password',
    this.retry = 'That took too long. Please try again.',
  });

  final String title;

  /// The title of the screen-lock prompt before one of the biggest actions
  /// (Miami screens 2026-12-19: Google's own title for the same step).
  final String verifyTitle;
  final String screenLock;

  /// Under the screen-lock line: says it is the phone's own unlock. A tester
  /// typed the Scarab password here on 2026-11-30.
  final String screenLockNote;
  final String biometric;

  /// The fingerprint prompt's other button, back to the PIN or password.
  final String usePin;

  /// The second prompt's line, when the phone dropped the first try because
  /// it stayed open too long (KeyVault.kt, confirm).
  final String retry;

  Map<String, String> toArgs(VaultGate gate, {bool verify = false}) => {
    'title': verify ? verifyTitle : title,
    'subtitle': gate == VaultGate.biometric ? biometric : screenLock,
    'retry': retry,
    if (gate == VaultGate.biometric) 'cancel': usePin,
    if (gate == VaultGate.screenLock) 'description': screenLockNote,
  };
}
