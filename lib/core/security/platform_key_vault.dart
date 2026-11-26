import 'package:flutter/services.dart';
import 'package:scarab/core/security/key_vault.dart';

/// The vault on a phone, through the app's own platform code
/// (Android: `android/app/src/main/kotlin/dev/fhirfli/scarab/KeyVault.kt`;
/// iOS: `ios/Runner/KeyVault.swift`, not yet built or run).
class PlatformKeyVault implements KeyVault {
  const PlatformKeyVault();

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
    );
  }

  @override
  Future<void> put(String name, Uint8List secret) =>
      _call<void>('put', {'name': name, 'secret': secret});

  @override
  Future<Uint8List?> get(String name) =>
      _call<Uint8List>('get', {'name': name});

  @override
  Future<void> remove(String name) => _call<void>('remove', {'name': name});

  static Future<T?> _call<T>(String method, Map<String, Object> args) async {
    try {
      return await _channel.invokeMethod<T>(method, args);
    } on MissingPluginException {
      throw const VaultFailure('This platform has no key vault.');
    } on PlatformException catch (e) {
      throw switch (e.code) {
        'cancelled' => const VaultCancelled(),
        'invalidated' => const VaultKeyInvalidated(),
        _ => VaultFailure('${e.code}: ${e.message}'),
      };
    }
  }
}
