import 'dart:async';
import 'dart:math';
import 'dart:typed_data';

import 'package:fhir_r4/fhir_r4.dart';
import 'package:fhirant_server/fhirant_server.dart'
    show DeviceInvitation, PhonePerson;
import 'package:flutter/foundation.dart'
    show
        ErrorDescription,
        FlutterError,
        FlutterErrorDetails,
        ValueListenable,
        visibleForTesting;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:scarab/core/fhir/fhir_store.dart';
import 'package:scarab/core/fhir/specialty.dart';
import 'package:scarab/core/security/access.dart';
import 'package:scarab/core/security/account_registry.dart';
import 'package:scarab/core/security/chart_audit.dart';
import 'package:scarab/core/security/key_vault.dart';
import 'package:scarab/core/security/person_id.dart';
import 'package:scarab/core/security/pin_rules.dart';
import 'package:scarab/core/security/pin_wrap.dart';
import 'package:scarab/core/security/recovery_audit.dart';
import 'package:scarab/core/security/recovery_code.dart';
import 'package:scarab/core/security/roles.dart';
import 'package:scarab/core/security/session_message.dart';
import 'package:scarab/core/security/sign_in_audit.dart';
import 'package:scarab/core/sync/network.dart';
import 'package:scarab/core/sync/records_sync.dart';

export 'package:scarab/core/security/session_message.dart';

/// Opens the device's store under its key, and destroys it.
abstract interface class StoreOpener {
  /// Opens the store under [storeKey], its 32 random bytes, used as they
  /// are (fhirant_db openStoreFileRawKey).
  Future<DeviceStore> open(Uint8List storeKey);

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
///
/// Actions that ask for both (Grey, 2026-12-19): an everyday sign-in asks
/// one thing, the PIN or password (or a fingerprint or face). These ask
/// again for the person's own PIN or password and the phone's screen lock,
/// each time ([_confirmBoth]):
/// - change one's own PIN or password ([changeOwnPin]);
/// - set someone else's ([resetPin]);
/// - turn on fingerprint or face sign-in ([enableBiometric]);
/// - add a person ([addAccount]), or give someone a role or the ability to
///   add people ([setRoles]; taking one away does not ask);
/// - replace the recovery code ([replaceRecoveryCode]);
/// - join a main server ([joinMainServer]).
/// Sources, read 2026-12-19: OWASP MASWE-0023 (step-up for changing a
/// password, raising a role, showing sensitive data); NIST SP 800-63B-4
/// §4.1.2.1 (adding a way to sign in needs authentication at the account's
/// level); Apple Stolen Device Protection (support.apple.com/en-us/120340:
/// passcode, Face ID, recovery key, device management) and Android Identity
/// Check (blog.google, 2025-01-23: screen lock, biometrics). Using the
/// recovery code still asks for the code and the screen lock ([recover]).
class SessionController extends Notifier<SessionState> implements ChartLog {
  /// Wrong PINs in a row before the PIN stops working.
  static const maxFailures = 10;

  /// Time without a touch before the app locks.
  static const idleLimit = Duration(minutes: 15);

  /// Time since sign-in before the PIN is asked again regardless.
  static const overallLimit = Duration(hours: 12);

  /// Fingerprints or faces not matched in a row before the PIN or password
  /// is needed. NIST SP 800-63B-4 §3.2.3 (read 2026-11-29 at
  /// pages.nist.gov/800-63-4/sp800-63b/authenticators/): the biometric
  /// system "SHALL allow no more than five consecutive failed
  /// authentication attempts", or ten with presentation attack detection.
  /// Which phones detect fakes is not known here, so five. NIST then allows
  /// more tries after a 30-second wait; scarab asks for the PIN or password
  /// instead, which is stricter. The PIN or password is the "alternative
  /// non-biometric authentication option" that "SHALL always be provided"
  /// (same section).
  static const maxBiometricFailures = 5;

  Timer? _timer;
  DateTime? _lastActivity;

  /// How the person signed in, for the log entries of what they looked at.
  SignInMethod _method = SignInMethod.pin;

  /// The chart page on screen, logged as opened and not yet as closed.
  _OpenPage? _page;

  /// Log writes, one after another, so an opening is stored before its
  /// closing and lock waits for every one.
  Future<void> _logWrites = Future.value();

  KeyVault get _vault => ref.read(keyVaultProvider);
  AccountRegistry get _registry => ref.read(accountRegistryProvider);
  StoreOpener get _opener => ref.read(storeOpenerProvider);
  PinRules get _rules => ref.read(pinRulesProvider);
  PinWrap get _pinWrap => ref.read(pinWrapProvider);
  bool get _biometricsAllowed => ref.read(biometricsAllowedProvider);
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
    if (!_biometricsAllowed) {
      // An organisation's build with it turned off: no fingerprint copy of
      // the store key stays on the phone, so a later build cannot use one
      // nobody chose again (review of 68f5104, 2026-11-29). Not audited:
      // the store is locked here, and the build itself is the record.
      for (final a in await _registry.read()) {
        if (!a.biometric) continue;
        await _vault.remove(a.biometricVaultName);
        await _registry.update(
          a.id,
          (x) => x.copyWith(biometric: false, biometricFailures: 0),
        );
      }
    }
    final accounts = await _registry.read();
    if (accounts.isEmpty) {
      // The hardware keys are made while the person types their name and
      // PIN, not after the second PIN: 2.0 s on a Pixel 7 (KeyVault.prepare).
      // Not awaited, and a failure is left to the first store to report.
      unawaited(
        _vault.prepare().catchError((Object _) {}, test: (e) => e is Exception),
      );
    }
    state = accounts.isEmpty
        ? const SessionNeedsFirstAccount()
        : SessionLocked(accounts);
  }

  /// Makes the first account on a new device, and the store with it.
  /// [pin] is the PIN or password, as [kind] says. [personId] is the
  /// person's id from another phone they already sign in on, or null for
  /// someone new to the team ([PersonId]). [work] is what they do; they
  /// can add people whatever it says.
  Future<void> createFirstAccount({
    required String name,
    required String pin,
    required Work work,
    SecretKind kind = SecretKind.pin,
    String? personId,
  }) async {
    if (state is! SessionNeedsFirstAccount) {
      throw StateError('There is already an account on this device');
    }
    _requireGoodPin(pin, kind, name);
    final id = _personIdOrNew(personId, const []);
    final storeKey = _randomBytes(32);
    final store = await _open(storeKey);
    try {
      // Grey, 2026-11-25: whoever sets up the device can add people.
      final account = await _newAccount(
        store,
        storeKey,
        name,
        pin,
        kind,
        id,
        Work(
          roles: work.roles,
          occupation: work.occupation,
          specialty: work.specialty,
          addsPeople: true,
        ),
        // Nobody else is signed in: the new person saves their own record.
        savedBy: id,
      );
      final (code, recovery) = await _lockUnderNewCode(storeKey);
      await _registry.writeAll([account], recovery);
      await _signIn(
        account,
        store,
        storeKey,
        recoveryCode: code,
        method: _methodOf(account),
      );
    } catch (_) {
      await store.close();
      await _opener.destroy();
      rethrow;
    }
  }

