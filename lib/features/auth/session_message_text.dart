import 'package:scarab/core/security/pin_rules.dart';
import 'package:scarab/core/security/session_message.dart';
import 'package:scarab/l10n/l10n.dart';

/// [m] in the reader's language.
String sessionMessageText(AppLocalizations l10n, SessionMessage m) =>
    switch (m) {
      WrongPin(:final left, kind: SecretKind.password) => l10n.msgWrongPassword(
        left,
      ),
      WrongPin(:final left) => l10n.msgWrongPin(left),
      PinStopped(:final name, :final tries, kind: SecretKind.password) =>
        l10n.msgPasswordStopped(name, tries),
      PinStopped(:final name, :final tries) => l10n.msgPinStopped(name, tries),
      RecoveryCodeMalformed(:final length) => l10n.msgRecoveryCodeMalformed(
        length,
      ),
      NoRecoveryCode() => l10n.msgNoRecoveryCode,
      WrongRecoveryCode(:final left) => l10n.msgWrongRecoveryCode(left),
      RecoveryCodeStopped(:final tries) => l10n.msgRecoveryCodeStopped(tries),
      RecoveryEnded() => l10n.msgRecoveryEnded,
      RecoveryFinished() => l10n.msgRecoveryFinished,
      SignedOutAfter(:final hours) => l10n.msgSignedOutAfter(hours),
      LockedIdle(:final minutes) => l10n.msgLockedIdle(minutes),
      ScreenLockNotConfirmed() => l10n.msgScreenLockNotConfirmed,
      VaultKeyGone() => l10n.msgVaultKeyGone,
      VaultFailed(:final detail) => l10n.msgVaultFailed(detail),
      WrongBiometric(:final left) => l10n.msgWrongBiometric(left),
      BiometricTooManyTries() => l10n.msgBiometricTooMany,
      BiometricChanged() => l10n.msgBiometricChanged,
    };
