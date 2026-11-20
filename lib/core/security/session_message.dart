/// Why the last sign-in or recovery attempt failed, or why the app locked.
///
/// The session says what happened; the screen says it in the reader's
/// language (bumblebee ADR-015: no language is built into the code).
sealed class SessionMessage {
  const SessionMessage();
}

/// A wrong PIN; [left] tries remain before the PIN stops working.
class WrongPin extends SessionMessage {
  const WrongPin(this.left);
  final int left;
}

/// [name]'s PIN stopped working after [tries] wrong ones.
class PinStopped extends SessionMessage {
  const PinStopped(this.name, this.tries);
  final String name;
  final int tries;
}

/// The text typed cannot be a recovery code: it is not [length] letters and
/// digits.
class RecoveryCodeMalformed extends SessionMessage {
  const RecoveryCodeMalformed(this.length);
  final int length;
}

/// The device was set up before recovery codes, or none was made.
class NoRecoveryCode extends SessionMessage {
  const NoRecoveryCode();
}

/// A wrong recovery code; [left] tries remain.
class WrongRecoveryCode extends SessionMessage {
  const WrongRecoveryCode(this.left);
  final int left;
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