  /// Signs in [accountId] with [pin], their PIN or password. A wrong one
  /// leaves the session locked with the number of tries left; the tenth
  /// stops it.
  Future<void> unlock({required String accountId, required String pin}) async {
    await _closed();
    final current = state;
    if (current is! SessionLocked) return;
    var account = current.accounts.firstWhere((a) => a.id == accountId);
    if (account.disabled) {
      state = current.withMessage(
        PinStopped(account.name, maxFailures, kind: account.secretKind),
      );
      return;
    }

    // The everyday copy: its hardware key asks nothing, so the PIN is the
    // one thing asked (Grey, 2026-12-17).
    final (ok, wrapped) = await _vaultGet(
      current,
      account.signInVaultName,
      gate: VaultGate.unlockedPhone,
    );
    if (!ok) return;
    if (wrapped == null && account.failures < maxFailures) {
      // Gone with no stop recorded: the try that stops a PIN is counted
      // on disk before its keys are removed, so this was not wrong tries
      // (an iPhone backup restored on another phone brings the account
      // list back without the keys). Nothing is removed or disabled: the
      // recovery code and a new PIN still work. Logged as a failed
      // sign-in.
      await _registry.addPending(
        PendingSignInEvent(
          kind: PendingSignInKind.keyMissing,
          accountId: account.id,
          at: _now(),
        ),
      );
      state = current.withMessage(
        PinKeyMissing(account.name, kind: account.secretKind),
      );
      return;
    }
    if (wrapped == null) {
      // Removed when the PIN was stopped on another run; record it so. The
      // run may have ended before the other copies went, so they go now.
      await _vault.remove(account.vaultName);
      await _vault.remove(account.biometricVaultName);
      account = await _registry.update(
        account.id,
        (a) => a.copyWith(disabled: true, biometric: false),
      );
      state = SessionLocked(
        await _registry.read(),
        message: PinStopped(
          account.name,
          maxFailures,
          kind: account.secretKind,
        ),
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
      pin: PinRules.normalize(pin, account.secretKind),
      salt: account.salt,
      accountId: account.id,
    );

    if (storeKey == null) {
      final stopped = account.failures >= maxFailures;
      // The store is locked, so the event waits in the account list until
      // someone next opens it.
      await _registry.addPending(
        PendingSignInEvent(
          kind: stopped
              ? PendingSignInKind.pinStopped
              : PendingSignInKind.wrongPin,
          accountId: account.id,
          at: _now(),
        ),
      );
      if (stopped) {
        // Disabling removes the locked key, so even a copy of the list with
        // the count reset cannot bring this PIN back. The fingerprint copy
        // goes with it: NIST SP 800-63B-4 §3.2.10 (read 2026-11-09, see the
        // class comment) says that at the limit "the authenticator SHALL be
        // disabled", and the authenticator is this phone's key.
        await _removeKeys(account);
        account = await _registry.update(
          account.id,
          (a) => a.copyWith(disabled: true, biometric: false),
        );
        state = SessionLocked(
          await _registry.read(),
          message: PinStopped(
            account.name,
            maxFailures,
            kind: account.secretKind,
          ),
        );
        return;
      }
      final left = maxFailures - account.failures;
      state = SessionLocked(
        await _registry.read(),
        message: WrongPin(left, kind: account.secretKind),
      );
      return;
    }

    // A right PIN or password also lets fingerprint or face be tried
    // again.
    account = await _registry.update(
      account.id,
      (a) => a.copyWith(failures: 0, biometricFailures: 0),
    );
    final signedIn = account;
    var marked = false;
    await _openThen(
      storeKey,
      (store) => _signIn(
        signedIn,
        store,
        storeKey,
        method: _methodOf(signedIn),
        marked: () => marked = true,
      ),
      onFailed: () async {
        if (marked) await _registry.writeOpenSession(null);
      },
    );
  }

  static SignInMethod _methodOf(DeviceAccount a) =>
      a.secretKind == SecretKind.password
      ? SignInMethod.password
      : SignInMethod.pin;

  /// What the people screen can offer about fingerprint or face sign-in for
  /// the person signed in.
  Future<BiometricOffer> biometricOffer() async {
    if (!_biometricsAllowed) return BiometricOffer.turnedOff;
    final accounts = await _registry.read();
    if (accounts.length > 1) return BiometricOffer.sharedDevice;
    return switch ((await _vault.status()).biometric) {
      BiometricAvailability.available => BiometricOffer.offered,
      BiometricAvailability.notEnrolled => BiometricOffer.notEnrolled,
      BiometricAvailability.none => BiometricOffer.noSensor,
    };
  }

  /// Whether the sign-in screen may ask [account] for their fingerprint or
  /// face: allowed here, turned on, the only person on the phone, its PIN
  /// not stopped nor at the limit of wrong tries, and under the limit of
  /// unmatched tries. At the limit with no stop recorded, the app ended
  /// while the stop removed the keys; the fingerprint copy may be left,
  /// and must not open the store: at the limit the authenticator is
  /// disabled (NIST SP 800-63B-4 §3.2.10, read 2026-11-09, quoted where
  /// the stop removes the keys in [unlock]; review of #75).
  bool biometricReady(DeviceAccount account) {
    final current = state;
    final accounts = current is SessionLocked
        ? current.accounts
        : const <DeviceAccount>[];
    return _biometricsAllowed &&
        account.biometric &&
        !account.disabled &&
        account.failures < maxFailures &&
        accounts.length == 1 &&
        account.biometricFailures < maxBiometricFailures;
  }

  /// Turns on fingerprint or face sign-in for the person signed in: a copy
  /// of the store key goes into the vault behind the biometric key. Asks
  /// for the fingerprint or face once, to make it.
  ///
  /// Only with one person on the phone: the phone accepts any fingerprint
  /// or face enrolled on it, so it cannot tell two people apart (Grey
  /// agreed, 2026-11-29).
  Future<void> enableBiometric({required String confirmPin}) async {
    final step = _stepStarted();
    try {
      final current = _requireUnlocked();
      if (await biometricOffer() != BiometricOffer.offered) {
        throw StateError('Fingerprint or face sign-in is not available here');
      }
      await _confirmBoth(current, confirmPin);
      await _vault.put(
        current.account.biometricVaultName,
        current.storeKey,
        gate: VaultGate.biometric,
      );
      final account = await _registry.update(
        current.account.id,
        (a) => a.copyWith(biometric: true, biometricFailures: 0),
      );
      await _recordChange(current, account, AccountChange.biometricOn);
    } finally {
      _stepEnded(step);
    }
  }

  /// Turns fingerprint or face sign-in off for the person signed in.
  Future<void> disableBiometric() async {
    final step = _stepStarted();
    try {
      final current = _requireUnlocked();
      await _vault.remove(current.account.biometricVaultName);
      final account = await _registry.update(
        current.account.id,
        (a) => a.copyWith(biometric: false, biometricFailures: 0),
      );
      await _recordChange(current, account, AccountChange.biometricOff);
    } finally {
      _stepEnded(step);
    }
  }

  /// Signs in [accountId] with the phone's fingerprint or face.
  Future<void> unlockWithBiometric({required String accountId}) async {
    await _closed();
    final current = state;
    if (current is! SessionLocked) return;
    var account = current.accounts.firstWhere((a) => a.id == accountId);
    if (!biometricReady(account)) return;

    // Each unmatched try is written as it happens, one after another, and
    // the prompt is allowed only what is left of the limit, so the limit
    // holds across prompts and nothing is lost if the prompt ends some
    // other way or the app is killed (review of 68f5104, 2026-11-29).
    var unmatched = 0;
    var writes = Future<void>.value();
    Future<void> onUnmatched() {
      unmatched++;
      return writes = writes.then((_) => _countUnmatched(account.id));
    }

    Uint8List? storeKey;
    Object? failure;
    try {
      final read = await _vault.getBiometric(
        account.biometricVaultName,
        allowedFailures: maxBiometricFailures - account.biometricFailures,
        onUnmatched: onUnmatched,
      );
      // The phone hands the bytes back read-only, so a copy is kept: Lock
      // wipes the key it holds, and wiping a read-only list threw, leaving
      // the session open (OnePlus CPH2749, 2026-12-08).
      storeKey = read == null ? null : Uint8List.fromList(read);
    } on Exception catch (e) {
      failure = e;
    }
    await writes;

    switch (failure) {
      case null:
        break;
      case VaultBiometricLockedOut():
        // The phone's own lockout ends it too, even with no try counted
        // here; the stop is recorded once.
        await _stopBiometric(account.id);
        state = SessionLocked(
          await _registry.read(),
          message: const BiometricTooManyTries(),
        );
        return;
      case VaultBiometricChanged():
        await _biometricGone(account);
        return;
      case VaultKeyInvalidated():
        state = SessionLocked(
          await _registry.read(),
          message: const VaultKeyGone(),
        );
        return;
      default:
        final accounts = await _registry.read();
        final left =
            maxBiometricFailures -
            accounts.firstWhere((a) => a.id == account.id).biometricFailures;
        state = SessionLocked(
          accounts,
          message: switch (failure) {
            _ when left <= 0 => const BiometricTooManyTries(),
            VaultFailure(:final message) => VaultFailed(message),
            _ when unmatched > 0 => WrongBiometric(left),
            _ => null,
          },
        );
        return;
    }
    if (storeKey == null) {
      await _biometricGone(account);
      return;
    }
    account = await _registry.update(
      account.id,
      (a) => a.copyWith(failures: 0, biometricFailures: 0),
    );
    final signedIn = account;
    final key = storeKey;
    var marked = false;
    await _openThen(
      key,
      (store) => _signIn(
        signedIn,
        store,
        key,
        method: SignInMethod.biometric,
        marked: () => marked = true,
      ),
      onFailed: () async {
        if (marked) await _registry.writeOpenSession(null);
      },
    );
  }

  /// One fingerprint or face not matched: counted on disk, and written
  /// when the store next opens as a failed sign-in (HL7 TI.2.1.2.7-01, see
  /// SignInAudit); the one that reaches the limit as the stop.
  Future<void> _countUnmatched(String accountId) async {
    final a = await _registry.update(
      accountId,
      (a) => a.copyWith(biometricFailures: a.biometricFailures + 1),
    );
    await _registry.addPending(
      PendingSignInEvent(
        kind: a.biometricFailures >= maxBiometricFailures
            ? PendingSignInKind.biometricStopped
            : PendingSignInKind.wrongBiometric,
        accountId: accountId,
        at: _now(),
      ),
    );
  }

  /// Fingerprint or face needs the PIN or password again. Recorded as
  /// stopped unless the last counted try already was.
  Future<void> _stopBiometric(String accountId) async {
    final a = (await _registry.read()).firstWhere((x) => x.id == accountId);
    if (a.biometricFailures >= maxBiometricFailures) return;
    await _registry.update(
      accountId,
      (x) => x.copyWith(biometricFailures: maxBiometricFailures),
    );
    await _registry.addPending(
      PendingSignInEvent(
        kind: PendingSignInKind.biometricStopped,
        accountId: accountId,
        at: _now(),
      ),
    );
  }

  /// The biometric key is gone (fingerprints or faces changed on the
  /// phone): its copy of the store key is removed and the setting turned
  /// off. The PIN or password still opens the store.
  Future<void> _biometricGone(DeviceAccount account) async {
    await _vault.remove(account.biometricVaultName);
    await _registry.update(
      account.id,
      (a) => a.copyWith(biometric: false, biometricFailures: 0),
    );
    state = SessionLocked(
      await _registry.read(),
      message: const BiometricChanged(),
    );
  }

  /// A second person on the phone: fingerprint or face sign-in goes off
  /// for everyone, because the phone cannot tell whose finger it is.
  /// Recorded as changed by the person signed in in [current], or as a
  /// recovery change in a recovery session.
  Future<void> _endBiometricsForSharing(SessionState current) async {
    for (final a in await _registry.read()) {
      if (!a.biometric) continue;
      await _vault.remove(a.biometricVaultName);
      final changed = await _registry.update(
        a.id,
        (x) => x.copyWith(biometric: false, biometricFailures: 0),
      );
      if (current is SessionUnlocked) {
        await _recordChange(current, changed, AccountChange.biometricOff);
      } else if (current is SessionRecovering) {
        await current._device.create(
          RecoveryAudit.changed(
            at: _now(),
            person: AuditPerson.of(changed),
            deviceId: await _registry.deviceId(),
            added: false,
            change: AccountChange.biometricOff,
          ),
        );
      }
    }
  }

  /// Locks because the app went out of sight. A phone put down or handed
  /// over in the middle of a chart is otherwise open to whoever picks it
  /// up until the idle limit (HIPAA risk analysis R12). A limit already
  /// passed is the reason given, as it would have been had the timer fired
  /// while the phone slept.
  ///
  /// Not while a new recovery code is on screen or being made: it is shown
  /// once, and the old code is already cancelled, so locking would leave
  /// nobody holding a code; after a recovery, nobody holding anything that
  /// opens the store. The phone screen timing out while the code is copied
  /// onto paper is enough to send the app to the background. The code
  /// screen shows the code and nothing else, and the phone's own screen
  /// lock still covers it.
  Future<void> lockInBackground() async {
    _hidden = true;
    await checkLimits();
    if (_codePending) return;
    await lock(ended: SessionEnd.background);
  }

  /// Back on screen: limits that passed while the phone slept apply now.
  Future<void> cameToForeground() async {
    _hidden = false;
    await checkLimits();
  }

  /// Out of sight since the last [lockInBackground], not yet back.
  var _hidden = false;

  /// How many screen-lock prompts of [_confirmBoth] are open.
  var _askingPhone = 0;

  /// How many recovery codes are being made, each about to be on screen.
  /// A count, not a flag: two asked for at once (a double tap), the first
  /// to fail would clear a flag while the second was still being made
  /// (review of #29).
  var _codesBeingMade = 0;

  /// Also while the phone's own screen-lock prompt asked for by "Verify
  /// it's you" is up: it may take the screen, which is not a leaving, and
  /// the person is busy with it. Left during it, the prompt ends cancelled
  /// and [_confirmBothChecked] locks then.
  bool get _codePending =>
      _codesBeingMade > 0 ||
      _askingPhone > 0 ||
      switch (state) {
        SessionUnlocked(:final recoveryCode) => recoveryCode != null,
        SessionRecovering(:final recoveryCode) => recoveryCode != null,
        _ => false,
      };

  /// A sign-in or recovery that finished while the app was out of sight
  /// (the key derivation and the store's opening take a moment) is locked
  /// again at once, unless it put a recovery code on screen.
  Future<void> _lockIfHidden() async {
    if (_hidden && !_codePending) await lock(ended: SessionEnd.background);
  }

  /// [current] is still the open session: not locked, and not another
  /// session opened since. A step that waited on a file or the vault sets
  /// the state only then, so a lock in between is not undone.
  bool _stillOpen(SessionState current) => switch ((state, current)) {
    (SessionUnlocked(_device: final a), SessionUnlocked(_device: final b)) =>
      identical(a, b),
    (
      SessionRecovering(_device: final a),
      SessionRecovering(_device: final b),
    ) =>
      identical(a, b),
    _ => false,
  };

  /// Ends the session, or a recovery session: closes the store and forgets
  /// its key. [ended] says why, when [message] does not. Returns once the
  /// store is closed; the session is locked before then ([_lock]).
  Future<void> lock({SessionMessage? message, SessionEnd? ended}) async {
    // Hidden and paused arrive back to back, and the timer may fire
    // between: a lock already under way is the one lock, so the session
    // ends once and its store is closed once.
    final first = _lockUnderWay == null;
    final locked = await (_lockUnderWay ??= _lock(
      message: message,
      ended: ended,
    ).whenComplete(() => _lockUnderWay = null));
    // What failed is reported once, by the lock that started it, after the
    // store has closed: not by a lock that joined it (hidden and paused),
    // nor by any later lock made while locked (each trip to the background
    // from the sign-in screen). Reviews of #27: both threw the error again,
    // and a close that failed after a failed read went unreported. An
    // account list that could not be read is reported before the close it
    // makes fail (the Logout needs the phone's id, kept in that list).
    if (!first || !locked.closing) {
      await _closed();
      return;
    }
    Object? closeFailure;
    StackTrace? closeTrace;
    try {
      await _closing;
    } on Object catch (e, t) {
      closeFailure = e;
      closeTrace = t;
    }
    if (locked.readFailure case final failure?) {
      Error.throwWithStackTrace(failure, locked.readTrace!);
    }
    if (closeFailure != null) {
      Error.throwWithStackTrace(closeFailure, closeTrace!);
    }
  }

  /// How many of the signed-in person's changes are waiting and could
  /// still go to the main server; 0 when no session is open, the phone has
  /// joined none, or all theirs went. Lock asks first when it is not 0
  /// (Grey 2026-12-18).
  Future<int> changesToSendBeforeLock() async =>
      await _sync?.stillToSend() ?? 0;

  /// Whether "Send, then lock" can be offered now: whenever the phone has
  /// a network (Miami screens, 2026-12-18). Not from the last sync's
  /// answer, which goes stale after an outage until the next save; a main
  /// server still not answering ends the send as "Not sent" with why.
  /// Never fails: a network that cannot be read counts as there, so the
  /// send is tried.
  Future<SendReach> reachBeforeLock() async {
    try {
      if (!await ref.read(networkUpProvider)()) return SendReach.noNetwork;
    } on Object {
      return SendReach.connected;
    }
    return SendReach.connected;
  }

  /// Sends the signed-in person's waiting changes, then locks (Grey
  /// 2026-12-18). The session stays open while they go, its limits still
  /// running: the idle limit locks it as at any time, stopping the send.
  /// A [lock] meanwhile ("Lock now") stops it too. Locks only when all of
  /// them reached the main server: one it refused in this send did not
  /// (review of the Lock dialog: it locked as if sent). Returns null once
  /// locked; otherwise how many of theirs did not go (still waiting, or
  /// refused in this send), whether any was refused in it, and the sync's
  /// status, the session left open for "Try again" or "Lock now".
  Future<({int left, bool refused, SyncStatus status})?> sendThenLock() async {
    final open = state;
    final sync = _sync;
    if (open is! SessionUnlocked || sync == null) {
      await lock();
      return null;
    }
    final int left;
    final int refused;
    final SyncStatus status;
    try {
      final before = await sync.refusedOfMine();
      status = await sync.sendNow();
      if (!_stillOpen(open)) return null;
      left = await sync.stillToSend();
      refused = (await sync.refusedOfMine()).difference(before).length;
    } on Object {
      // Locked while it read, the store closing under it: nothing to say.
      if (!_stillOpen(open)) return null;
      rethrow;
    }
    if (!_stillOpen(open)) return null;
    if (left == 0 && refused == 0) {
      await lock();
      return null;
    }
    return (left: left + refused, refused: refused > 0, status: status);
  }

  /// The lock under way: whether it started a close of the store, and why
  /// the account list could not be read, when it could not.
  Future<_Locked>? _lockUnderWay;

  /// Locks the session at once, then closes its store in [_closing]
  /// ([_close]: the Logout, then a join of the main server under way, which
  /// may take until its deadline, then the store closed).
  /// [_lockUnderWay] ends with the locking, so a lock of a later session is
  /// never the old one; that session opens only once [_closing] is done
  /// ([_closed]). Review of #27: a lock that waited on the join inside
  /// [_lockUnderWay] made every later lock a no-op until the join ended.
  Future<_Locked> _lock({SessionMessage? message, SessionEnd? ended}) async {
    final DeviceStore store;
    final Uint8List storeKey;
    switch (state) {
      case SessionUnlocked(_device: final s, storeKey: final k):
      case SessionRecovering(_device: final s, storeKey: final k):
        store = s;
        storeKey = k;
      default:
        return const (closing: false, readFailure: null, readTrace: null);
    }
    _timer?.cancel();
    _lastActivity = null;
    final current = state;
    final at = _now();
    if (current is SessionUnlocked) {
      // The page on screen is closed, and from here nothing more is
      // logged.
      _closePage(current);
      _locking = true;
    }
    // The session locks whether or not the account list can be read: one
    // that cannot left the session unlocked, its key zeroed, its records
    // still served and nothing logged (review of #27). The sign-in screen
    // then lists no one; starting the app again reads the list again. The
    // Logout cannot be written then (it needs the phone's id, in that
    // list): the open-session mark stays, and the next sign-in logs the
    // session's end as not recorded ([_writePending]).
    var accounts = const <DeviceAccount>[];
    Object? readFailure;
    StackTrace? readTrace;
    try {
      accounts = await _registry.read();
    } on Object catch (e, t) {
      readFailure = e;
      readTrace = t;
    }
    state = SessionLocked(accounts, message: message);
    _locking = false;
    // The session has ended, so its sync stops now: its requests are
    // called off (DeviceStore.syncWithMainServer says how soon), and the
    // store closes once it has ended.
    final sync = _sync;
    _sync = null;
    _closing = _close(
      store,
      storeKey,
      sync?.stop() ?? Future.value(),
      current is SessionUnlocked
          ? (deviceId) => SignInAudit.signOut(
              at: at,
              person: AuditPerson.of(current.account),
              deviceId: deviceId,
              ended: switch (message) {
                LockedIdle() => SessionEnd.idle,
                SignedOutAfter() => SessionEnd.overall,
                _ => ended ?? SessionEnd.signedOut,
              },
            )
          : null,
    );
    return (closing: true, readFailure: readFailure, readTrace: readTrace);
  }

  /// Writes what the session was still writing, then its Logout, with the
  /// time it locked, and clears the open-session mark; only then waits for
  /// the session's steps still running ([_steps]) and wipes the store key,
  /// then waits for a join under way to keep its main server and log
  /// itself, and closes the store. The wait for the join comes before the
  /// close even when the Logout fails: closing under the join left the
  /// phone registered at the main server with no main server kept and
  /// nothing logged (review of #27). The Logout waits neither for the
  /// steps nor for the join (up to its deadline, joinMainServer): the app
  /// may be stopped in the background meanwhile,
  /// and the session's end would then be logged only at the next sign-in,
  /// as not recorded (review of #27). Each entry keeps its own time
  /// (AuditEvent.recorded), so a join that ends after the lock is logged
  /// after the Logout: what happened.
  Future<void> _close(
    DeviceStore store,
    Uint8List storeKey,
    Future<void> syncStopped,
    AuditEvent Function(String deviceId)? logout,
  ) async {
    final stepsRan = _steps.isNotEmpty;
    try {
      await _logWrites;
      if (logout != null) {
        await store.create(logout(await _registry.deviceId()));
        await _registry.writeOpenSession(null);
      }
    } finally {
      await _stepsDone();
      storeKey.fillRange(0, storeKey.length, 0);
      // The sign-in screen lists the people as the lock read them; a step
      // that ended since (a person added, fingerprint sign-in turned on)
      // changed them, and signing in with the old list found no such
      // person or no fingerprint (review of #27).
      if (stepsRan) await _relist();
      await _joinUnderWay;
      await syncStopped;
      await store.close();
    }
  }

  /// The closing of the last session's store, from [_lock].
  Future<void> _closing = Future.value();

  /// Waits until the last session's store is closed, whether or not that
  /// went well: a session opens only after it, so this file never opens the
  /// store while its last session still has it open, and the account file
  /// is not written by both. The database's own close finishes a little
  /// after (drift 2.35.4: the close returns once its isolate takes the
  /// request, remote/client_impl.dart; the isolate closes SQLite after,
  /// remote/server_impl.dart shutdown). Two connections to one file are
  /// safe with one copy of SQLite in the app (sqlite.org/howtocorrupt.html
  /// 2.2-2.3: sqlite3mc is the only one here); the WAL-reset race it names
  /// (8.1) is in SQLite 3.7.0 through 3.51.2, and sqlite3 3.9.1 ships
  /// 3.54.0 (its CHANGELOG, 3.7.1).
  Future<void> _closed() => _closing.then<void>((_) {}, onError: (Object _) {});

  Future<DeviceStore> _open(Uint8List storeKey) => _opener.open(storeKey);

  /// Opens the store under [storeKey], a key a right PIN, password,
  /// fingerprint or recovery code gave, and runs [enter] on it: the rest
  /// of the sign-in. When either fails before a session opens (a damaged
  /// file, a full disk, a key that does not open it), the failure is
  /// reported, the store closed, the key wiped, and the sign-in screen
  /// says the records could not be opened ([StoreUnopened]). Unhandled, it
  /// left the sign-in screen disabled with no message until the app was
  /// killed (Pixel 7, 2026-12-24). [onFailed] undoes what the sign-in
  /// did before the open (a recovery code's try counted). A failure once a
  /// session opened, even one that has locked since (a sign-in finished
  /// out of sight locks at once, [_lockIfHidden]), is the session's, and
  /// is thrown on.
  Future<void> _openThen(
    Uint8List storeKey,
    Future<void> Function(DeviceStore store) enter, {
    Future<void> Function()? onFailed,
  }) async {
    final opened = _opened;
    DeviceStore? store;
    try {
      store = await _open(storeKey);
      await enter(store);
    } on Object catch (e, s) {
      if (_opened != opened) rethrow;
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: e,
          stack: s,
          library: 'scarab sign-in',
          context: ErrorDescription('while opening the records to sign in'),
        ),
      );
      if (store != null) {
        try {
          await store.close();
        } on Object catch (_) {
          // Closing what failed may fail too; the message still shows.
        }
      }
      storeKey.fillRange(0, storeKey.length, 0);
      if (onFailed != null) {
        try {
          await onFailed();
        } on Object catch (e2, s2) {
          FlutterError.reportError(
            FlutterErrorDetails(
              exception: e2,
              stack: s2,
              library: 'scarab sign-in',
              context: ErrorDescription('while undoing a sign-in that failed'),
            ),
          );
        }
      }
      // The account list may fail to read too (the same damaged storage):
      // the people shown before are kept, as the lock does.
      List<DeviceAccount> accounts;
      try {
        accounts = await _registry.read();
      } on Object catch (_) {
        final shown = state;
        accounts = shown is SessionLocked ? shown.accounts : const [];
      }
      state = SessionLocked(accounts, message: const StoreUnopened());
    }
  }

  /// How many sessions have opened (signed in, or a recovery session):
  /// [_openThen] tells a failure before its session opened from one after.
  var _opened = 0;

  /// The person has written the recovery code down; it is not shown again.
  Future<void> recoveryCodeRecorded() async {
    final record = await _registry.readRecovery();
    if (record != null) {
      await _registry.writeRecovery(record.copyWith(recorded: true));
    }
    switch (state) {
      case final SessionUnlocked s:
        state = s.copyWith(clearRecoveryCode: true);
      case final SessionRecovering s:
        state = s.copyWith(clearRecoveryCode: true);
      default:
    }
    touch();
  }

  /// The recovery notices have been read by the person signed in.
  /// Not a step ([_steps]): it uses neither the store key nor the store,
  /// only the account file, whose changes go one at a time.
  Future<void> acknowledgeNotices() async {
    final current = _requireUnlocked();
    if (current.notices.isEmpty) return;
    final account = await _registry.update(
      current.account.id,
      (a) => a.copyWith(
        acknowledged: [
          ...a.acknowledged,
          for (final n in current.notices) n.id!.valueString!,
        ],
      ),
    );
    if (!_stillOpen(current)) return;
    state = (state as SessionUnlocked).copyWith(
      account: account,
      notices: const [],
    );
    touch();
  }

  /// Issues a new recovery code in place of the old one, which stops
  /// working. Only someone signed in can. Every other account is told at
  /// its next sign-in (NIST SP 800-63B-4 §4.2.1.1: a replacement code
  /// results in a recovery notification).
  /// Only someone who can add people: the code can set anyone's PIN, and
  /// its paper is kept by whoever wrote it down (Grey, 2026-11-25: those
  /// who add people hold the power to reset).
  Future<void> replaceRecoveryCode({required String confirmPin}) async {
    final step = _stepStarted();
    try {
      final current = _requireAddsPeople();
      // Counted from the tap, before "Verify it's you": the old code is
      // cancelled as soon as the new one is made, and a lock between the
      // check and the code would hide it.
      _codesBeingMade++;
      try {
        await _confirmBoth(current, confirmPin);
        await _replaceRecoveryCode(current);
      } finally {
        _codesBeingMade--;
        // A limit that came due while the code was being made found it
        // pending and set no timer (checkLimits): set it again, or a code
        // that failed to be made (the store refused it) left
        // the session open with no timer (review of #29). A limit already
        // passed then locks at once; a code on screen still holds it off.
        _schedule();
      }
    } finally {
      _stepEnded(step);
    }
  }

  Future<void> _replaceRecoveryCode(SessionUnlocked current) async {
    final (code, recovery) = await _lockUnderNewCode(current.storeKey);
    await _registry.writeRecovery(recovery);
    final event = await current._device.create(
      RecoveryAudit.replaced(
        at: _now(),
        person: AuditPerson.of(current.account),
        deviceId: await _registry.deviceId(),
      ),
    );
    // The one who replaced it needs no notice of it.
    final account = await _registry.update(
      current.account.id,
      (a) => a.copyWith(
        acknowledged: [...a.acknowledged, event.id!.valueString!],
      ),
    );
    // A lock made while the code was being made (the Lock button) loses
    // it: nobody saw it, and the people screen shows it not written down,
    // for someone to make another.
    if (!_stillOpen(current)) return;
    state = (state as SessionUnlocked).copyWith(
      account: account,
      recoveryCode: code,
    );
    touch();
  }

  /// Opens a recovery session with the saved recovery code [input], as
  /// typed. A right code is used up at once: a new one is locked in its
  /// place and must be written down before anything else (NIST SP
  /// 800-63B-4 §4.2.1.1: after use, the code is invalidated and a new one
  /// issued). Wrong codes are counted like wrong PINs.
  Future<void> recover(String input) async {
    await _closed();
    final current = state;
    if (current is! SessionLocked) return;
    final code = RecoveryCode.normalize(input);
    if (code == null) {
      // Not counted: it cannot be a code, so it is not a guess at one.
      state = current.withMessage(
        const RecoveryCodeMalformed(RecoveryCode.length),
      );
      return;
    }
    var record = await _registry.readRecovery();
    if (record == null) {
      state = current.withMessage(const NoRecoveryCode());
      return;
    }
    if (record.disabled) {
      state = current.withMessage(const RecoveryCodeStopped(maxFailures));
      return;
    }

    final (ok, wrapped) = await _vaultGet(current, RecoveryRecord.vaultName);
    if (!ok) return;
    if (wrapped == null && record.failures < maxFailures) {
      // Gone with no stop recorded, as for a PIN (unlock): the try that
      // stops the code is counted on disk before its key goes. Nothing is
      // changed (review of #75).
      state = current.withMessage(const RecoveryKeyMissing());
      return;
    }
    if (wrapped == null) {
      await _registry.writeRecovery(record.copyWith(disabled: true));
      state = current.withMessage(const RecoveryCodeStopped(maxFailures));
      return;
    }

    // Counted before the try, as for a PIN.
    record = record.copyWith(failures: record.failures + 1);
    await _registry.writeRecovery(record);
    final storeKey = await _pinWrap.unwrap(
      params: record.kdf,
      wrapped: wrapped,
      pin: code,
      salt: record.salt,
      accountId: RecoveryRecord.vaultName,
    );

    if (storeKey == null) {
      if (record.failures >= maxFailures) {
        await _vault.remove(RecoveryRecord.vaultName);
        await _registry.writeRecovery(record.copyWith(disabled: true));
        state = current.withMessage(const RecoveryCodeStopped(maxFailures));
        return;
      }
      final left = maxFailures - record.failures;
      state = current.withMessage(WrongRecoveryCode(left));
      return;
    }

    var replaced = false;
    final counted = record;
    await _openThen(
      storeKey,
      (store) async {
        _codesBeingMade++;
        try {
          await _openRecovery(store, storeKey, replaced: () => replaced = true);
        } finally {
          _codesBeingMade--;
        }
      },
      // The code was right: the try is not counted, and the code that
      // opened the vault is put back if the new one already replaced it.
      onFailed: () async {
        if (replaced) await _vault.put(RecoveryRecord.vaultName, wrapped);
        await _registry.writeRecovery(
          counted.copyWith(failures: counted.failures - 1),
        );
      },
    );
  }

  /// Opens a recovery session on [store]. What can fail is done before
  /// the code is replaced: the old code stops working the moment the new
  /// one is in the vault, and a failure after that, with the new code
  /// never shown, would leave nobody holding one; [replaced] is called
  /// once it is, so the old one can be put back. The use is recorded last:
  /// a failure after it would tell everyone of a recovery session that
  /// never opened (reviews of the store-open fix, 2026-12-24).
  Future<void> _openRecovery(
    DeviceStore store,
    Uint8List storeKey, {
    required void Function() replaced,
  }) async {
    await _writePending(store);
    final deviceId = await _registry.deviceId();
    final accounts = await _registry.read();
    final (newCode, newRecord) = await _lockUnderNewCode(storeKey);
    replaced();
    await _registry.writeRecovery(newRecord);
    await store.create(RecoveryAudit.used(at: _now(), deviceId: deviceId));
    final now = _now();
    _lastActivity = now;
    state = SessionRecovering(
      accounts: accounts,
      device: store,
      storeKey: storeKey,
      startedAt: now,
      recoveryCode: newCode,
    );
    _opened++;
    _schedule();
  }

  /// In a recovery session: gives [accountId] a new PIN.
  Future<void> recoverySetPin({
    required String accountId,
    required String newPin,
    SecretKind kind = SecretKind.pin,
  }) async {
    final step = _stepStarted();
    try {
      final current = _requireRecovering();
      _requireGoodPin(newPin, kind, _nameOf(current.accounts, accountId));
      final account = await _setPin(
        current.storeKey,
        accountId,
        newPin,
        kind: kind,
      );
      await current._device.create(
        RecoveryAudit.changed(
          at: _now(),
          person: AuditPerson.of(account),
          deviceId: await _registry.deviceId(),
          added: false,
        ),
      );
      final accounts = await _registry.read();
      if (!_stillOpen(current)) return;
      state = (state as SessionRecovering).copyWith(accounts: accounts);
      touch();
    } finally {
      _stepEnded(step);
    }
  }

  /// In a recovery session: adds a person to this device.
  Future<void> recoveryAddAccount({
    required String name,
    required String pin,
    required Work work,
    SecretKind kind = SecretKind.pin,
    String? personId,
  }) async {
    final step = _stepStarted();
    try {
      final current = _requireRecovering();
      _requireGoodPin(pin, kind, name);
      final id = _personIdOrNew(personId, await _registry.read());
      // The holder of the recovery code holds the device (personal devices,
      // Grey 2026-11-25), so whoever they add may run it.
      final account = await _newAccount(
        current._device,
        current.storeKey,
        name,
        pin,
        kind,
        id,
        Work(
          roles: work.roles,
          occupation: work.occupation,
          specialty: work.specialty,
          addsPeople: true,
        ),
        // Nobody else is signed in: the new person saves their own record.
        savedBy: id,
      );
      await _endBiometricsForSharing(current);
      await _registry.add(account);
      await current._device.create(
        RecoveryAudit.changed(
          at: _now(),
          person: AuditPerson.of(account),
          deviceId: await _registry.deviceId(),
          added: true,
        ),
      );
      await _seenAll(current._device, account);
      final accounts = await _registry.read();
      if (!_stillOpen(current)) return;
      state = (state as SessionRecovering).copyWith(accounts: accounts);
      touch();
    } finally {
      _stepEnded(step);
    }
  }

  /// Adds a colleague to this device. Only someone who can add people can
  /// (Grey, 2026-11-25).
  /// [personId] is their id from another phone they already sign in on,
  /// or null for someone new to the team ([PersonId]).
  Future<DeviceAccount> addAccount({
    required String name,
    required String pin,
    required Work work,
    required String confirmPin,
    SecretKind kind = SecretKind.pin,
    String? personId,
  }) async {
    final step = _stepStarted();
    try {
      final current = _requireAddsPeople();
      if (!work.hasARole) throw ArgumentError.value(work, 'work', 'no role');
      _requireGoodPin(pin, kind, name);
      await _confirmBoth(current, confirmPin);
      final id = _personIdOrNew(personId, await _registry.read());
      final account = await _newAccount(
        current._device,
        current.storeKey,
        name,
        pin,
        kind,
        id,
        work,
        savedBy: current.account.personId,
      );
      // Their Practitioner and PractitionerRole go up now, as whoever
      // added them, like any other save (SYNC-PLAN S3).
      _sync?.request();
      await _endBiometricsForSharing(current);
      await _registry.add(account);
      await _recordChange(current, account, AccountChange.added);
      return account;
    } finally {
      _stepEnded(step);
    }
  }

  /// Gives [accountId] a new PIN and lets it sign in again. Only someone who
  /// can add people can
  /// (HL7 TI.1.1-08), and only while signed in, because only then is the
  /// store key held to lock under it. Someone else's PIN set this way is
  /// known to whoever set it, so its owner must choose a new one at their next
  /// sign-in (HL7 TI.1.1-09), and is told (as for recovery, NIST SP
  /// 800-63B-4 §4.2.3).
  Future<void> resetPin({
    required String accountId,
    required String newPin,
    required String confirmPin,
    SecretKind kind = SecretKind.pin,
  }) async {
    final step = _stepStarted();
    try {
      final current = _requireAddsPeople();
      _requireGoodPin(newPin, kind, _nameOf(await _registry.read(), accountId));
      await _confirmBoth(current, confirmPin);
      final own = accountId == current.account.id;
      final account = await _setPin(
        current.storeKey,
        accountId,
        newPin,
        mustChange: !own,
        kind: kind,
      );
      await _recordChange(
        current,
        account,
        own ? AccountChange.ownPin : AccountChange.pinReset,
      );
    } finally {
      _stepEnded(step);
    }
  }

  /// The person signed in chooses a new PIN for themselves. Clears a
  /// required change.
  Future<void> changeOwnPin(
    String newPin, {
    required String confirmPin,
    SecretKind kind = SecretKind.pin,
  }) async {
    final step = _stepStarted();
    try {
      final current = _requireUnlocked();
      _requireGoodPin(newPin, kind, current.account.name);
      await _confirmBoth(current, confirmPin);
      final account = await _setPin(
        current.storeKey,
        current.account.id,
        newPin,
        kind: kind,
      );
      await _recordChange(current, account, AccountChange.ownPin);
    } finally {
      _stepEnded(step);
    }
  }

  /// Gives [accountId] exactly [roles], and the ability to add people or not
  /// as [addsPeople] says. Only someone who can add people can (ACCESS-ROLES
  /// "Roles"). The last who can cannot lose it (people-v1, accepted
  /// 2026-12-13): nobody could add people or set PINs after. Someone whose
  /// PIN has stopped does not count: they cannot sign in.
  /// Nothing is logged when nothing changes.
  ///
  /// Giving a role or the ability to add people asks for both
  /// ([rolesChangeAsksBoth]), so [confirmPin] is needed then; taking them
  /// away does not ask.
  Future<void> setRoles(
    String accountId, {
    required Set<ScarabRole> roles,
    required bool addsPeople,
    String? confirmPin,
  }) async {
    final step = _stepStarted();
    try {
      final current = _requireAddsPeople();
      final accounts = await _registry.read();
      final before = accounts.firstWhere((a) => a.id == accountId);
      if (!addsPeople &&
          before.addsPeople &&
          !hasAnotherWhoAddsPeople(accounts, accountId)) {
        throw const LastWhoAddsPeople();
      }
      if (addsPeople == before.addsPeople &&
          roles.length == before.roles.length &&
          roles.containsAll(before.roles)) {
        return;
      }
      if (rolesChangeAsksBoth(before, roles: roles, addsPeople: addsPeople)) {
        if (confirmPin == null) {
          throw ArgumentError.notNull('confirmPin');
        }
        await _confirmBoth(current, confirmPin);
      }
      // Checked again in the write's own turn: two changes at once could
      // each see the other still able to add people (review of #29).
      final account = await _registry.update(
        accountId,
        (a) =>
            a.copyWith(roles: Set.unmodifiable(roles), addsPeople: addsPeople),
        check: (all) {
          final now = all.firstWhere((a) => a.id == accountId);
          if (!addsPeople &&
              now.addsPeople &&
              !hasAnotherWhoAddsPeople(all, accountId)) {
            throw const LastWhoAddsPeople();
          }
        },
      );
      await _recordChange(current, account, AccountChange.rolesChanged);
    } finally {
      _stepEnded(step);
    }
  }

  /// Whether giving [before] exactly [roles] and [addsPeople] raises what
  /// they can do, and so asks for both (MASWE-0023, "Elevating a user
  /// role").
  static bool rolesChangeAsksBoth(
    DeviceAccount before, {
    required Set<ScarabRole> roles,
    required bool addsPeople,
  }) =>
      (addsPeople && !before.addsPeople) ||
      roles.difference(before.roles).isNotEmpty;

  /// Changes [accountId]'s occupation. Only someone who can add people can.
  Future<void> setOccupation(String accountId, Occupation occupation) async {
    final step = _stepStarted();
    try {
      final current = _requireAddsPeople();
      final before = (await _registry.read()).firstWhere(
        (a) => a.id == accountId,
      );
      if (before.occupation.sameAs(occupation)) return;
      await current._device.savedBy(
        current.account.personId,
        () => _saveRole(
          current._device,
          before.practitionerId,
          occupation,
          before.specialty,
        ),
      );
      // The changed PractitionerRole goes up now, like any other save.
      _sync?.request();
      final account = await _registry.update(
        accountId,
        (a) => a.copyWith(occupation: occupation),
      );
      await _recordChange(current, account, AccountChange.occupationChanged);
    } finally {
      _stepEnded(step);
    }
  }

  /// Changes [accountId]'s specialty, or takes it away (null). Only someone
  /// who can add people can, as for the occupation.
  Future<void> setSpecialty(String accountId, Specialty? specialty) async {
    final step = _stepStarted();
    try {
      final current = _requireAddsPeople();
      final before = (await _registry.read()).firstWhere(
        (a) => a.id == accountId,
      );
      if (before.specialty == specialty) return;
      await current._device.savedBy(
        current.account.personId,
        () => _saveRole(
          current._device,
          before.practitionerId,
          before.occupation,
          specialty,
        ),
      );
      // The changed PractitionerRole goes up now, like any other save.
      _sync?.request();
      final account = await _registry.update(
        accountId,
        (a) => a.copyWith(specialty: () => specialty),
      );
      await _recordChange(current, account, AccountChange.specialtyChanged);
    } finally {
      _stepEnded(step);
    }
  }

  /// Joins this phone to the main server [invitation] names (SCREEN-JOIN):
  /// registers it there with the one-time code and keeps where. Only
  /// someone who can add people can: joining gives the phone the main
  /// server's records, which is setting the phone up (SCREEN-JOIN section 2).
  /// Logged whether or not the main server takes the phone; rethrows what
  /// the join throws. Each request is called off after
  /// [joinDeadlineProvider] (DeviceStore.joinMainServer).
  ///
  /// A lock while it runs (the app sent to the background) does not cut it
  /// off: the main server may already have taken the phone, so the store
  /// stays open until the join has kept the main server and logged the try
  /// ([_close] waits for [_joinUnderWay] before closing it). Review of #27:
  /// closing it under the join left the phone registered there with no
  /// main server kept and nothing logged. One join at a time: a second
  /// while one runs is refused, so the wait covers every join.
  Future<void> joinMainServer(
    DeviceInvitation invitation, {
    required String confirmPin,
  }) async {
    final current = _requireAddsPeople();
    if (_joinUnderWay != null) {
      throw StateError('A join of the main server is already under way');
    }
    // Held from here, before "Verify it's you": a second join asked for
    // during the check is refused too.
    final settled = Completer<void>();
    _joinUnderWay = settled.future;
    try {
      final step = _stepStarted();
      try {
        await _confirmBoth(current, confirmPin);
      } finally {
        _stepEnded(step);
      }
      await _join(current, invitation);
    } finally {
      settled.complete();
      _joinUnderWay = null;
    }
    // Joined: the records go up now. Null once the session locked.
    _sync?.request();
  }

  /// A join of the main server not yet finished, logged and kept.
  Future<void>? _joinUnderWay;

  /// Steps of the open session still running: setting a PIN, adding a
  /// person, turning on fingerprint sign-in, making a recovery code,
  /// changing someone's work. A lock locks the screen at once, but its
  /// close ([_close]) waits for them before it wipes the store key and
  /// closes the store. Review of #27: the lock wiped the key in place at
  /// once, so a PIN set in that moment was locked under a key of zeros and
  /// could not open the store, and the step then wrote to a closed store.
  /// A step finishing after a lock sets no state ([_stillOpen]).
  final List<Completer<void>> _steps = [];

  Completer<void> _stepStarted() {
    final step = Completer<void>();
    _steps.add(step);
    return step;
  }

  void _stepEnded(Completer<void> step) {
    _steps.remove(step);
    step.complete();
  }

  /// The locked screen's list of people read again. Never fails: a list
  /// that cannot be read leaves the one shown.
  Future<void> _relist() async {
    try {
      final accounts = await _registry.read();
      if (state case SessionLocked(:final message)) {
        state = SessionLocked(accounts, message: message);
      }
    } on Object {
      return;
    }
  }

  /// Completes when no step of the session is running. Never fails.
  Future<void> _stepsDone() async {
    while (_steps.isNotEmpty) {
      await _steps.first.future;
    }
  }

  Future<void> _join(
    SessionUnlocked current,
    DeviceInvitation invitation,
  ) async {
    Object? failure;
    try {
      await current._device.joinMainServer(
        invitation,
        deadline: ref.read(joinDeadlineProvider),
      );
    } catch (e) {
      failure = e;
      rethrow;
    } finally {
      await current._device.create(
        SignInAudit.joinedMainServer(
          at: _now(),
          by: AuditPerson.of(current.account),
          deviceId: await _registry.deviceId(),
          mainServer: invitation.mainServer,
          failure: failure?.toString(),
        ),
      );
      touch();
    }
  }

  /// The main server this phone has joined, or null.
  /// Not a step ([_steps]): it is one read, sent before the lock can close
  /// the store, and the store's close waits for this read, as it does not
  /// for others (fhir_store_test "the close waits for a read already sent").
  Future<String?> mainServer() => _requireUnlocked()._device.mainServer();

  /// Writes [change] to [target] as an AuditEvent, which tells everyone
  /// else on the device at their next sign-in; the one who made it needs
  /// no notice of it.
  Future<void> _recordChange(
    SessionUnlocked current,
    DeviceAccount target,
    AccountChange change,
  ) async {
    final event = await current._device.create(
      SignInAudit.changed(
        at: _now(),
        by: AuditPerson.of(current.account),
        target: AuditPerson.of(target),
        deviceId: await _registry.deviceId(),
        change: change,
      ),
    );
    final me = await _registry.update(
      current.account.id,
      (a) => a.copyWith(
        acknowledged: [...a.acknowledged, event.id!.valueString!],
      ),
    );
    if (change == AccountChange.added) await _seenAll(current._device, target);
    if (!_stillOpen(current)) return;
    state = (state as SessionUnlocked).copyWith(account: me);
    touch();
  }

  Future<DeviceAccount> _setPin(
    List<int> storeKey,
    String accountId,
    String newPin, {
    bool mustChange = false,
    SecretKind kind = SecretKind.pin,
  }) async {
    final salt = _randomBytes(16);
    final wrapped = await _pinWrap.wrap(
      storeKey: storeKey,
      pin: PinRules.normalize(newPin, kind),
      salt: salt,
      accountId: accountId,
      params: _kdf,
    );
    final account = (await _registry.read()).firstWhere(
      (a) => a.id == accountId,
    );
    await _putPinCopies(account, wrapped);
    return _registry.update(
      accountId,
      (a) => a.copyWith(
        salt: salt,
        kdf: _kdf,
        failures: 0,
        disabled: false,
        mustChangePin: mustChange,
        secretKind: kind,
      ),
    );
  }

  @override
  void pageShown(ChartPatient patient, String page) {
    final current = _unlockedOrNull();
    if (current == null) return;
    final open = _page;
    if (open != null && open.patient.id == patient.id && open.page == page) {
      return;
    }
    _closePage(current);
    final shown = _OpenPage(patient, page, _now());
    _page = shown;
    _log(current, (at, deviceId) => _pageEntry(current, shown, at, deviceId));
  }

  @override
  void chartClosed(String patientId) {
    final current = state;
    if (current is SessionUnlocked && _page?.patient.id == patientId) {
      _closePage(current);
    }
  }

  /// Whose account the Practitioner record [practitionerId] on this phone
  /// is, by the person id it carries ([PersonId]); null when it is not
  /// one, or no session is open. Read from the phone's own store: the
  /// accounts on the phone are not chart records (the Sync page names
  /// whose account a change is).
  Future<String?> accountOf(String practitionerId) async {
    final current = _unlockedOrNull();
    if (current == null) return null;
    try {
      final r = await current._device.read(
        resourceType: 'Practitioner',
        id: practitionerId,
      );
      if (r is! Practitioner) return null;
      for (final i in r.identifier ?? const <Identifier>[]) {
        if (i.system?.valueString == PersonId.system) {
          return i.value?.valueString;
        }
      }
    } on Object {
      return null;
    }
    return null;
  }

  @override
  void syncShown(List<ChartPatient> patients) {
    final current = _unlockedOrNull();
    if (current == null) return;
    for (final patient in patients) {
      _log(
        current,
        (at, deviceId) => ChartAudit.listShown(
          at: at,
          person: AuditPerson.of(current.account),
          deviceId: deviceId,
          method: _method,
          patient: patient,
          page: ChartAudit.syncPage,
        ),
      );
    }
  }

  @override
  void searched(String resourceType, Map<String, List<String>> parameters) {
    final current = _unlockedOrNull();
    if (current == null) return;
    _log(
      current,
      (at, deviceId) => ChartAudit.searched(
        at: at,
        person: AuditPerson.of(current.account),
        deviceId: deviceId,
        resourceType: resourceType,
        parameters: parameters,
      ),
    );
  }

  /// Logs [refusal]: the store refused the person signed in
  /// (`FhirStore.onRefused`).
  void _refused(AccessRefused refusal) {
    final current = _unlockedOrNull();
    if (current == null) return;
    _log(
      current,
      (at, deviceId) => ChartAudit.refused(
        at: at,
        person: AuditPerson.of(current.account),
        deviceId: deviceId,
        refusal: refusal,
      ),
    );
  }

  /// Completes when every log entry asked for so far is stored.
  Future<void> get logged => _logWrites;

  /// Logs the page on screen as closed, if there is one.
  void _closePage(SessionUnlocked current) {
    final open = _page;
    if (open == null) return;
    _page = null;
    final end = _now();
    _log(
      current,
      (at, deviceId) => _pageEntry(current, open, at, deviceId, end: end),
    );
  }

  AuditEvent _pageEntry(
    SessionUnlocked current,
    _OpenPage page,
    DateTime at,
    String deviceId, {
    DateTime? end,
  }) => ChartAudit.pageShown(
    at: at,
    person: AuditPerson.of(current.account),
    deviceId: deviceId,
    method: _method,
    patient: page.patient,
    page: page.page,
    start: page.start,
    end: end,
  );

  /// Writes [entry] to the store after the writes before it. A failure is
  /// reported as an uncaught error and does not stop the writes after it.
  void _log(
    SessionUnlocked current,
    AuditEvent Function(DateTime at, String deviceId) entry,
  ) {
    final at = _now();
    _logWrites = _logWrites.then((_) async {
      try {
        await current._device.create(entry(at, await _registry.deviceId()));
      } on Object catch (e, s) {
        Zone.current.handleUncaughtError(e, s);
      }
    });
  }

  /// The open session, or null once it is locked or locking: a page can
  /// still be on screen for a moment while the app locks, and once the
  /// store is closing nothing more is written. No screen shows records
  /// otherwise (`fhirStoreProvider` refuses).
  SessionUnlocked? _unlockedOrNull() => switch (state) {
    final SessionUnlocked s when !_locking => s,
    _ => null,
  };

  /// Set while [lock] writes the end of the session.
  var _locking = false;

  /// Records that the person is using the app.
  void touch() {
    if (state is! SessionUnlocked && state is! SessionRecovering) return;
    _lastActivity = _now();
    _schedule();
  }

  /// Locks when the idle or overall limit has passed. Called by the timer
  /// and when the app comes back to the foreground, since a timer does not
  /// run while the phone sleeps.
  Future<void> checkLimits() async {
    // Not while a new recovery code is being made or on screen, as for
    // [lockInBackground]: the old code is already cancelled. No timer is
    // set meanwhile: it would fire at once, over and over. Writing the
    // code down ([recoveryCodeRecorded]) counts as activity: the idle
    // limit starts again from then, and an overall limit passed meanwhile
    // locks at once.
    if (_codePending) return;
    final current = state;
    if (current is SessionRecovering) {
      final now = _now();
      if (now.difference(current.startedAt) >= overallLimit ||
          now.difference(_lastActivity ?? current.startedAt) >= idleLimit) {
        await lock(message: const RecoveryEnded());
      } else {
        _schedule();
      }
      return;
    }
    if (current is! SessionUnlocked) return;
    final now = _now();
    if (now.difference(current.signedInAt) >= overallLimit) {
      await lock(message: SignedOutAfter(overallLimit.inHours));
    } else if (now.difference(_lastActivity ?? current.signedInAt) >=
        idleLimit) {
      await lock(message: LockedIdle(idleLimit.inMinutes));
    } else {
      _schedule();
    }
  }

  /// Opens the session: writes what waited while the store was locked, the
  /// end of a session that was never closed, and this sign-in.
  Future<void> _signIn(
    DeviceAccount account,
    DeviceStore store,
    Uint8List storeKey, {
    String? recoveryCode,
    SignInMethod method = SignInMethod.pin,
    void Function()? marked,
  }) async {
    await _writePending(store);
    // What can fail goes first, and the sign-in is recorded last: a
    // failure after it would leave a sign-in that never opened. The open
    // session is marked just before ([marked]), so a sign-in that fails
    // at the record can take the mark back ([_openThen]).
    final notices = await _unseenNotices(store, account);
    final deviceId = await _registry.deviceId();
    final now = _now();
    await _registry.writeOpenSession(
      OpenSession(accountId: account.id, since: now),
    );
    marked?.call();
    await store.create(
      SignInAudit.signIn(
        at: now,
        person: AuditPerson.of(account),
        deviceId: deviceId,
        outcome: SignInOutcome.success,
        method: method,
      ),
    );
    // From here to the state below nothing waits, so a failure above
    // leaves no sync running ([_openThen]).
    _lastActivity = now;
    _method = method;
    _page = null;
    _locking = false;
    final sync = _sync = _recordsSync(store, account);
    state = SessionUnlocked(
      account: account,
      device: store,
      store: FhirStore(
        device: store,
        personId: account.personId,
        access: Access.of(account.roles),
        onRefused: _refused,
        afterWrite: sync.request,
      ),
      storeKey: storeKey,
      signedInAt: now,
      recoveryCode: recoveryCode,
      notices: notices,
    );
    _opened++;
    sync.request();
    _schedule();
    await _lockIfHidden();
  }

  /// The records sync of the session [account] opens on [store]: with the
  /// main server this phone joined, as [account] alone
  /// (`DeviceStore.syncWithMainServer`; Grey 2026-12-18: a person is synced
  /// only while signed in, and what others saved waits for them). It runs
  /// now, after each save and after a join; the lock ends it ([_lock]).
  RecordsSync _recordsSync(DeviceStore store, DeviceAccount account) {
    final stall = ref.read(syncStallProvider);
    return RecordsSync(
      state: store.syncState,
      person: PhonePerson(id: account.personId, name: account.name),
      start: (person, callOff, shouldStop) async {
        // The record may have come down since without the person id on it.
        await store.savedBy(
          account.personId,
          () => _staffRecordOf(store, account.personId, account.name),
        );
        return store.syncWithMainServer(
          person: person,
          callOff: callOff,
          stall: stall,
          shouldStop: shouldStop,
        );
      },
      record: store.recordSync,
      toSend: store.waitingToSend,
      refusedChanges: store.refusedChanges,
      unreached: () => store.lastSyncUnreached,
      wake: ref.read(networkBackProvider),
      live: ref.read(liveUpdatesProvider)
          ? (person, callOff) =>
                store.live(person: person, callOff: callOff, stall: stall)
          : null,
      watchApprovals: ref.read(liveUpdatesProvider)
          ? (callOff) => store.watchApprovals(callOff: callOff, stall: stall)
          : null,
    );
  }

  /// The records sync of the open session, or null when none is open.
  RecordsSync? _sync;

  /// Where this session's records stand with the main server, for the Sync
  /// screen; null when no session is open.
  ValueListenable<SyncStatus>? get syncStatus => _sync?.status;

  /// Syncs now (the Sync page's Sync now and Try again: every sync tries
  /// each refused change again, fhirant SyncRefusal), and completes once
  /// it has ended. Nothing when no session is open.
  Future<void> syncNow() async {
    await _sync?.sendNow();
  }

  /// Completes once the open session's records sync has nothing running or
  /// due.
  @visibleForTesting
  Future<void> syncIdle() async => _sync?.idle;

  /// Writes the sign-in events that waited in the account list, and the end
  /// of a session the app never closed, then empties the list.
  Future<void> _writePending(DeviceStore store) async {
    final accounts = {for (final a in await _registry.read()) a.id: a};
    final open = await _registry.readOpenSession();
    if (open != null) {
      final a = accounts[open.accountId];
      if (a != null) {
        await store.create(
          SignInAudit.signOut(
            at: _now(),
            person: AuditPerson.of(a),
            deviceId: await _registry.deviceId(),
            ended: SessionEnd.notRecorded,
          ),
        );
      }
      await _registry.writeOpenSession(null);
    }
    for (final e in await _registry.readPending()) {
      final a = accounts[e.accountId];
      if (a == null) continue;
      final biometric =
          e.kind == PendingSignInKind.wrongBiometric ||
          e.kind == PendingSignInKind.biometricStopped;
      await store.create(
        SignInAudit.signIn(
          at: e.at,
          person: AuditPerson.of(a),
          deviceId: await _registry.deviceId(),
          outcome: switch (e.kind) {
            PendingSignInKind.wrongPin => SignInOutcome.wrongPin,
            PendingSignInKind.keyMissing => SignInOutcome.keyMissing,
            PendingSignInKind.pinStopped => SignInOutcome.pinStopped,
            PendingSignInKind.wrongBiometric => SignInOutcome.wrongBiometric,
            PendingSignInKind.biometricStopped =>
              SignInOutcome.biometricStopped,
          },
          method: biometric ? SignInMethod.biometric : _methodOf(a),
        ),
      );
    }
    await _registry.clearPending();
  }

  void _schedule() {
    final DateTime started;
    switch (state) {
      case SessionUnlocked(:final signedInAt):
        started = signedInAt;
      case SessionRecovering(:final startedAt):
        started = startedAt;
      default:
        return;
    }
    final now = _now();
    final idleAt = (_lastActivity ?? now).add(idleLimit);
    final overallAt = started.add(overallLimit);
    final next = idleAt.isBefore(overallAt) ? idleAt : overallAt;
    _timer?.cancel();
    _timer = Timer(next.difference(now), checkLimits);
  }

  /// [given] checked and in its one written form, or a new id when null.
  /// Refused when someone on this phone already has it: one person has one
  /// account per phone.
  static String _personIdOrNew(String? given, List<DeviceAccount> here) {
    if (given == null) return PersonId.generate();
    final id = PersonId.parse(given);
    if (id == null) throw ArgumentError.value(given, 'personId');
    final same = here.where((a) => a.personId == id).firstOrNull;
    if (same != null) throw PersonAlreadyHere(same.name);
    return id;
  }

  /// The person's Practitioner record: the one kept under the id every
  /// phone and the main server give it ([PersonId.practitionerId]), made
  /// with [name] when there never was one.
  ///
  /// One an administrator made without the person id on it gets it, the
  /// rest as they wrote it: the main server counts a record as the person's
  /// own only when it carries the id, as it is written here (fhirant
  /// `wholeHistoryIsOwnBy`), and until then refuses their notes. For the
  /// same reason one deleted since is put back, as it last stood: the
  /// person still writes notes here, and each names them by it. Stopping a
  /// person is the main server's to do by their account, not by this.
  static Future<Practitioner> _staffRecordOf(
    DeviceStore store,
    String personId,
    String name,
  ) async {
    final id = PersonId.practitionerId(personId);
    bool carries(Practitioner p) => (p.identifier ?? const <Identifier>[]).any(
      (i) =>
          i.system?.valueString == PersonId.system &&
          i.value?.valueString == personId,
    );
    Practitioner carrying(Practitioner p) => carries(p)
        ? p
        : p.copyWith(
            identifier: [...?p.identifier, PersonId.identifier(personId)],
          );
    for (var tries = 1; ; tries++) {
      final held = await store.read(resourceType: 'Practitioner', id: id);
      if (held is! Practitioner) {
        final last = (await store.history(
          resourceType: 'Practitioner',
          id: id,
        )).whereType<Practitioner>().lastOrNull;
        return await store.create(
          last != null
              ? carrying(last)
              : Practitioner(
                  id: FhirId(id),
                  identifier: [PersonId.identifier(personId)],
                  active: FhirBoolean(true),
                  name: [HumanName(text: FhirString(name))],
                ),
        ) as Practitioner;
      }
      if (carries(held)) return held;
      try {
        return await store.update(
          carrying(held),
          ifVersion: held.meta?.versionId?.valueString,
        ) as Practitioner;
      } on VersionConflict {
        // A live update brought another version in between: read it.
        if (tries >= 4) rethrow;
      }
    }
  }

  /// The person's PractitionerRole, written or brought up to date: their
  /// occupation in PractitionerRole.code and their specialty, if any, in
  /// PractitionerRole.specialty, for the Practitioner [practitionerId]
  /// (R4B `StructureDefinition-PractitionerRole.json`, the resource's
  /// definition: a set of roles, locations, specialties and services a
  /// practitioner may perform). One per person on this phone; the account
  /// keeps the same two for its log entries. A role already there, from
  /// this phone or another, keeps everything else it holds; only these are
  /// set.
  Future<void> _saveRole(
    DeviceStore store,
    String practitionerId,
    Occupation occupation,
    Specialty? specialty,
  ) async {
    final found = await store.search(
      resourceType: 'PractitionerRole',
      parameters: {
        'practitioner': ['Practitioner/$practitionerId'],
      },
    );
    final json = found.isEmpty
        ? <String, dynamic>{'resourceType': 'PractitionerRole'}
        : found.first.toJson();
    json['active'] = true;
    json['practitioner'] = Reference(
      reference: FhirString('Practitioner/$practitionerId'),
    ).toJson();
    json['code'] = [occupationConcept(occupation).toJson()];
    if (specialty == null) {
      json.remove('specialty');
    } else {
      json['specialty'] = [specialty.toCodeableConcept().toJson()];
    }
    final role = PractitionerRole.fromJson(json);
    if (found.isEmpty) {
      await store.create(role);
    } else {
      await store.update(role);
    }
  }

  Future<DeviceAccount> _newAccount(
    DeviceStore store,
    List<int> storeKey,
    String name,
    String pin,
    SecretKind kind,
    String personId,
    Work work, {
    required String savedBy,
  }) async {
    final practitioner = await store.savedBy(savedBy, () async {
      final p = await _staffRecordOf(store, personId, name);
      await _saveRole(
        store,
        p.id!.valueString!,
        work.occupation,
        work.specialty,
      );
      return p;
    });
    final account = DeviceAccount(
      id: _uuid(),
      name: name,
      practitionerId: practitioner.id!.valueString!,
      personId: personId,
      salt: _randomBytes(16),
      kdf: _kdf,
      roles: Set.unmodifiable(work.roles),
      occupation: work.occupation,
      specialty: work.specialty,
      addsPeople: work.addsPeople,
      secretKind: kind,
    );
    final wrapped = await _pinWrap.wrap(
      storeKey: storeKey,
      pin: PinRules.normalize(pin, kind),
      salt: account.salt,
      accountId: account.id,
      params: account.kdf,
    );
    await _putPinCopies(account, wrapped);
    return account;
  }

  /// A new recovery code, and the store key locked under it in the vault
  /// in place of any old one, which stops working.
  Future<(String, RecoveryRecord)> _lockUnderNewCode(List<int> storeKey) async {
    final code = RecoveryCode.generate();
    final record = RecoveryRecord(salt: _randomBytes(16), kdf: _kdf);
    final wrapped = await _pinWrap.wrap(
      storeKey: storeKey,
      pin: code,
      salt: record.salt,
      accountId: RecoveryRecord.vaultName,
      params: record.kdf,
    );
    await _vault.put(RecoveryRecord.vaultName, wrapped);
    return (code, record);
  }

  /// A person just added has nothing to be told: every security event
  /// already in the store, their own addition among them, is marked seen.
  Future<void> _seenAll(DeviceStore store, DeviceAccount account) async {
    final events = await store.search(
      resourceType: 'AuditEvent',
      parameters: const {
        'type': [RecoveryAudit.typeSearch],
      },
    );
    await _registry.update(
      account.id,
      (a) => a.copyWith(
        acknowledged: [
          ...a.acknowledged,
          for (final e in events) e.id!.valueString!,
        ],
      ),
    );
  }

  /// Recovery events [account] has not been shown, oldest first.
  Future<List<AuditEvent>> _unseenNotices(
    DeviceStore store,
    DeviceAccount account,
  ) async {
    final seen = account.acknowledged.toSet();
    final events = await store.search(
      resourceType: 'AuditEvent',
      parameters: const {
        'type': [RecoveryAudit.typeSearch],
      },
    );
    return [
      for (final e in events.cast<AuditEvent>())
        if (!seen.contains(e.id!.valueString) &&
            !SignInAudit.isJoin(e) &&
            RecoveryAudit.notice(e).kind != RecoveryNoticeKind.ownPin &&
            RecoveryAudit.notice(e).kind != RecoveryNoticeKind.ownSetting)
          e,
    ]..sort((a, b) {
      final byRecorded = a.recorded.valueDateTime!.compareTo(
        b.recorded.valueDateTime!,
      );
      if (byRecorded != 0) return byRecorded;
      // Same instant: the order the store saved them.
      final la = a.meta?.lastUpdated?.valueDateTime;
      final lb = b.meta?.lastUpdated?.valueDateTime;
      return la == null || lb == null ? 0 : la.compareTo(lb);
    });
  }

  /// Stores [account]'s PIN-locked store key twice: for the everyday
  /// sign-in, which asks nothing more, and behind the screen lock, which the
  /// biggest actions open ([_confirmBoth]).
  /// The screen-lock copy first: on Android the sign-in key is made only
  /// once the screen-lock key pair exists (KeyVault.kt, putSignIn), and
  /// that pair is made by KeyVault.prepare at first setup or, if that
  /// failed, by the first screen-lock store.
  ///
  /// The two copies and the account's salt change together or not at all:
  /// a screen-lock copy under the new PIN beside a sign-in copy and a salt
  /// for the old would count every PIN wrong at "Verify it's you", so a
  /// failed second write puts the first back. The sign-in copy, read with
  /// no prompt, holds the same bytes as the screen-lock copy it replaced
  /// (review of the one-prompt change, 2026-12-19).
  Future<void> _putPinCopies(DeviceAccount account, Uint8List wrapped) async {
    final before = await _vault.get(
      account.signInVaultName,
      gate: VaultGate.unlockedPhone,
    );
    await _vault.put(account.vaultName, wrapped);
    try {
      await _vault.put(
        account.signInVaultName,
        wrapped,
        gate: VaultGate.unlockedPhone,
      );
    } on Object {
      if (before == null) {
        await _vault.remove(account.vaultName);
      } else {
        await _vault.put(account.vaultName, before);
      }
      rethrow;
    }
  }

  /// Removes every copy of [account]'s store key from the vault.
  Future<void> _removeKeys(DeviceAccount account) async {
    await _vault.remove(account.signInVaultName);
    await _vault.remove(account.vaultName);
    await _vault.remove(account.biometricVaultName);
  }

  /// The check before one of the biggest actions (class comment, "Actions
  /// that ask for both"): the phone's screen lock opens the person's copy
  /// of the store key behind it, and [pin], their own PIN or password, must
  /// unlock that copy to the store key this session holds. The screen lock
  /// comes first, so a dismissed prompt is not a wrong PIN. A wrong PIN
  /// counts toward the same [maxFailures] as a sign-in, kept on disk before
  /// it is tried; the last one stops the PIN and locks the session. Throws
  /// [StepUpFailed]; nothing is changed then.
  Future<void> _confirmBoth(SessionUnlocked current, String pin) async {
    try {
      await _confirmBothChecked(current, pin);
    } on Object catch (e) {
      // Not confirmed. Left meanwhile: locked as a leaving would have
      // locked it ([lockInBackground] waited for this). Still in view: the
      // limits apply now, from before the action was asked for; a
      // cancelled prompt shows nobody was there, so it is no activity.
      // Neither awaited: a lock waits for the running step this is part of.
      if (_hidden) {
        unawaited(lock(ended: SessionEnd.background));
      } else {
        unawaited(checkLimits());
      }
      switch (e) {
        case VaultCancelled():
          throw const StepUpFailed(null);
        case VaultKeyInvalidated():
          throw const StepUpFailed(VaultKeyGone());
        case VaultFailure(:final message):
          throw StepUpFailed(VaultFailed(message));
      }
      rethrow;
    }
    // Confirmed, but left meanwhile: the action goes on, then the session
    // locks (a lock waits for it). Not for a recovery code, which stays on
    // screen until written down, as one made while away does.
    if (_hidden && _codesBeingMade == 0) {
      unawaited(lock(ended: SessionEnd.background));
    }
  }

  Future<void> _confirmBothChecked(SessionUnlocked current, String pin) async {
    var account = current.account;
    final Uint8List? wrapped;
    _askingPhone++;
    try {
      wrapped = await _vault.get(account.vaultName, verify: true);
    } finally {
      _askingPhone--;
    }
    // The screen lock confirmed: someone is here. No timer was set while
    // the prompt was up ([checkLimits]); this sets it again.
    touch();
    if (wrapped == null) throw const StepUpFailed(VaultKeyGone());
    account = await _registry.update(
      account.id,
      (a) => a.copyWith(failures: a.failures + 1),
    );
    final key = await _pinWrap.unwrap(
      params: account.kdf,
      wrapped: wrapped,
      pin: PinRules.normalize(pin, account.secretKind),
      salt: account.salt,
      accountId: account.id,
    );
    if (key != null && _sameBytes(key, current.storeKey)) {
      await _registry.update(account.id, (a) => a.copyWith(failures: 0));
      return;
    }
    final stopped = account.failures >= maxFailures;
    // Written to the log at the next sign-in, as a wrong sign-in PIN is.
    await _registry.addPending(
      PendingSignInEvent(
        kind: stopped
            ? PendingSignInKind.pinStopped
            : PendingSignInKind.wrongPin,
        accountId: account.id,
        at: _now(),
      ),
    );
    if (!stopped) {
      throw StepUpFailed(
        WrongPin(maxFailures - account.failures, kind: account.secretKind),
      );
    }
    await _removeKeys(account);
    await _registry.update(
      account.id,
      (a) => a.copyWith(disabled: true, biometric: false),
    );
    final message = PinStopped(
      account.name,
      maxFailures,
      kind: account.secretKind,
    );
    // Not awaited: a lock waits for the running step this is part of.
    unawaited(lock(message: message));
    throw StepUpFailed(message);
  }

  static bool _sameBytes(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a[i] ^ b[i];
    }
    return diff == 0;
  }

  /// Reads [name] from the vault. On a vault error, puts the reason on the
  /// locked screen and returns ok false.
  Future<(bool, Uint8List?)> _vaultGet(
    SessionLocked current,
    String name, {
    VaultGate gate = VaultGate.screenLock,
  }) async {
    try {
      return (true, await _vault.get(name, gate: gate));
    } on VaultCancelled {
      state = current.withMessage(const ScreenLockNotConfirmed());
    } on VaultKeyInvalidated {
      state = current.withMessage(const VaultKeyGone());
    } on VaultFailure catch (e) {
      state = current.withMessage(VaultFailed(e.message));
    }
    return (false, null);
  }

  SessionRecovering _requireRecovering() {
    final current = state;
    if (current is! SessionRecovering) {
      throw StateError('Only a recovery session can do this');
    }
    return current;
  }

  SessionUnlocked _requireAddsPeople() {
    final current = _requireUnlocked();
    if (!current.account.addsPeople) {
      throw StateError(
        'Only someone who can add people on this device can do this',
      );
    }
    return current;
  }

  SessionUnlocked _requireUnlocked() {
    final current = state;
    if (current is! SessionUnlocked) {
      throw StateError('Only someone signed in can do this');
    }
    return current;
  }

  void _requireGoodPin(String pin, SecretKind kind, String? name) {
    final problem = _rules.check(pin, kind: kind, name: name);
    if (problem != null) {
      throw ArgumentError.value('****', 'pin', problem.name);
    }
  }

  static String? _nameOf(List<DeviceAccount> accounts, String id) =>
      accounts.where((a) => a.id == id).firstOrNull?.name;

  static final _random = Random.secure();

  static Uint8List _randomBytes(int n) =>
      Uint8List.fromList(List<int>.generate(n, (_) => _random.nextInt(256)));

  static String _uuid() {
    final b = _randomBytes(16);
    b[6] = (b[6] & 0x0f) | 0x40;
    b[8] = (b[8] & 0x3f) | 0x80;
    final h = b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
    return '${h.substring(0, 8)}-${h.substring(8, 12)}-'
        '${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20)}';
  }
}

