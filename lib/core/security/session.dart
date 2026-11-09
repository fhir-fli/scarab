import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:fhir_r4/fhir_r4.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:scarab/core/fhir/fhir_store.dart';
import 'package:scarab/core/security/account_registry.dart';
import 'package:scarab/core/security/key_vault.dart';
import 'package:scarab/core/security/pin_rules.dart';
import 'package:scarab/core/security/pin_wrap.dart';

/// Opens the device's store under a passphrase, and destroys it.
abstract interface class StoreOpener {
  Future<FhirStore> open(String passphrase);

  /// Deletes the store's files. Used only when making the first account
  /// fails part-way, before any record exists.
  Future<void> destroy();
}

/// Who is signed in, and the rules that end a sign-in.
///
/// The store opens only after a person's PIN unlocks the store key, and
/// closes when they lock or time out. Its key is a random 32 bytes held in
/// memory only while signed in.
///
/// Limits, NIST SP 800-63B rev 4 (verbatim, read 2026-11-09 at
/// pages.nist.gov/800-63-4/sp800-63b/):
/// - wrong PINs: "limits the number of consecutive failed activation
///   attempts using the authenticator to no more than 10... Once the limit
///   of attempts is reached, the authenticator SHALL be disabled"
///   (authenticators §3.2.10);
/// - idle: "The inactivity timeout SHOULD be no more than 15 minutes"
///   (aal, AAL3);
/// - overall: "the overall timeout for reauthentication SHALL be no more
///   than 12 hours" (aal, AAL3).
/// The AAL3 figures are the strictest NIST gives; Grey chose the strongest
/// recommendation (2026-11-09). HIPAA 45 CFR 164.312(a)(2)(iii) asks for
/// automatic logoff "after a predetermined time of inactivity".
class SessionController extends Notifier<SessionState> {
  /// Wrong PINs in a row before the PIN stops working.
  static const maxFailures = 10;

  /// Time without a touch before the app locks.
  static const idleLimit = Duration(minutes: 15);

  /// Time since sign-in before the PIN is asked again regardless.
  static const overallLimit = Duration(hours: 12);

  Timer? _timer;
  DateTime? _lastActivity;

  KeyVault get _vault => ref.read(keyVaultProvider);
  AccountRegistry get _registry => ref.read(accountRegistryProvider);
  StoreOpener get _opener => ref.read(storeOpenerProvider);
  PinRules get _rules => ref.read(pinRulesProvider);
  PinWrap get _pinWrap => ref.read(pinWrapProvider);
  KdfParams get _kdf => ref.read(kdfParamsProvider);
  DateTime _now() => ref.read(clockProvider)();

  @override
  SessionState build() {
    ref.onDispose(() => _timer?.cancel());
    return const SessionStarting();
  }

  /// Finds out what the phone allows and who can sign in.
  Future<void> start() async {
    final status = await _vault.status();
    if (!status.usable) {
      state = SessionUnavailable(status);
      return;
    }
    final accounts = await _registry.read();
    state = accounts.isEmpty
        ? const SessionNeedsFirstAccount()
        : SessionLocked(accounts);
  }

  /// Makes the first account on a new device, and the store with it.
  Future<void> createFirstAccount({
    required String name,
    required String pin,
  }) async {
    if (state is! SessionNeedsFirstAccount) {
      throw StateError('There is already an account on this device');
    }
    _requireGoodPin(pin);
    final storeKey = _randomBytes(32);
    final store = await _opener.open(_passphrase(storeKey));
    try {
      final account = await _newAccount(store, storeKey, name, pin);
      await _registry.write([account]);
      _signIn(account, store, storeKey);
    } catch (_) {
      await store.db.close();
      await _opener.destroy();
      rethrow;
    }
  }

