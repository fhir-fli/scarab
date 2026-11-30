import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scarab/core/security/account_registry.dart';
import 'package:scarab/core/security/file_store_opener.dart';
import 'package:scarab/core/security/key_vault.dart';
import 'package:scarab/core/security/pin_rules.dart';
import 'package:scarab/core/security/pin_wrap.dart';
import 'package:scarab/core/security/session.dart';

/// The real blocklist shipped with the app.
PinRules realPinRules() => PinRules.fromAsset(
  File('assets/pin_blocklist.txt').readAsStringSync(),
  passwords: File('assets/password_blocklist.txt').readAsStringSync(),
);

/// Argon2id settings small enough that ten wrong PINs take well under a
/// second. The real settings are tested on their own in pin_wrap_test.
const fastKdf = KdfParams(memoryKib: 64, iterations: 1, parallelism: 1);

/// A good PIN: six digits, not on the blocklist.
const goodPin = '739182';

/// Another good PIN.
const otherPin = '584026';

/// A vault in memory. Can be told to report a phone without a screen lock,
/// or to act as if the person dismissed the screen-lock prompt.
class MemoryKeyVault implements KeyVault {
  MemoryKeyVault({
    VaultStatus? statusToReport,
    BiometricAvailability biometric = BiometricAvailability.available,
  }) : statusToReport =
           statusToReport ??
           VaultStatus(
             screenLockSet: true,
             securityLevel: VaultSecurityLevel.strongBox,
             biometric: biometric,
           );

  VaultStatus statusToReport;
  final Map<String, Uint8List> secrets = {};

  /// When set, the next get or put fails as the platform would.
  Exception? nextFailure;

  /// Names read and the gate each was read through, in order: each one is
  /// a screen-lock or fingerprint prompt on a phone.
  final List<(String, VaultGate)> reads = [];

  /// The gate each stored name was put under.
  final Map<String, VaultGate> gates = {};

  @override
  Future<VaultStatus> status() async => statusToReport;

  @override
  Future<void> put(
    String name,
    Uint8List secret, {
    VaultGate gate = VaultGate.screenLock,
  }) async {
    _maybeFail();
    secrets[name] = Uint8List.fromList(secret);
    gates[name] = gate;
  }

  @override
  Future<Uint8List?> get(
    String name, {
    VaultGate gate = VaultGate.screenLock,
  }) async {
    _maybeFail();
    reads.add((name, gate));
    // A phone's key opens only through the gate it was made for.
    final made = gates[name];
    if (made != null && made != gate) {
      throw VaultFailure('$name was stored under ${made.name}');
    }
    final s = secrets[name];
    return s == null ? null : Uint8List.fromList(s);
  }

  @override
  Future<void> remove(String name) async {
    secrets.remove(name);
    gates.remove(name);
  }

  void _maybeFail() {
    final f = nextFailure;
    if (f != null) {
      nextFailure = null;
      throw f;
    }
  }
}

/// A clock the test moves by hand.
class TestClock {
  TestClock([DateTime? start]) : now = start ?? DateTime.utc(2026, 11, 9, 8);

  DateTime now;

  void advance(Duration d) => now = now.add(d);
}

/// Everything a session needs, in a temporary directory deleted after the
/// test: a real encrypted store file, a real account list, the real PIN
/// rules, and a vault in memory.
class SessionRig {
  SessionRig._(this.dir, this.vault, this.clock);

  static Future<SessionRig> create({MemoryKeyVault? vault}) async {
    final dir = Directory.systemTemp.createTempSync('scarab_session_');
    addTearDown(() {
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });
    return SessionRig._(dir, vault ?? MemoryKeyVault(), TestClock());
  }

  final Directory dir;
  final MemoryKeyVault vault;
  final TestClock clock;

  File get storeFile => File('${dir.path}/scarab_data/scarab.db');
  File get accountsFile => File('${dir.path}/accounts.json');

  AccountRegistry get registry => AccountRegistry(accountsFile);

  List<Object> overrides({
    PinWrap pinWrap = const PinWrap(),
    bool biometricsAllowed = true,
  }) => [
    keyVaultProvider.overrideWithValue(vault),
    biometricsAllowedProvider.overrideWithValue(biometricsAllowed),
    accountRegistryProvider.overrideWithValue(registry),
    storeOpenerProvider.overrideWithValue(FileStoreOpener(storeFile)),
    pinRulesProvider.overrideWithValue(realPinRules()),
    pinWrapProvider.overrideWithValue(pinWrap),
    kdfParamsProvider.overrideWithValue(fastKdf),
    clockProvider.overrideWithValue(() => clock.now),
  ];

  /// A container on this rig, disposed (closing any open store) after the
  /// test.
  ProviderContainer container({
    PinWrap pinWrap = const PinWrap(),
    bool biometricsAllowed = true,
  }) {
    final c = ProviderContainer(
      overrides: overrides(
        pinWrap: pinWrap,
        biometricsAllowed: biometricsAllowed,
      ).cast(),
    );
    addTearDown(() async {
      await c.read(sessionProvider.notifier).lock();
      c.dispose();
    });
    return c;
  }
}