/// Whether someone other than [accountId] can add people and can sign in.
bool hasAnotherWhoAddsPeople(List<DeviceAccount> accounts, String accountId) =>
    accounts.any((a) => a.id != accountId && a.addsPeople && !a.disabled);

/// Taking the ability to add people from the only one on the phone who has
/// it and can sign in.
class LastWhoAddsPeople implements Exception {
  const LastWhoAddsPeople();

  @override
  String toString() => 'LastWhoAddsPeople';
}

/// The person being added already has an account on this phone, under
/// [name]: one person has one account per phone.
class PersonAlreadyHere implements Exception {
  const PersonAlreadyHere(this.name);

  final String name;

  @override
  String toString() => 'PersonAlreadyHere($name)';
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
  final SessionMessage? message;

  SessionLocked withMessage(SessionMessage message) =>
      SessionLocked(accounts, message: message);
}

/// Signed in; the store is open.
class SessionUnlocked extends SessionState {
  const SessionUnlocked({
    required this.account,
    required this._device,
    required this.store,
    required this.storeKey,
    required this.signedInAt,
    this.recoveryCode,
    this.notices = const [],
  });

  final DeviceStore _device;

  final DeviceAccount account;

  /// The record as [account] may see it: what screens read and write.
  final FhirStore store;