  /// Signs in [accountId] with [pin]. A wrong PIN leaves the session
  /// locked with the number of tries left; the tenth stops the PIN.
  Future<void> unlock({required String accountId, required String pin}) async {
    final current = state;
    if (current is! SessionLocked) return;
    var account = current.accounts.firstWhere((a) => a.id == accountId);
    if (account.disabled) {
      state = current.withMessage(_disabledMessage(account));
      return;
    }

    // The phone's screen lock first: until it is confirmed no PIN is tried,
    // so a dismissed prompt is not a wrong PIN.
    final Uint8List? wrapped;
    try {
      wrapped = await _vault.get(account.vaultName);
    } on VaultCancelled {
      state = current.withMessage('The phone screen lock was not confirmed.');
      return;
    } on VaultKeyInvalidated catch (e) {
      state = current.withMessage(e.toString());
      return;
    } on VaultFailure catch (e) {
      state = current.withMessage("The phone's key store failed: ${e.message}");
      return;
    }
    if (wrapped == null) {
      // Removed when the PIN was stopped on another run; record it so.
      account = await _registry.update(
        account.id,
        (a) => a.copyWith(disabled: true),
      );
      state = SessionLocked(
        await _registry.read(),
        message: _disabledMessage(account),
      );
      return;
    }

    // Count the try before making it, and keep the count on disk: stopping
    // the app straight after a wrong PIN must not undo it.
    account = await _registry.update(
      account.id,
      (a) => a.copyWith(failures: a.failures + 1),
    );
    final storeKey = await _pinWrap.unwrap(
      params: account.kdf,
      wrapped: wrapped,
      pin: pin,
      salt: account.salt,
      accountId: account.id,
    );

    if (storeKey == null) {
      if (account.failures >= maxFailures) {
        // Disabling removes the locked key, so even a copy of the list with
        // the count reset cannot bring this PIN back.
        await _vault.remove(account.vaultName);
        account = await _registry.update(
          account.id,
          (a) => a.copyWith(disabled: true),
        );
        state = SessionLocked(
          await _registry.read(),
          message: _disabledMessage(account),
        );
        return;
      }
      final left = maxFailures - account.failures;
      state = SessionLocked(
        await _registry.read(),
        message: 'Wrong PIN. $left ${left == 1 ? 'try' : 'tries'} left.',
      );
      return;
    }

    account = await _registry.update(
      account.id,
      (a) => a.copyWith(failures: 0),
    );
    final store = await _opener.open(_passphrase(storeKey));
    _signIn(account, store, storeKey);
  }

  /// Ends the session: closes the store and forgets its key.
  Future<void> lock({String? message}) async {
    final current = state;
    if (current is! SessionUnlocked) return;
    _timer?.cancel();
    _lastActivity = null;
    current.storeKey.fillRange(0, current.storeKey.length, 0);
    state = SessionLocked(await _registry.read(), message: message);
    await current.store.db.close();
  }

  /// Adds a colleague to this device. Only someone signed in can.
  Future<DeviceAccount> addAccount({
    required String name,
    required String pin,
  }) async {
    final current = _requireUnlocked();
    _requireGoodPin(pin);
    final account = await _newAccount(
      current.store,
      current.storeKey,
      name,
      pin,
    );
    await _registry.write([...await _registry.read(), account]);
    touch();
    return account;
  }

  /// Gives [accountId] a new PIN and lets it sign in again. Only someone
  /// signed in can, because only they hold the store key to lock under it.
  Future<void> resetPin({
    required String accountId,
    required String newPin,
  }) async {
    final current = _requireUnlocked();
    _requireGoodPin(newPin);
    final salt = _randomBytes(16);
    final wrapped = await _pinWrap.wrap(
      storeKey: current.storeKey,
      pin: newPin,
      salt: salt,
      accountId: accountId,
      params: _kdf,
    );
    final account = (await _registry.read()).firstWhere(
      (a) => a.id == accountId,
    );
    await _vault.put(account.vaultName, wrapped);
    await _registry.update(
      accountId,
      (a) => a.copyWith(salt: salt, kdf: _kdf, failures: 0, disabled: false),
    );
    touch();
  }

  /// Records that the person is using the app.
  void touch() {
    if (state is! SessionUnlocked) return;
    _lastActivity = _now();
    _schedule();
  }

  /// Locks when the idle or overall limit has passed. Called by the timer
  /// and when the app comes back to the foreground, since a timer does not
  /// run while the phone sleeps.
  Future<void> checkLimits() async {
    final current = state;
    if (current is! SessionUnlocked) return;
    final now = _now();
    if (now.difference(current.signedInAt) >= overallLimit) {
      await lock(message: 'Signed out after 12 hours. Enter your PIN.');
    } else if (now.difference(_lastActivity ?? current.signedInAt) >=
        idleLimit) {
      await lock(message: 'Locked after 15 minutes without use.');
    } else {
      _schedule();
    }
  }

  void _signIn(DeviceAccount account, FhirStore store, Uint8List storeKey) {
    final now = _now();
    _lastActivity = now;
    state = SessionUnlocked(
      account: account,
      store: store,
      storeKey: storeKey,
      signedInAt: now,
    );
    _schedule();
  }

