import 'package:scarab/core/security/pin_rules.dart';
import 'package:scarab/core/security/session_message.dart';
import 'package:scarab/l10n/l10n.dart';

/// [m] in the reader's language. [alone]: nobody else on the phone who can
/// add people can sign in, so a stopped PIN can only be undone with the
/// recovery code (Grey 2026-12-14: on a phone with one person nothing names
/// the ability to add people).
String sessionMessageText(
  AppLocalizations l10n,
  SessionMessage m, {
  bool alone = false,
}) => switch (m) {
  WrongPin(:final left, kind: SecretKind.password) => l10n.msgWrongPassword(
    left,
  ),
  WrongPin(:final left) => l10n.msgWrongPin(left),
  PinStopped(:final name, :final tries, kind: SecretKind.password) =>
    alone
        ? l10n.msgPasswordStoppedAlone(name, tries)
        : l10n.msgPasswordStopped(name, tries),
  PinStopped(:final name, :final tries) =>
    alone
        ? l10n.msgPinStoppedAlone(name, tries)
        : l10n.msgPinStopped(name, tries),
  PinKeyMissing(:final name, kind: SecretKind.password) =>
    alone
        ? l10n.msgPasswordKeyMissingAlone(name)
        : l10n.msgPasswordKeyMissing(name),
  PinKeyMissing(:final name) =>
    alone ? l10n.msgPinKeyMissingAlone(name) : l10n.msgPinKeyMissing(name),
  RecoveryCodeMalformed(:final length) => l10n.msgRecoveryCodeMalformed(
    length,
  ),
  NoRecoveryCode() => l10n.msgNoRecoveryCode,
  WrongRecoveryCode(:final left) => l10n.msgWrongRecoveryCode(left),
  RecoveryCodeStopped(:final tries) => l10n.msgRecoveryCodeStopped(tries),
  RecoveryKeyMissing() => l10n.msgRecoveryKeyMissing,
  StoreUnopened() => l10n.msgStoreUnopened,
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