  /// The store with no checks, for tests that read the log. Nothing in the
  /// app reads it outside this file (`store_boundary_test`).
  @visibleForTesting
  DeviceStore get deviceStore => _device;

  /// Held only while signed in; zeroed at lock.
  final Uint8List storeKey;
  final DateTime signedInAt;

  /// A new recovery code to show once, until it is written down.
  final String? recoveryCode;

  /// Recovery events this person has not yet been shown.
  final List<AuditEvent> notices;

  /// With [account] changed, [store] checks against its roles at once.
  SessionUnlocked copyWith({
    DeviceAccount? account,
    String? recoveryCode,
    bool clearRecoveryCode = false,
    List<AuditEvent>? notices,
  }) => SessionUnlocked(
    account: account ?? this.account,
    device: _device,
    store: account == null
        ? store
        : FhirStore(
            device: _device,
            personId: account.personId,
            access: Access.of(account.roles),
            onRefused: store.onRefused,
            afterWrite: store.afterWrite,
          ),
    storeKey: storeKey,
    signedInAt: signedInAt,
    recoveryCode: clearRecoveryCode ? null : recoveryCode ?? this.recoveryCode,
    notices: notices ?? this.notices,
  );
}

/// Opened with the recovery code. The store is open, but the only things
/// allowed are a new PIN for someone or a new person (EMERGENCY-ACCESS.md).
class SessionRecovering extends SessionState {
  const SessionRecovering({
    required this.accounts,
    required this._device,
    required this.storeKey,
    required this.startedAt,
    this.recoveryCode,
  });

