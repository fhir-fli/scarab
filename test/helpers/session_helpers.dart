import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scarab/core/fhir/fhir_store.dart';
import 'package:scarab/core/security/account_registry.dart';
import 'package:scarab/core/security/file_store_opener.dart';
import 'package:scarab/core/security/key_vault.dart';
import 'package:scarab/core/security/pin_rules.dart';
import 'package:scarab/core/security/pin_wrap.dart';
import 'package:scarab/core/security/roles.dart';
import 'package:scarab/core/security/session.dart';
import 'package:scarab/core/sync/network.dart';
import 'package:scarab/features/auth/screens/person_code_screens.dart';
import 'package:scarab/shared/providers/store_provider.dart';

/// The real blocklist shipped with the app.
PinRules realPinRules() => PinRules.fromAsset(
  File('assets/pin_blocklist.txt').readAsStringSync(),
  passwords: File('assets/password_blocklist.txt').readAsStringSync(),
);

/// Argon2id settings small enough that ten wrong PINs take well under a
/// second. The real settings are tested on their own in pin_wrap_test.
const fastKdf = KdfParams(memoryKib: 64, iterations: 1, parallelism: 1);

/// A clinician who is a generalist doctor: the work most tests give.
const clinicianWork = Work(
  roles: {ScarabRole.clinician},
  occupation: Occupation.isco('2211', 'Generalist Medical Practitioners'),
);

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

  /// When set, the next put fails as the platform would; gets go on.
  Exception? nextPutFailure;

  /// When set, the next put of this name fails as the platform would.
  String? failPutOf;

  /// When set, a screen-lock get waits for it: the phone's prompt still up.
  Future<void>? screenLockPromptUp;

  /// Names read and the gate each was read through, in order: each one is
  /// a screen-lock or fingerprint prompt on a phone.
  final List<(String, VaultGate)> reads = [];

  /// The gate each stored name was put under.
  final Map<String, VaultGate> gates = {};

  /// Whether the screen-lock key pair has been made: as on Android
  /// (KeyVault.kt), by [prepare] at first setup or by the first
  /// screen-lock store. The sign-in key is refused, as "invalidated",
  /// until it has.
  bool screenLockPairMade = false;

  /// How many times [prepare] was asked.
  int prepares = 0;

  /// The tries left that each fingerprint prompt was given.
  final List<int> allowedFailures = [];

  /// Fingerprints not matched in the next fingerprint prompt, before it
  /// matches or ends as [nextFailure] says. Like the phone's prompt, it
  /// stops with [VaultBiometricLockedOut] at the tries it was allowed.
  int unmatched = 0;

  @override
  Future<VaultStatus> status() async => statusToReport;

  /// As on Android (KeyVault.kt): makes the screen-lock key pair if missing.
  @override
  Future<void> prepare() async {
    prepares++;
    screenLockPairMade = true;
  }

  @override
  Future<void> put(
    String name,
    Uint8List secret, {
    VaultGate gate = VaultGate.screenLock,
  }) async {
    _maybeFail();
    final f = nextPutFailure;
    if (f != null) {
      nextPutFailure = null;
      throw f;
    }
    if (name == failPutOf) {
      failPutOf = null;
      throw const VaultFailure('disk full');
    }
    if (gate == VaultGate.screenLock) screenLockPairMade = true;
    if (gate == VaultGate.unlockedPhone && !screenLockPairMade) {
      throw const VaultKeyInvalidated();
    }
    secrets[name] = Uint8List.fromList(secret);
    gates[name] = gate;
  }

  @override
  Future<Uint8List?> getBiometric(
    String name, {
    required int allowedFailures,
    required Future<void> Function() onUnmatched,
  }) async {
    this.allowedFailures.add(allowedFailures);
    final n = unmatched;
    unmatched = 0;
    for (var i = 0; i < n && i < allowedFailures; i++) {
      await onUnmatched();
    }
    if (n >= allowedFailures) {
      nextFailure = null;
      throw const VaultBiometricLockedOut();
    }
    return _read(name, VaultGate.biometric);
  }

  /// Names read behind the screen lock as the check before one of the
  /// biggest actions ("Verify it's you"), in order.
  final List<String> verifies = [];

  @override
  Future<Uint8List?> get(
    String name, {
    VaultGate gate = VaultGate.screenLock,
    bool verify = false,
  }) {
    if (gate == VaultGate.biometric) {
      throw ArgumentError.value(gate, 'gate', 'use getBiometric');
    }
    if (verify) verifies.add(name);
    return _readAfterPrompt(name, gate);
  }

  Future<Uint8List?> _readAfterPrompt(String name, VaultGate gate) async {
    final up = screenLockPromptUp;
    if (gate == VaultGate.screenLock && up != null) await up;
    return _read(name, gate);
  }

  Future<Uint8List?> _read(String name, VaultGate gate) async {
    _maybeFail();
    reads.add((name, gate));
    // A phone's key opens only through the gate it was made for.
    final made = gates[name];
    if (made != null && made != gate) {
      throw VaultFailure('$name was stored under ${made.name}');
    }
    final s = secrets[name];
    // The phone's channel hands bytes back read-only (StandardMessageCodec
    // on the OnePlus CPH2749, 2026-12-08: wiping the store key read
    // through a fingerprint threw "Cannot modify an unmodifiable list" and
    // Lock did nothing). So does this stand-in.
    return s == null ? null : Uint8List.fromList(s).asUnmodifiableView();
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

  /// What the stand-in for the camera reads when its button is tapped:
  /// tests have no camera.
  String? codeToScan;

  /// Whether the stand-in camera is refused, as the person refusing
  /// Android's camera question.
  bool cameraRefused = false;

  /// Each join request's deadline (joinDeadlineProvider).
  Duration joinDeadline = const Duration(seconds: 30);

  /// How long the records sync waits with nothing coming
  /// (syncStallProvider).
  Duration syncStall = const Duration(seconds: 30);

  /// Whether the phone has a network (networkUpProvider).
  bool networkUp = true;

  /// Whether the records sync opens live updates (liveUpdatesProvider).
  /// Widget tests on the test's fake clock turn them off.
  bool liveUpdates = true;

  /// The network coming back (networkBackProvider): add to it to fire.
  final networkBack = StreamController<void>.broadcast();

  File get storeFile => File('${dir.path}/scarab_data/scarab.db');
  File get accountsFile => File('${dir.path}/accounts.json');

  AccountRegistry get registry => _RigRegistry(accountsFile, this);

  /// Opens the store in place of the real opener while set: given the key
  /// and the real opener. For a store that opens and then fails.
  Future<DeviceStore> Function(Uint8List key, StoreOpener real)? openStore;

  /// While true, reading the account list throws.
  bool failAccountReads = false;

  /// Writing a recovery record throws when this says so.
  bool Function(RecoveryRecord record)? failRecoveryWrite;

  /// [kdf]: the Argon2id settings for new PINs; the fast ones unless a
  /// timing needs the real ones. [pinRules]: on a phone, read from the
  /// app's assets (the test's files are not there).
  List<Object> overrides({
    PinWrap pinWrap = const PinWrap(),
    bool biometricsAllowed = true,
    KdfParams kdf = fastKdf,
    PinRules? pinRules,
  }) => [
    keyVaultProvider.overrideWithValue(vault),
    biometricsAllowedProvider.overrideWithValue(biometricsAllowed),
    accountRegistryProvider.overrideWithValue(registry),
    storeOpenerProvider.overrideWithValue(
      _RigOpener(this, FileStoreOpener(storeFile)),
    ),
    pinRulesProvider.overrideWithValue(pinRules ?? realPinRules()),
    pinWrapProvider.overrideWithValue(pinWrap),
    kdfParamsProvider.overrideWithValue(kdf),
    clockProvider.overrideWithValue(() => clock.now),
    joinDeadlineProvider.overrideWith((ref) => joinDeadline),
    syncStallProvider.overrideWith((ref) => syncStall),
    liveUpdatesProvider.overrideWithValue(liveUpdates),
    networkUpProvider.overrideWithValue(() async => networkUp),
    networkBackProvider.overrideWithValue(networkBack.stream),
    codeScannerProvider.overrideWithValue(
      (onCode, {onRefused}) => Center(
        child: IconButton(
          key: const ValueKey('fake-scanner'),
          icon: const Icon(Icons.qr_code_scanner),
          onPressed: () {
            if (cameraRefused) {
              onRefused?.call();
              return;
            }
            final code = codeToScan;
            if (code != null) onCode(code);
          },
        ),
      ),
    ),
  ];

  /// A container on this rig, disposed (closing any open store) after the
  /// test.
  ProviderContainer container({
    PinWrap pinWrap = const PinWrap(),
    bool biometricsAllowed = true,
  }) {
    final c = ProviderContainer(
      retry: retryUnlessRefused,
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

/// The rig's account list: [SessionRig.failAccountReads] makes reads throw.
class _RigRegistry extends AccountRegistry {
  _RigRegistry(super.file, this.rig);

  final SessionRig rig;

  @override
  Future<List<DeviceAccount>> read() {
    if (rig.failAccountReads) {
      return Future.error(
        const FileSystemException('account list unreadable (test)'),
      );
    }
    return super.read();
  }

  @override
  Future<void> writeRecovery(RecoveryRecord? recovery) {
    if (recovery != null && (rig.failRecoveryWrite?.call(recovery) ?? false)) {
      return Future.error(
        const FileSystemException('account list unwritable (test)'),
      );
    }
    return super.writeRecovery(recovery);
  }
}

/// The rig's store opener: [SessionRig.openStore] while set, else [real].
class _RigOpener implements StoreOpener {
  _RigOpener(this.rig, this.real);

  final SessionRig rig;
  final StoreOpener real;

  @override
  Future<DeviceStore> open(Uint8List storeKey) =>
      rig.openStore?.call(storeKey, real) ?? real.open(storeKey);

  @override
  Future<void> destroy() => real.destroy();
}

/// Waits until [condition] holds, checking every 10 ms, and fails the test
/// if it does not within [within]. For a change the code makes soon but
/// not at once (a lock sets its state after reading the limits); a fixed
/// short wait can be outlasted on a loaded machine (two tests failed once
/// under `flutter test -j 4`, 2026-12-16).
Future<void> eventually(
  FutureOr<bool> Function() condition, {
  Duration within = const Duration(seconds: 10),
  String reason = 'condition never held',
}) async {
  final end = DateTime.now().add(within);
  while (!await condition()) {
    if (DateTime.now().isAfter(end)) fail(reason);
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}
