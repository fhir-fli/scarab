import 'package:scarab/core/security/pin_rules.dart';

/// Why the last sign-in or recovery attempt failed, or why the app locked.
///
/// The session says what happened; the screen says it in the reader's
/// language (bumblebee ADR-015: no language is built into the code).
sealed class SessionMessage {
  const SessionMessage();
}

/// A wrong PIN or password; [left] tries remain before it stops working.
class WrongPin extends SessionMessage {
  const WrongPin(this.left, {this.kind = SecretKind.pin});
  final int left;
  final SecretKind kind;
}

/// [name]'s PIN or password stopped working after [tries] wrong ones.
class PinStopped extends SessionMessage {
  const PinStopped(this.name, this.tries, {this.kind = SecretKind.pin});
  final String name;
  final int tries;
  final SecretKind kind;
}

/// The text typed cannot be a recovery code: it is not [length] letters and
/// digits.
class RecoveryCodeMalformed extends SessionMessage {
  const RecoveryCodeMalformed(this.length);
  final int length;
}

/// No recovery code record is kept on this device.
class NoRecoveryCode extends SessionMessage {
  const NoRecoveryCode();
}

/// This phone no longer holds the key [name]'s PIN or password opens, with
/// fewer than the limit of wrong tries made: no wrong try caused it. Seen
/// when the account list came back without its keys (an iPhone backup
/// restored on another phone; the keys never leave the phone they were
/// made on). The recovery code, or a new PIN set by someone who can add
/// people, still works.
class PinKeyMissing extends SessionMessage {
  const PinKeyMissing(this.name, {this.kind = SecretKind.pin});
  final String name;
  final SecretKind kind;
}

/// The PIN, password, fingerprint or recovery code was right, but the
/// records on this phone could not be opened: the store file is damaged,
/// the disk is full, or the key does not open it. Nothing was counted as a
/// wrong try, and a recovery code still works. Before this, the failure
/// went unhandled and the sign-in screen stayed disabled with no message
/// (Pixel 7, 2026-12-24).
class StoreUnopened extends SessionMessage {
  const StoreUnopened();
}

/// A wrong recovery code; [left] tries remain.
class WrongRecoveryCode extends SessionMessage {
  const WrongRecoveryCode(this.left);
  final int left;
}

/// This phone no longer holds the key the recovery code opens, with fewer
/// than the limit of wrong codes tried: no wrong code caused it.
class RecoveryKeyMissing extends SessionMessage {
  const RecoveryKeyMissing();
}

/// The recovery code stopped working after [tries] wrong ones.
class RecoveryCodeStopped extends SessionMessage {
  const RecoveryCodeStopped(this.tries);
  final int tries;
}

/// A recovery session reached its time limit.
class RecoveryEnded extends SessionMessage {
  const RecoveryEnded();
}

/// Someone finished a recovery session.
class RecoveryFinished extends SessionMessage {
  const RecoveryFinished();
}

/// Signed out at the overall limit of [hours].
class SignedOutAfter extends SessionMessage {
  const SignedOutAfter(this.hours);
  final int hours;
}

/// Locked after [minutes] without use.
class LockedIdle extends SessionMessage {
  const LockedIdle(this.minutes);
  final int minutes;
}

/// The phone asked for its screen lock and it was not given.
class ScreenLockNotConfirmed extends SessionMessage {
  const ScreenLockNotConfirmed();
}

/// The phone's screen lock was removed or reset, so the vault key is gone.
class VaultKeyGone extends SessionMessage {
  const VaultKeyGone();
}

/// The phone's key store failed; [detail] is the platform's own text, shown
/// as it came.
class VaultFailed extends SessionMessage {
  const VaultFailed(this.detail);
  final String detail;
}

/// A fingerprint or face was not matched; [left] tries remain before the
/// PIN or password is needed.
class WrongBiometric extends SessionMessage {
  const WrongBiometric(this.left);
  final int left;
}

/// Too many fingerprints or faces not matched: the PIN or password is
/// needed this time.
class BiometricTooManyTries extends SessionMessage {
  const BiometricTooManyTries();
}

/// The fingerprints or faces on the phone changed, so fingerprint or face
/// sign-in was turned off.
class BiometricChanged extends SessionMessage {
  const BiometricChanged();
}

/// Thrown by one of the biggest actions (SessionController, "Actions that
/// ask for both") when the phone's screen lock and the person's own PIN or
/// password were not both given. Nothing was changed. [message] says why;
/// null means the person cancelled the phone's prompt, which shows nothing.
class StepUpFailed implements Exception {
  const StepUpFailed(this.message);
  final SessionMessage? message;

  @override
  String toString() => 'StepUpFailed($message)';
}
