import 'package:fhir_r4/fhir_r4.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scarab/core/security/account_registry.dart';
import 'package:scarab/core/security/recovery_audit.dart';
import 'package:scarab/core/security/recovery_code.dart';
import 'package:scarab/core/security/session.dart';
import 'package:scarab/features/auth/screens/sign_in_screens.dart';

/// Shows a new recovery code once. It goes away only when the person types
/// its last four characters back, which shows it was written down.
class RecoveryCodeScreen extends ConsumerStatefulWidget {
  const RecoveryCodeScreen({required this.code, super.key});

  final String code;

  @override
  ConsumerState<RecoveryCodeScreen> createState() => _RecoveryCodeState();
}

class _RecoveryCodeState extends ConsumerState<RecoveryCodeScreen> {
  final _check = TextEditingController();

  @override
  void dispose() {
    _check.dispose();
    super.dispose();
  }

  String get _lastGroup =>
      widget.code.substring(widget.code.length - 4, widget.code.length);

  bool get _matches =>
      _check.text
          .trim()
          .toUpperCase()
          .replaceAll('0', 'O')
          .replaceAll(
            '1',
            'I',
          ) ==
      _lastGroup;

  @override
  Widget build(BuildContext context) => SignInFrame(
    children: [
      signInTitle(context, 'Write down the recovery code'),
      const SizedBox(height: 12),
      const Text(
        'If nobody can sign in on this phone, this code is the only way '
        'back to its records. Write it on paper and give it to your '
        'supervisor. Keep it away from the phone. It is shown only now.',
        textAlign: TextAlign.center,
      ),
      const SizedBox(height: 16),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: SelectableText(
            RecoveryCode.format(widget.code),
            key: const ValueKey('recovery-code'),
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.titleLarge?.copyWith(
              fontFamily: 'monospace',
              letterSpacing: 1.5,
            ),
          ),
        ),
      ),
      const SizedBox(height: 16),
      TextField(
        key: const ValueKey('recovery-code-check'),
        controller: _check,
        onChanged: (_) => setState(() {}),
        textCapitalization: TextCapitalization.characters,
        autocorrect: false,
        enableSuggestions: false,
        decoration: const InputDecoration(
          labelText: 'Type the last 4 characters from your paper',
        ),
      ),
      const SizedBox(height: 16),
      FilledButton(
        key: const ValueKey('recovery-code-recorded'),
        onPressed: _matches
            ? () => ref.read(sessionProvider.notifier).recoveryCodeRecorded()
            : null,
        child: const Text('I have written it down'),
      ),
    ],
  );
}

/// Recovery events this person has not seen: each use or replacement of
/// the recovery code since they last signed in.
class RecoveryNoticesScreen extends ConsumerWidget {
  const RecoveryNoticesScreen({required this.notices, super.key});

  final List<AuditEvent> notices;

  @override
  Widget build(BuildContext context, WidgetRef ref) => SignInFrame(
    children: [
      signInTitle(context, 'The recovery code was used'),
      const SizedBox(height: 12),
      const Text(
        'Since you last signed in, on this phone:',
        textAlign: TextAlign.center,
      ),
      const SizedBox(height: 8),
      for (final n in notices)
        Card(
          child: ListTile(
            leading: const Icon(Icons.warning_amber_outlined),
            title: Text(RecoveryAudit.describe(n)),
          ),
        ),
      const SizedBox(height: 8),
      const Text(
        'If you do not know why, tell your supervisor.',
        textAlign: TextAlign.center,
      ),
      const SizedBox(height: 16),
      FilledButton(
        key: const ValueKey('recovery-notices-read'),
        onPressed: () =>
            ref.read(sessionProvider.notifier).acknowledgeNotices(),
        child: const Text('I have read this'),
      ),
    ],
  );
}

/// Typing the recovery code on the sign-in screen.
class RecoveryEntry extends ConsumerStatefulWidget {
  const RecoveryEntry({
    required this.onTry,
    required this.onCancel,
    super.key,
  });

  /// Called as a code is submitted, before the session answers.
  final VoidCallback onTry;
  final VoidCallback onCancel;

  @override
  ConsumerState<RecoveryEntry> createState() => _RecoveryEntryState();
}

class _RecoveryEntryState extends ConsumerState<RecoveryEntry> {
  final _code = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    widget.onTry();
    setState(() => _busy = true);
    await ref.read(sessionProvider.notifier).recover(_code.text);
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const Text(
        'Use this only when nobody can sign in. Every person on this phone '
        'will be told it was used.',
        textAlign: TextAlign.center,
      ),
      const SizedBox(height: 12),
      TextField(
        key: const ValueKey('recovery-code-entry'),
        controller: _code,
        enabled: !_busy,
        textCapitalization: TextCapitalization.characters,
        autocorrect: false,
        enableSuggestions: false,
        decoration: const InputDecoration(labelText: 'Recovery code'),
      ),
      const SizedBox(height: 16),
      FilledButton(
        key: const ValueKey('recovery-code-submit'),
        onPressed: _busy ? null : _submit,
        child: const Text('Open with the code'),
      ),
      TextButton(
        onPressed: _busy ? null : widget.onCancel,
        child: const Text('Back to sign in'),
      ),
    ],
  );
}

/// A recovery session: first the new code, then a new PIN for someone or a
/// new person. Nothing else on the phone can be reached from here.
class RecoveryScreen extends ConsumerWidget {
  const RecoveryScreen({required this.session, super.key});

  final SessionRecovering session;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final code = session.recoveryCode;
    if (code != null) return RecoveryCodeScreen(code: code);
    final ctl = ref.read(sessionProvider.notifier);
    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: false,
        title: const Text('Recovery'),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text(
            'Set a new PIN for someone, or add a person. Then finish, and '
            'sign in as usual.',
          ),
          const SizedBox(height: 8),
          for (final a in session.accounts)
            Card(
              child: ListTile(
                title: Text(a.name),
                subtitle: Text(_status(a)),
                trailing: TextButton(
                  key: ValueKey('recovery-set-pin-${a.id}'),
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => ResetPinScreen(
                        account: a,
                        onReset: (pin) =>
                            ctl.recoverySetPin(accountId: a.id, newPin: pin),
                      ),
                    ),
                  ),
                  child: const Text('Set new PIN'),
                ),
              ),
            ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            key: const ValueKey('recovery-add-person'),
            icon: const Icon(Icons.person_add_alt),
            label: const Text('Add a person'),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => AddPersonScreen(
                  onAdd: (name, pin) =>
                      ctl.recoveryAddAccount(name: name, pin: pin),
                ),
              ),
            ),
          ),
          const SizedBox(height: 16),
          FilledButton(
            key: const ValueKey('recovery-finish'),
            onPressed: () => ctl.lock(
              message: 'Recovery finished. Sign in with your PIN.',
            ),
            child: const Text('Finish'),
          ),
        ],
      ),
    );
  }

  static String _status(DeviceAccount a) => a.disabled
      ? 'PIN stopped after too many wrong tries'
      : a.failures > 0
      ? '${a.failures} wrong PIN tries'
      : 'Can sign in';
}