  final List<DeviceAccount> accounts;

  /// Recovery opens no chart, so there is no checked store: only the
  /// session writes here.
  final DeviceStore _device;

  /// The store with no checks, for tests that read the log.
  @visibleForTesting
  DeviceStore get deviceStore => _device;

  /// Held only during the session; zeroed when it ends.
  final Uint8List storeKey;
  final DateTime startedAt;

  /// The code that replaced the one just used, shown until written down.
  final String? recoveryCode;

  SessionRecovering copyWith({
    List<DeviceAccount>? accounts,
    bool clearRecoveryCode = false,
  }) => SessionRecovering(
    accounts: accounts ?? this.accounts,
    device: _device,
    storeKey: storeKey,
    startedAt: startedAt,
    recoveryCode: clearRecoveryCode ? null : recoveryCode,
  );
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

/// Whether this build may offer fingerprint or face sign-in. On unless the
/// organisation building the app turns it off with
/// `--dart-define=SCARAB_BIOMETRICS=false` (Grey, 2026-11-29: "its standard
/// to allow biometrics, and we could allow an organization to turn it off").
final biometricsAllowedProvider = Provider<bool>(
  (ref) => const bool.fromEnvironment('SCARAB_BIOMETRICS', defaultValue: true),
);

/// The Argon2id settings for new and reset PINs.
final kdfParamsProvider = Provider<KdfParams>(
  (ref) => KdfParams.owaspMinimum,
);

final clockProvider = Provider<DateTime Function()>((ref) => DateTime.now);

/// How long each request of a join of the main server may take before it
/// is called off (SessionController.joinMainServer). Shorter in tests.
final joinDeadlineProvider = Provider<Duration>(
  (ref) => const Duration(seconds: 30),
);

/// Whether the signed-in person's waiting changes can be sent before
/// Lock, which picks the words and buttons of its question (Miami screens'
/// Lock dialog, 2026-12-18).
enum SendReach {
  /// "Send, then lock" is offered.
  connected,