  void _schedule() {
    final current = state;
    if (current is! SessionUnlocked) return;
    final now = _now();
    final idleAt = (_lastActivity ?? now).add(idleLimit);
    final overallAt = current.signedInAt.add(overallLimit);
    final next = idleAt.isBefore(overallAt) ? idleAt : overallAt;
    _timer?.cancel();
    _timer = Timer(next.difference(now), checkLimits);
  }

  Future<DeviceAccount> _newAccount(
    FhirStore store,
    List<int> storeKey,
    String name,
    String pin,
  ) async {
    final practitioner =
        await store.create(
              Practitioner(
                active: FhirBoolean(true),
                name: [HumanName(text: FhirString(name))],
              ),
            )
            as Practitioner;
    final account = DeviceAccount(
      id: _uuid(),
      name: name,
      practitionerId: practitioner.id!.valueString!,
      salt: _randomBytes(16),
      kdf: _kdf,
    );
    final wrapped = await _pinWrap.wrap(
      storeKey: storeKey,
      pin: pin,
      salt: account.salt,
      accountId: account.id,
      params: account.kdf,
    );
    await _vault.put(account.vaultName, wrapped);
    return account;
  }

  SessionUnlocked _requireUnlocked() {
    final current = state;
    if (current is! SessionUnlocked) {
      throw StateError('Only someone signed in can do this');
    }
    return current;
  }

  void _requireGoodPin(String pin) {
    final problem = _rules.check(pin);
    if (problem != null) {
      throw ArgumentError.value('****', 'pin', problem.message);
    }
  }

  static String _disabledMessage(DeviceAccount a) =>
      "${a.name}'s PIN has stopped working after $maxFailures wrong tries. "
      'Ask a colleague who can sign in here to set a new one.';

  static final _random = Random.secure();

  static Uint8List _randomBytes(int n) =>
      Uint8List.fromList(List<int>.generate(n, (_) => _random.nextInt(256)));

  static String _passphrase(List<int> storeKey) => base64Url.encode(storeKey);

  static String _uuid() {
    final b = _randomBytes(16);
    b[6] = (b[6] & 0x0f) | 0x40;
    b[8] = (b[8] & 0x3f) | 0x80;
    final h = b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
    return '${h.substring(0, 8)}-${h.substring(8, 12)}-'
        '${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20)}';
  }
}

/// Where the session is.
sealed class SessionState {
  const SessionState();
}

/// Not yet known.
class SessionStarting extends SessionState {
  const SessionStarting();
}

/// The phone cannot hold the vault: no screen lock, or no security
/// hardware. Nothing is stored.
class SessionUnavailable extends SessionState {
  const SessionUnavailable(this.status);

  final VaultStatus status;
}

/// A new device: the first person makes their account.
class SessionNeedsFirstAccount extends SessionState {
  const SessionNeedsFirstAccount();
}

/// Someone must choose their name and enter their PIN.
class SessionLocked extends SessionState {
  const SessionLocked(this.accounts, {this.message});

  final List<DeviceAccount> accounts;

  /// Why the last attempt failed, or why the app locked.
  final String? message;

  SessionLocked withMessage(String message) =>
      SessionLocked(accounts, message: message);
}

/// Signed in; the store is open.
class SessionUnlocked extends SessionState {
  const SessionUnlocked({
    required this.account,
    required this.store,
    required this.storeKey,
    required this.signedInAt,
  });

  final DeviceAccount account;
  final FhirStore store;

  /// Held only while signed in; zeroed at lock.
  final Uint8List storeKey;
  final DateTime signedInAt;
}

// --- Providers. Each is overridden in main.dart for the device and in
// tests for memory or temporary files. ---

final keyVaultProvider = Provider<KeyVault>(
  (ref) => throw StateError('keyVaultProvider was not overridden'),
);

final accountRegistryProvider = Provider<AccountRegistry>(
  (ref) => throw StateError('accountRegistryProvider was not overridden'),
);

final storeOpenerProvider = Provider<StoreOpener>(
  (ref) => throw StateError('storeOpenerProvider was not overridden'),
);

final pinRulesProvider = Provider<PinRules>(
  (ref) => throw StateError('pinRulesProvider was not overridden'),
);

final pinWrapProvider = Provider<PinWrap>((ref) => const PinWrap());

/// The Argon2id settings for new and reset PINs.
final kdfParamsProvider = Provider<KdfParams>(
  (ref) => KdfParams.owaspMinimum,
);

final clockProvider = Provider<DateTime Function()>((ref) => DateTime.now);

final sessionProvider = NotifierProvider<SessionController, SessionState>(
  SessionController.new,
);
