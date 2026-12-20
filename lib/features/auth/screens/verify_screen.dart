import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scarab/core/security/pin_rules.dart';
import 'package:scarab/core/security/session.dart';
import 'package:scarab/features/auth/session_message_text.dart';
import 'package:scarab/features/auth/widgets/password_field.dart';
import 'package:scarab/features/auth/widgets/pin_pad.dart';
import 'package:scarab/l10n/l10n.dart';

/// Shows "Verify it's you" before one of the biggest actions
/// (SessionController, "Actions that ask for both"), then runs [action]
/// with the PIN or password the person enters. [action] makes the phone ask
/// for its screen lock, then checks the PIN.
///
/// Returns true when [action] finished, false when the person closed the
/// screen, cancelled the phone's prompt, or their PIN stopped. An error of
/// [action] other than [StepUpFailed] is thrown on to the caller, after the
/// screen has closed, as it was before this step existed.
///
/// Layout and words: Miami screens, 2026-12-19. A full screen, not a
/// dialog (the pad does not fit a dialog at 360x640 with 200% text); the
/// sign-in screen's pad; [reason] names the action under the title, as
/// Google's and Apple's checks do; a cancelled phone prompt goes straight
/// back with nothing shown.
Future<bool> verifyItsYou(
  BuildContext context, {
  required String reason,
  required Future<void> Function(String pin) action,
}) async {
  final result = await Navigator.of(context).push<Object>(
    MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => VerifyScreen(reason: reason, action: action),
    ),
  );
  if (result is _ActionError) {
    Error.throwWithStackTrace(result.error, result.stack);
  }
  return result == true;
}

class _ActionError {
  const _ActionError(this.error, this.stack);
  final Object error;
  final StackTrace stack;
}

/// The "Verify it's you" screen: see [verifyItsYou].
class VerifyScreen extends ConsumerStatefulWidget {
  const VerifyScreen({required this.reason, required this.action, super.key});

  final String reason;
  final Future<void> Function(String pin) action;

  @override
  ConsumerState<VerifyScreen> createState() => _VerifyState();
}

class _VerifyState extends ConsumerState<VerifyScreen> {
  bool _busy = false;
  String? _error;

  Future<void> _submit(String pin) async {
    final l10n = context.l10n;
    final navigator = Navigator.of(context);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.action(pin);
      if (mounted) navigator.pop(true);
    } on StepUpFailed catch (e) {
      if (!mounted) return;
      switch (e.message) {
        // Cancelled the phone's prompt: their choice, so nothing is shown.
        case null:
          navigator.pop(false);
        // The session is locking; the locked screen says why.
        case PinStopped():
          navigator.pop(false);
        case final WrongPin m:
          setState(() {
            _busy = false;
            _error = sessionMessageText(l10n, m);
          });
        case _:
          setState(() {
            _busy = false;
            _error = l10n.verifyPhoneFailed;
          });
      }
    } on Object catch (e, stack) {
      if (mounted) navigator.pop(_ActionError(e, stack));
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final session = ref.watch(sessionProvider);
    final password =
        session is SessionUnlocked &&
        session.account.secretKind == SecretKind.password;
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          key: const ValueKey('verify-close'),
          icon: const Icon(Icons.close),
          tooltip: l10n.verifyClose,
          onPressed: _busy ? null : () => Navigator.of(context).pop(false),
        ),
        title: Text(l10n.verifyTitle),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    widget.reason,
                    key: const ValueKey('verify-reason'),
                    style: theme.textTheme.titleMedium,
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 16),
                  Text(
                    password ? l10n.verifyEnterPassword : l10n.verifyEnterPin,
                    style: theme.textTheme.bodyLarge,
                    textAlign: TextAlign.center,
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      _error!,
                      key: const ValueKey('verify-error'),
                      style: TextStyle(color: theme.colorScheme.error),
                      textAlign: TextAlign.center,
                    ),
                  ],
                  const SizedBox(height: 16),
                  if (password)
                    PasswordField(
                      onSubmit: _submit,
                      busy: _busy,
                      submitLabel: l10n.verifyContinue,
                    )
                  else
                    Center(
                      child: PinPad(onSubmit: _submit, busy: _busy),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