  /// The phone has no network.
  noNetwork,
}

/// Whether the records sync opens live updates from the main server
/// (SYNC-PLAN F2). Off only in widget tests of other screens, whose fake
/// clock cannot carry a live socket (their timers outlive the test).
final liveUpdatesProvider = Provider<bool>((ref) => true);

/// How long the records sync waits on the main server with nothing
/// coming before it calls the request off, ending the sync with that
/// reason (DeviceStore.syncWithMainServer). A body is given more time as
/// it is longer. Unmeasured: OkHttp's read and write timeouts, the same
/// kind of limit, are 10 s each by default (OkHttpClient.Builder); a
/// field link may be slower.
final syncStallProvider = Provider<Duration>(
  (ref) => const Duration(seconds: 30),
);

final sessionProvider = NotifierProvider<SessionController, SessionState>(
  SessionController.new,
);

/// Where screens report what they showed: the session, which writes it to
/// the log ([ChartAudit]). Tests of a screen alone stand in a recorder.
final chartLogProvider = Provider<ChartLog>(
  (ref) => ref.watch(sessionProvider.notifier),
);

/// A chart page on screen since [start].
class _OpenPage {
  _OpenPage(this.patient, this.page, this.start);

  final ChartPatient patient;
  final String page;
  final DateTime start;
}

/// What the people screen can say about fingerprint or face sign-in.
enum BiometricOffer {
  /// It can be turned on.
  offered,

  /// The organisation turned it off in this build.
  turnedOff,

  /// More than one person signs in on this phone.
  sharedDevice,

  /// No fingerprint or face is set up in the phone's settings yet.
  notEnrolled,

  /// The phone has no strong fingerprint or face sensor.
  noSensor,
}

/// What [SessionController._lock] did: whether it started a close of the
/// store, and why the account list could not be read, when it could not.
typedef _Locked = ({bool closing, Object? readFailure, StackTrace? readTrace});
