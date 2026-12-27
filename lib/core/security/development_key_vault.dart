import 'dart:io';
import 'dart:typed_data';

import 'package:scarab/core/security/key_vault.dart';

/// A vault for developer builds on a desktop, which has no security
/// hardware: secrets are plain files. `main.dart` uses it only in debug
/// builds; a release build on a platform without [PlatformKeyVault]
/// refuses to store anything.
class DevelopmentKeyVault implements KeyVault {
  DevelopmentKeyVault(this.dir);

  final Directory dir;

  @override
  Future<VaultStatus> status() async => const VaultStatus(
    screenLockSet: true,
    securityLevel: VaultSecurityLevel.development,
    platform: 'development build, no security hardware',
  );

  /// No fingerprint on a desktop: biometric gates are refused.
  @override
  Future<void> put(
    String name,
    Uint8List secret, {
    VaultGate gate = VaultGate.screenLock,
  }) async {
    if (gate == VaultGate.biometric) {
      throw const VaultFailure('No fingerprint or face on this platform');
    }
    dir.createSync(recursive: true);
    File('${dir.path}/$name').writeAsBytesSync(secret, flush: true);
  }

  @override
  Future<Uint8List?> getBiometric(
    String name, {
    required int allowedFailures,
    required Future<void> Function() onUnmatched,
  }) => throw const VaultFailure('No fingerprint or face on this platform');

  @override
  Future<Uint8List?> get(
    String name, {
    VaultGate gate = VaultGate.screenLock,
    bool verify = false,
  }) async {
    final f = File('${dir.path}/$name');
    return f.existsSync() ? f.readAsBytesSync() : null;
  }

  @override
  Future<void> remove(String name) async {
    final f = File('${dir.path}/$name');
    if (f.existsSync()) f.deleteSync();
  }

  /// No hardware keys to make on a desktop.
  @override
  Future<void> prepare() async {}
}
