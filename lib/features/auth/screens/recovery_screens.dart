import 'package:fhir_r4/fhir_r4.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:material_ui/material_ui.dart';
import 'package:scarab/core/security/account_registry.dart';
import 'package:scarab/core/security/recovery_audit.dart';
import 'package:scarab/core/security/recovery_code.dart';
import 'package:scarab/core/security/session.dart';
import 'package:scarab/features/auth/screens/sign_in_screens.dart';
import 'package:scarab/l10n/l10n.dart';
import 'package:scarab/shared/widgets/text_menu.dart';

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

  static const _checkLength = 4;

  String get _lastGroup => widget.code.substring(
    widget.code.length - _checkLength,
    widget.code.length,
  );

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
      signInTitle(context, context.l10n.recoveryWriteTitle),
      const SizedBox(height: 12),
      Text(context.l10n.recoveryWriteBody, textAlign: TextAlign.center),
      const SizedBox(height: 16),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: SelectableText(
            contextMenuBuilder: recoveryCodeMenu,
            RecoveryCode.format(widget.code),
            key: const ValueKey('recovery-code'),
            textAlign: TextAlign.center,
            // Latin letters and digits, read left to right in every
            // language.
            textDirection: TextDirection.ltr,
            style: Theme.of(context).textTheme.titleLarge?.copyWith(
              fontFamily: 'monospace',
              letterSpacing: 1.5,
            ),
          ),
        ),
      ),
      const SizedBox(height: 16),
      TextField(
        autofillHints: null,
        contextMenuBuilder: scarabTextMenu,
        key: const ValueKey('recovery-code-check'),
        controller: _check,
        onChanged: (_) => setState(() {}),
        textCapitalization: TextCapitalization.characters,
        autocorrect: false,
        enableSuggestions: false,
        textDirection: TextDirection.ltr,
        decoration: InputDecoration(
          labelText: context.l10n.recoveryWriteCheck(_checkLength),
        ),
      ),
      const SizedBox(height: 16),
      FilledButton(
        key: const ValueKey('recovery-code-recorded'),
        onPressed: _matches
            ? () => ref.read(sessionProvider.notifier).recoveryCodeRecorded()
            : null,
        child: Text(context.l10n.recoveryWriteDone),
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
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    return SignInFrame(
      children: [
        signInTitle(context, l10n.noticesTitle),
        const SizedBox(height: 12),
        Text(l10n.noticesSince, textAlign: TextAlign.center),
        const SizedBox(height: 8),
        for (final n in notices)
          Card(
            child: ListTile(
              leading: const Icon(Icons.warning_amber_outlined),
              title: Text(
                noticeText(l10n, RecoveryAudit.notice(n)),
              ),
            ),
          ),
        const SizedBox(height: 8),
        Text(l10n.noticesTellSupervisor, textAlign: TextAlign.center),
        const SizedBox(height: 16),
        FilledButton(
          key: const ValueKey('recovery-notices-read'),
          onPressed: () =>
              ref.read(sessionProvider.notifier).acknowledgeNotices(),
          child: Text(l10n.noticesRead),
        ),
      ],
    );
  }
}

/// [n] in the reader's language, with its date and time in that
/// language's form.
String noticeText(AppLocalizations l10n, RecoveryNotice n) {
  final name = n.name ?? l10n.someone;
  final what = switch (n.kind) {
    RecoveryNoticeKind.used => l10n.noticeUsed,
    RecoveryNoticeKind.pinSet => l10n.noticePinSet(name),
    RecoveryNoticeKind.added => l10n.noticeAdded(name),
    RecoveryNoticeKind.replaced => l10n.noticeReplaced(name),
    RecoveryNoticeKind.addedBy => l10n.noticeAddedBy(
      n.by ?? l10n.someone,
      name,
    ),
    RecoveryNoticeKind.pinResetBy => l10n.noticePinResetBy(
      n.by ?? l10n.someone,
      name,
    ),
    RecoveryNoticeKind.workChangedBy => l10n.noticeWorkChangedBy(
      n.by ?? l10n.someone,
      name,
    ),
    RecoveryNoticeKind.ownPin ||
    RecoveryNoticeKind.ownSetting ||
    RecoveryNoticeKind.other => l10n.noticeOther,
  };
  final at = n.at;
  if (at == null) return what;
  final when = DateFormat.yMd(l10n.formatLocale).add_Hm().format(at);
  return l10n.noticeAt(what, when);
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
    // Whatever happens, the entry comes back (as the PIN pad does).
    try {
      await ref.read(sessionProvider.notifier).recover(_code.text);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(context.l10n.recoveryEntryBody, textAlign: TextAlign.center),
      const SizedBox(height: 12),
      TextField(
        autofillHints: null,
        contextMenuBuilder: scarabTextMenu,
        key: const ValueKey('recovery-code-entry'),
        controller: _code,
        enabled: !_busy,
        textCapitalization: TextCapitalization.characters,
        autocorrect: false,
        enableSuggestions: false,
        textDirection: TextDirection.ltr,
        decoration: InputDecoration(
          labelText: context.l10n.recoveryCodeTitle,
        ),
      ),
      const SizedBox(height: 16),
      FilledButton(
        key: const ValueKey('recovery-code-submit'),
        onPressed: _busy ? null : _submit,
        child: Text(context.l10n.recoveryEntryOpen),
      ),
      TextButton(
        onPressed: _busy ? null : widget.onCancel,
        child: Text(context.l10n.recoveryEntryBack),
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
    final l10n = context.l10n;
    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: false,
        title: Text(l10n.recoveryTitle),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text(l10n.recoveryBody),
            const SizedBox(height: 8),
            for (final a in session.accounts)
              ActionCard(
                title: a.name,
                subtitle: _status(l10n, a),
                action: TextButton(
                  key: ValueKey('recovery-set-pin-${a.id}'),
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => ResetPinScreen(
                        account: a,
                        onReset: (pin, kind) => ctl.recoverySetPin(
                          accountId: a.id,
                          newPin: pin,
                          kind: kind,
                        ),
                      ),
                    ),
                  ),
                  child: Text(l10n.peopleSetNewPin),
                ),
              ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              key: const ValueKey('recovery-add-person'),
              icon: const Icon(Icons.person_add_alt),
              label: Text(l10n.peopleAddPerson),
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => AddPersonScreen(
                    alwaysAddsPeople: true,
                    onAdd: (name, work, pin, kind, personId) =>
                        ctl.recoveryAddAccount(
                          name: name,
                          work: work,
                          pin: pin,
                          kind: kind,
                          personId: personId,
                        ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 16),
            FilledButton(
              key: const ValueKey('recovery-finish'),
              onPressed: () => ctl.lock(message: const RecoveryFinished()),
              child: Text(l10n.recoveryFinish),
            ),
          ],
        ),
      ),
    );
  }

  static String _status(AppLocalizations l10n, DeviceAccount a) =>
      accountStatus(l10n, a);
}
