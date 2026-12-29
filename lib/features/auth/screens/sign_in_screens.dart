import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scarab/core/security/account_registry.dart';
import 'package:scarab/core/security/key_vault.dart';
import 'package:scarab/core/security/pin_rules.dart';
import 'package:scarab/core/security/roles.dart';
import 'package:scarab/core/security/session.dart';
import 'package:scarab/features/auth/screens/person_code_screens.dart';
import 'package:scarab/features/auth/screens/recovery_screens.dart';
import 'package:scarab/features/auth/screens/verify_screen.dart';
import 'package:scarab/features/auth/session_message_text.dart';
import 'package:scarab/features/auth/widgets/name_then_pin.dart';
import 'package:scarab/features/auth/widgets/new_pin_form.dart';
import 'package:scarab/features/auth/widgets/password_field.dart';
import 'package:scarab/features/auth/widgets/pin_pad.dart';
import 'package:scarab/features/auth/widgets/specialty_field.dart';
import 'package:scarab/features/auth/widgets/work_form.dart';
import 'package:scarab/features/language/language_screen.dart';
import 'package:scarab/l10n/l10n.dart';
import 'package:scarab/shared/widgets/text_menu.dart';

/// Scrollable, centred, at most phone width: every sign-in screen.
class SignInFrame extends StatelessWidget {
  const SignInFrame({required this.children, super.key});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: children,
            ),
          ),
        ),
      ),
    ),
  );
}

Widget signInTitle(BuildContext context, String text) => Text(
  text,
  style: Theme.of(context).textTheme.headlineSmall,
  textAlign: TextAlign.center,
);

Widget _message(BuildContext context, String? text) => text == null
    ? const SizedBox.shrink()
    : Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Text(
          text,
          key: const ValueKey('session-message'),
          style: TextStyle(color: Theme.of(context).colorScheme.error),
          textAlign: TextAlign.center,
        ),
      );

/// Shown while the app finds out what the phone allows.
class StartingScreen extends StatelessWidget {
  const StartingScreen({super.key});

  @override
  Widget build(BuildContext context) =>
      const Scaffold(body: Center(child: CircularProgressIndicator()));
}

/// The phone cannot protect the records, so none are stored.
class UnavailableScreen extends StatelessWidget {
  const UnavailableScreen({required this.status, super.key});

  final VaultStatus status;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return SignInFrame(
      children: [
        signInTitle(context, l10n.unavailableTitle),
        const SizedBox(height: 16),
        Text(
          !status.screenLockSet
              ? l10n.unavailableNoScreenLock
              : status.platform.isEmpty
              ? l10n.unavailableNoHardware
              : l10n.unavailableNoHardwareOn(status.platform),
          textAlign: TextAlign.center,
        ),
      ],
    );
  }
}

/// A new device: the first person makes their account.
class FirstAccountScreen extends ConsumerStatefulWidget {
  const FirstAccountScreen({super.key});

  @override
  ConsumerState<FirstAccountScreen> createState() => _FirstAccountState();
}

class _FirstAccountState extends ConsumerState<FirstAccountScreen> {
  bool _busy = false;
  String? _error;

  Future<void> _create(
    String name,
    Work work,
    String pin,
    SecretKind kind,
    String? personId,
  ) async {
    final l10n = context.l10n;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref
          .read(sessionProvider.notifier)
          .createFirstAccount(
            name: name,
            work: work,
            pin: pin,
            kind: kind,
            personId: personId,
          );
    } on Object catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = l10n.setupFailed('$e');
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return SignInFrame(
      children: [
        const LanguageButton(),
        signInTitle(context, l10n.setupTitle),
        const SizedBox(height: 8),
        Text(l10n.setupBody, textAlign: TextAlign.center),
        const SizedBox(height: 16),
        _message(context, _error),
        NameThenPin(
          nameLabel: l10n.setupYourName,
          forSelf: true,
          offerAddsPeople: false,
          alwaysAddsPeople: true,
          onChosen: _create,
          busy: _busy,
        ),
      ],
    );
  }
}

/// Choose who you are, then enter your PIN.
class SignInScreen extends ConsumerStatefulWidget {
  const SignInScreen({required this.locked, super.key});

  final SessionLocked locked;

  @override
  ConsumerState<SignInScreen> createState() => _SignInState();
}

class _SignInState extends ConsumerState<SignInScreen> {
  String? _chosenId;
  bool _busy = false;
  bool _useCode = false;

  /// The last message came from a recovery code try. A message belongs to
  /// the place it was made: a PIN message is not shown with the code box,
  /// nor a code message on the PIN pad.
  bool _lastTryWasCode = false;

  /// The account the phone has already been asked to match a fingerprint
  /// or face for, so dismissing the prompt does not bring it straight back.
  String? _biometricAsked;

  String? _text(SessionMessage? m) => m == null
      ? null
      : sessionMessageText(context.l10n, m, alone: _alone(_chosenId));

  /// Nobody but [id] on this phone can add people and sign in: nobody can
  /// set them a new PIN, so only the recovery code is offered.
  bool _alone(String? id) =>
      !hasAnotherWhoAddsPeople(widget.locked.accounts, id ?? '');

  String? get _pinMessage =>
      _lastTryWasCode ? null : _text(widget.locked.message);
  String? get _codeMessage =>
      _lastTryWasCode ? _text(widget.locked.message) : null;

  Widget get _codeLink => TextButton(
    key: const ValueKey('use-recovery-code'),
    onPressed: _busy ? null : () => setState(() => _useCode = true),
    child: Text(context.l10n.signInUseRecoveryCode),
  );

  Future<void> _unlock(String pin) async {
    _lastTryWasCode = false;
    final id = _chosenId;
    if (id == null) return;
    setState(() => _busy = true);
    // Whatever happens, the PIN pad comes back: a sign-in that threw left
    // it disabled with no message (Pixel 7, 2026-12-24).
    try {
      await ref.read(sessionProvider.notifier).unlock(accountId: id, pin: pin);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _biometric(String id) async {
    _lastTryWasCode = false;
    _biometricAsked = id;
    setState(() => _busy = true);
    try {
      await ref
          .read(sessionProvider.notifier)
          .unlockWithBiometric(accountId: id);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final accounts = widget.locked.accounts;
    final chosen =
        accounts.where((a) => a.id == _chosenId).firstOrNull ??
        (accounts.length == 1 ? accounts.single : null);
    if (chosen != null && _chosenId != chosen.id) _chosenId = chosen.id;

    if (_useCode) {
      return SignInFrame(
        children: [
          signInTitle(context, l10n.recoveryCodeTitle),
          _message(context, _codeMessage),
          const SizedBox(height: 8),
          RecoveryEntry(
            onTry: () => _lastTryWasCode = true,
            onCancel: () => setState(() {
              _useCode = false;
              _lastTryWasCode = false;
            }),
          ),
        ],
      );
    }

    if (chosen == null) {
      return SignInFrame(
        children: [
          const LanguageButton(),
          signInTitle(context, l10n.signInWhoAreYou),
          _message(context, _pinMessage),
          const SizedBox(height: 8),
          for (final a in accounts)
            _AccountRow(
              account: a,
              onTap: () {
                setState(() => _chosenId = a.id);
              },
            ),
          const SizedBox(height: 8),
          _codeLink,
        ],
      );
    }

    final ctl = ref.read(sessionProvider.notifier);
    final biometric = ctl.biometricReady(chosen);
    // Asked once when the screen opens; the button asks again.
    if (biometric && _biometricAsked != chosen.id && !_busy) {
      _biometricAsked = chosen.id;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_biometric(chosen.id));
      });
    }
    final password = chosen.secretKind == SecretKind.password;

    return SignInFrame(
      children: [
        signInTitle(context, chosen.name),
        if (accounts.length > 1)
          TextButton(
            onPressed: _busy ? null : () => setState(() => _chosenId = null),
            child: Text(l10n.signInNotYou),
          ),
        _message(context, _pinMessage),
        const SizedBox(height: 8),
        if (chosen.disabled && _pinMessage == null)
          Text(
            switch ((password, _alone(chosen.id))) {
              (true, true) => l10n.signInPasswordStoppedAlone(chosen.name),
              (true, false) => l10n.signInPasswordStopped(chosen.name),
              (false, true) => l10n.signInPinStoppedAlone(chosen.name),
              (false, false) => l10n.signInPinStopped(chosen.name),
            },
            textAlign: TextAlign.center,
          )
        else if (!chosen.disabled) ...[
          if (biometric) ...[
            OutlinedButton.icon(
              key: const ValueKey('use-biometric'),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size.fromHeight(pinKeySize),
              ),
              icon: const Icon(Icons.fingerprint),
              label: Text(l10n.biometricUse),
              onPressed: _busy ? null : () => _biometric(chosen.id),
            ),
            const SizedBox(height: 16),
          ],
          if (password)
            PasswordField(onSubmit: _unlock, busy: _busy)
          else
            Center(
              child: PinPad(onSubmit: _unlock, busy: _busy),
            ),
        ],
        const SizedBox(height: 8),
        _codeLink,
      ],
    );
  }
}

class _AccountRow extends StatelessWidget {
  const _AccountRow({required this.account, required this.onTap});

  final DeviceAccount account;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Card(
    child: ListTile(
      key: ValueKey('account-${account.id}'),
      minVerticalPadding: 16,
      leading: const Icon(Icons.person_outline),
      title: Text(account.name),
      subtitle: account.disabled
          ? Text(
              account.secretKind == SecretKind.password
                  ? context.l10n.signInPasswordStoppedShort
                  : context.l10n.signInPinStoppedShort,
            )
          : null,
      onTap: onTap,
    ),
  );
}

/// Everyone who can sign in here. Add a colleague, or set a new PIN for
/// someone whose PIN stopped working or who forgot it.
class PeopleScreen extends ConsumerStatefulWidget {
  const PeopleScreen({super.key});

  @override
  ConsumerState<PeopleScreen> createState() => _PeopleState();
}

class _PeopleState extends ConsumerState<PeopleScreen> {
  late Future<List<DeviceAccount>> _accounts = _read();
  late Future<RecoveryRecord?> _recovery = _readRecovery();

  Future<List<DeviceAccount>> _read() =>
      ref.read(accountRegistryProvider).read();

  Future<RecoveryRecord?> _readRecovery() =>
      ref.read(accountRegistryProvider).readRecovery();

  // A block, not an arrow: an arrow would hand setState the Future, which
  // setState refuses, and the list would not refresh.
  void _reload() => setState(() {
    _accounts = _read();
    _recovery = _readRecovery();
  });

  Future<void> _newCode() async {
    final ctl = ref.read(sessionProvider.notifier);
    await verifyItsYou(
      context,
      reason: context.l10n.verifyToNewRecoveryCode,
      action: (confirm) => ctl.replaceRecoveryCode(confirmPin: confirm),
    );
    _reload();
  }

  Widget _recoveryCard({required bool addsPeople}) => FutureBuilder(
    future: _recovery,
    builder: (context, snap) {
      final r = snap.data;
      final l10n = context.l10n;
      return ActionCard(
        leading: const Icon(Icons.key_outlined),
        title: l10n.recoveryCodeTitle,
        subtitle: snap.connectionState != ConnectionState.done
            ? ''
            : r == null
            ? l10n.peopleRecoveryNone
            : r.disabled
            ? l10n.peopleRecoveryStopped
            : !r.recorded
            ? l10n.peopleRecoveryNotRecorded
            : r.failures > 0
            ? l10n.peopleRecoveryWorksFailures(r.failures)
            : l10n.peopleRecoveryWorks,
        // Only someone who can add people may replace the code
        // (SessionController.replaceRecoveryCode).
        action: addsPeople
            ? TextButton(
                key: const ValueKey('make-recovery-code'),
                onPressed: _newCode,
                child: Text(l10n.peopleMakeCode),
              )
            : null,
      );
    },
  );

  Future<void> _push(Widget screen) async {
    // A "Changed. Logged" message belongs to this page: on the next it
    // would sit over the PIN pad's bottom row (every_screen_test, OK key
    // covered after a role and an occupation change, 2026-12-13).
    ScaffoldMessenger.of(context).clearSnackBars();
    await Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => screen));
    _reload();
  }

  /// The person open beside the list (840 px and wider).
  String? _open;

  /// List and open person side by side from this width (Material 3
  /// window size classes: expanded starts at 840 dp; patients-v12).
  static const _sideBySide = 840.0;

  Widget _detail(DeviceAccount a, List<DeviceAccount> all) => PersonDetail(
    key: ValueKey('person-detail-${a.id}'),
    account: a,
    everyone: all,
    onChanged: _reload,
    push: _push,
  );

  Future<void> _openPerson(
    DeviceAccount a,
    List<DeviceAccount> all, {
    required bool wide,
  }) async {
    if (wide) {
      setState(() => _open = a.id);
      return;
    }
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => _PersonPage(accountId: a.id, push: _push),
      ),
    );
    _reload();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final session = ref.watch(sessionProvider);
    final me = session is SessionUnlocked ? session.account : null;
    final addsPeople = me?.addsPeople ?? false;
    final ctl = ref.read(sessionProvider.notifier);
    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.peopleTitle),
        actions: const [LanguageButton()],
      ),
      // Only someone who can add people adds them or sets PINs (Grey,
      // 2026-11-25).
      floatingActionButton: addsPeople
          ? FloatingActionButton.extended(
              key: const ValueKey('add-person'),
              icon: const Icon(Icons.person_add_alt),
              label: Text(l10n.peopleAddPerson),
              onPressed: () => _push(
                AddPersonScreen(
                  onAdd: (name, work, pin, kind, personId) => verifyItsYou(
                    context,
                    reason: l10n.verifyToAddPerson(name),
                    action: (confirm) => ctl.addAccount(
                      name: name,
                      work: work,
                      pin: pin,
                      kind: kind,
                      personId: personId,
                      confirmPin: confirm,
                    ),
                  ),
                ),
              ),
            )
          : null,
      body: SafeArea(
        child: FutureBuilder(
          future: _accounts,
          builder: (context, snap) {
            final accounts = snap.data ?? const <DeviceAccount>[];
            return LayoutBuilder(
              builder: (context, box) {
                final wide = box.maxWidth >= _sideBySide;
                final list = ListView(
                  padding: const EdgeInsets.only(bottom: 88),
                  children: [
                    Padding(
                      padding: const EdgeInsets.all(16),
                      child: _recoveryCard(addsPeople: addsPeople),
                    ),
                    if (!addsPeople)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                        child: Text(
                          l10n.peopleCannotAddPeople,
                          textAlign: TextAlign.center,
                        ),
                      ),
                    for (final a in accounts)
                      ListTile(
                        key: ValueKey('person-${a.id}'),
                        leading: CircleAvatar(child: Text(initialsOf(a.name))),
                        title: Text(
                          a.id == me?.id ? l10n.peopleYou(a.name) : a.name,
                        ),
                        subtitle: Text(
                          personLine(l10n, a, people: accounts.length),
                        ),
                        selected: wide && a.id == _open,
                        onTap: () => _openPerson(a, accounts, wide: wide),
                      ),
                  ],
                );
                if (!wide) return list;
                final open = accounts.where((a) => a.id == _open).firstOrNull;
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SizedBox(width: _sideBySide / 2, child: list),
                    const VerticalDivider(width: 1),
                    Expanded(
                      child: open == null
                          ? Center(child: Text(l10n.peopleChoosePerson))
                          : _detail(open, accounts),
                    ),
                  ],
                );
              },
            );
          },
        ),
      ),
    );
  }
}

/// Up to two initials: the first letters of the first and last words.
String initialsOf(String name) {
  final words = name.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty);
  if (words.isEmpty) return '?';
  final first = words.first.characters.first;
  if (words.length == 1) return first.toUpperCase();
  return (first + words.last.characters.first).toUpperCase();
}

/// "Adds people, Clinician": what a person holds, or "No role". "Adds
/// people" only when more than one person is on the phone (people-v2). The
/// one person on a phone who holds nothing else gets an empty line, not
/// "No role": they can do everything there.
String roleLine(AppLocalizations l10n, DeviceAccount a, {required int people}) {
  final names = [
    if (a.addsPeople && people > 1) l10n.peopleAddsPeople,
    for (final r in ScarabRole.values)
      if (a.roles.contains(r)) roleName(l10n, r),
  ];
  if (names.isNotEmpty) return names.join(', ');
  return a.addsPeople ? '' : l10n.peopleNoRole;
}

/// A person's line on People: their roles, then their occupation, then
/// their specialty if they have one (Grey 2026-12-18: "occupation ·
/// specialty"). The roles part may be empty (roleLine), and then the
/// occupation leads.
String personLine(
  AppLocalizations l10n,
  DeviceAccount a, {
  required int people,
}) => [
  roleLine(l10n, a, people: people),
  occupationName(l10n, a.occupation),
  ?specialtyName(l10n, a.specialty),
].where((s) => s.isNotEmpty).join(' · ');

/// The line under "Can add people and set PINs". "Give it to someone else
/// first" only for a viewer who can act on it (people-v2).
String addsPeopleNote(
  AppLocalizations l10n, {
  required bool lastWhoAdds,
  required bool viewerCan,
}) => lastWhoAdds && viewerCan
    ? l10n.peopleNobodyElseCanAdd
    : l10n.peopleCanAddPeopleHint;

/// One person, full screen on a phone: reads the people again after each
/// change so the switches show what is stored.
class _PersonPage extends ConsumerStatefulWidget {
  const _PersonPage({required this.accountId, required this.push});

  final String accountId;
  final Future<void> Function(Widget screen) push;

  @override
  ConsumerState<_PersonPage> createState() => _PersonPageState();
}

class _PersonPageState extends ConsumerState<_PersonPage> {
  late Future<List<DeviceAccount>> _accounts = _read();

  Future<List<DeviceAccount>> _read() =>
      ref.read(accountRegistryProvider).read();

  void _reload() => setState(() {
    _accounts = _read();
  });

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _accounts,
    builder: (context, snap) {
      final all = snap.data ?? const <DeviceAccount>[];
      final a = all.where((x) => x.id == widget.accountId).firstOrNull;
      return Scaffold(
        appBar: AppBar(title: Text(a?.name ?? '')),
        body: SafeArea(
          child: a == null
              ? const SizedBox.shrink()
              : PersonDetail(
                  account: a,
                  everyone: all,
                  onChanged: _reload,
                  push: (screen) async {
                    await widget.push(screen);
                    _reload();
                  },
                ),
        ),
      );
    },
  );
}

/// A person on this phone: their roles as switches and their occupation,
/// which only someone who can add people changes (the-tinkering people-v1,
/// accepted 2026-12-13), then their sign-in and the buttons People had before.
class PersonDetail extends ConsumerStatefulWidget {
  const PersonDetail({
    required this.account,
    required this.everyone,
    required this.onChanged,
    required this.push,
    super.key,
  });

  final DeviceAccount account;
  final List<DeviceAccount> everyone;
  final VoidCallback onChanged;
  final Future<void> Function(Widget screen) push;

  @override
  ConsumerState<PersonDetail> createState() => _PersonDetailState();
}

class _PersonDetailState extends ConsumerState<PersonDetail> {
  bool _busy = false;

  /// Counts tries at a change, so the occupation drop-down is built anew
  /// after each and shows what is stored.
  int _attempt = 0;

  /// Runs [change], tells the person it is logged, and reads again.
  Future<void> _change(Future<Object?> Function() change) async {
    final l10n = context.l10n;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    try {
      // False: "Verify it's you" was closed or its phone prompt cancelled,
      // so nothing changed and nothing is said.
      if (await change() != false) {
        messenger.showSnackBar(
          SnackBar(content: Text(l10n.peopleChangeLogged)),
        );
      }
    } on LastWhoAddsPeople {
      messenger.showSnackBar(
        SnackBar(content: Text(l10n.peopleNobodyElseCanAdd)),
      );
    } on Object {
      messenger.showSnackBar(SnackBar(content: Text(l10n.peopleChangeFailed)));
    }
    // The drop-down shows what was picked even when nothing was saved:
    // built again, it shows what is stored.
    if (mounted) {
      setState(() {
        _busy = false;
        _attempt++;
      });
    }
    widget.onChanged();
  }

  Future<void> _setRole(ScarabRole? role, bool on) {
    final a = widget.account;
    final roles = {...a.roles};
    var addsPeople = a.addsPeople;
    if (role == null) {
      addsPeople = on;
    } else {
      on ? roles.add(role) : roles.remove(role);
    }
    final ctl = ref.read(sessionProvider.notifier);
    if (!SessionController.rolesChangeAsksBoth(
      a,
      roles: roles,
      addsPeople: addsPeople,
    )) {
      return _change(
        () => ctl.setRoles(a.id, roles: roles, addsPeople: addsPeople),
      );
    }
    return _change(
      () => verifyItsYou(
        context,
        reason: context.l10n.verifyToChangeRoles(a.name),
        action: (confirm) => ctl.setRoles(
          a.id,
          roles: roles,
          addsPeople: addsPeople,
          confirmPin: confirm,
        ),
      ),
    );
  }

  Future<void> _setOccupation(String? choice) async {
    if (choice == null) return;
    Occupation? occupation;
    if (choice == _otherOccupation) {
      final words = await showDialog<String>(
        context: context,
        builder: (_) => const _OccupationWords(),
      );
      if (words == null || words.trim().isEmpty) {
        // Cancelled: the drop-down still reads "Another occupation".
        if (mounted) setState(() => _attempt++);
        return;
      }
      occupation = Occupation.other(words.trim());
    } else {
      occupation = Occupation.usual.firstWhere((o) => o.code == choice);
    }
    final chosen = occupation;
    await _change(
      () => ref
          .read(sessionProvider.notifier)
          .setOccupation(widget.account.id, chosen),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final session = ref.watch(sessionProvider);
    final me = session is SessionUnlocked ? session.account : null;
    final addsPeople = me?.addsPeople ?? false;
    final ctl = ref.read(sessionProvider.notifier);
    final a = widget.account;
    final self = a.id == me?.id;
    final lastWhoAdds =
        a.addsPeople && !hasAnotherWhoAddsPeople(widget.everyone, a.id);
    final canChange = addsPeople && !_busy;
    Widget section(String title) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
      child: Text(
        title,
        style: theme.textTheme.titleSmall?.copyWith(
          color: theme.colorScheme.primary,
        ),
      ),
    );
    return ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        ListTile(
          leading: CircleAvatar(radius: 28, child: Text(initialsOf(a.name))),
          title: Text(a.name, style: theme.textTheme.titleLarge),
          subtitle: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                [
                  occupationName(l10n, a.occupation),
                  ?specialtyName(l10n, a.specialty),
                ].join(' · '),
              ),
              Text(accountStatus(l10n, a)),
            ],
          ),
          isThreeLine: true,
        ),
        if (!addsPeople)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Text(
              l10n.peopleAskToChangeRoles,
              key: const ValueKey('ask-to-change-roles'),
            ),
          ),
        section(l10n.peopleRolesSection),
        for (final r in ScarabRole.values)
          SwitchListTile(
            key: ValueKey('role-${r.name}-${a.id}'),
            title: Text(roleName(l10n, r)),
            subtitle: Text(roleHint(l10n, r)),
            value: a.roles.contains(r),
            onChanged: canChange ? (on) => _setRole(r, on) : null,
          ),
        // A phone with one person shows nothing about it: they set the
        // phone up, so they can (Grey 2026-12-14, people-v2).
        if (widget.everyone.length > 1)
          SwitchListTile(
            key: ValueKey('role-adds-people-${a.id}'),
            title: Text(l10n.peopleCanAddPeople),
            subtitle: Text(
              addsPeopleNote(
                l10n,
                lastWhoAdds: lastWhoAdds,
                viewerCan: addsPeople,
              ),
            ),
            value: a.addsPeople,
            onChanged: canChange && !lastWhoAdds
                ? (on) => _setRole(null, on)
                : null,
          ),
        section(l10n.occupationLabel),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: DropdownMenu<String>(
            key: ValueKey('occupation-${a.id}-$_attempt'),
            expandedInsets: EdgeInsets.zero,
            enabled: canChange,
            initialSelection: a.occupation.code ?? _otherOccupation,
            label: Text(l10n.occupationLabel),
            helperText: a.occupation.code == null ? a.occupation.title : null,
            onSelected: _setOccupation,
            dropdownMenuEntries: [
              for (final o in Occupation.usual)
                DropdownMenuEntry(
                  value: o.code!,
                  label: occupationName(l10n, o),
                ),
              DropdownMenuEntry(
                value: _otherOccupation,
                label: l10n.occupationOther,
              ),
            ],
          ),
        ),
        section(l10n.specialtySection),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: SpecialtyField(
            key: ValueKey('specialty-${a.id}-$_attempt'),
            value: a.specialty,
            enabled: canChange,
            // The one already held, picked again, changes nothing and
            // is not reported as a change (review 2026-12-21).
            onSelected: (s) => s == a.specialty
                ? null
                : _change(
                    () => ref
                        .read(sessionProvider.notifier)
                        .setSpecialty(widget.account.id, s),
                  ),
          ),
        ),
        if (self) _BiometricSetting(me: a, people: widget.everyone.length),
        const SizedBox(height: 16),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (self)
                OutlinedButton(
                  key: const ValueKey('change-my-pin'),
                  onPressed: () => widget.push(const ChangePinScreen()),
                  child: Text(l10n.peopleChangeMyPin),
                )
              else if (addsPeople)
                OutlinedButton(
                  key: ValueKey('set-pin-${a.id}'),
                  onPressed: () => widget.push(
                    ResetPinScreen(
                      account: a,
                      onReset: (pin, kind) => verifyItsYou(
                        context,
                        reason: kind == SecretKind.password
                            ? l10n.verifyToSetPassword(a.name)
                            : l10n.verifyToSetPin(a.name),
                        action: (confirm) => ctl.resetPin(
                          accountId: a.id,
                          newPin: pin,
                          kind: kind,
                          confirmPin: confirm,
                        ),
                      ),
                    ),
                  ),
                  child: Text(l10n.peopleSetNewPin),
                ),
              // A person's code, to add them to another phone as the same
              // person: their own, or anyone's for someone who adds people.
              if (self || addsPeople)
                OutlinedButton(
                  key: ValueKey('show-code-${a.id}'),
                  onPressed: () => widget.push(PersonCodeScreen(account: a)),
                  child: Text(l10n.peopleShowCode),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// The drop-down's value for "Another occupation".
const _otherOccupation = 'other';

/// Asks for an occupation that is not on the list, in words.
class _OccupationWords extends StatefulWidget {
  const _OccupationWords();

  @override
  State<_OccupationWords> createState() => _OccupationWordsState();
}

class _OccupationWordsState extends State<_OccupationWords> {
  final _words = TextEditingController();

  @override
  void dispose() {
    _words.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return AlertDialog(
      title: Text(l10n.occupationOther),
      content: TextField(
        autofillHints: null,
        contextMenuBuilder: scarabTextMenu,
        key: const ValueKey('occupation-words'),
        controller: _words,
        autofocus: true,
        decoration: InputDecoration(labelText: l10n.occupationOtherLabel),
        onSubmitted: (v) => Navigator.of(context).pop(v),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(MaterialLocalizations.of(context).cancelButtonLabel),
        ),
        TextButton(
          key: const ValueKey('occupation-words-save'),
          onPressed: () => Navigator.of(context).pop(_words.text),
          child: Text(MaterialLocalizations.of(context).saveButtonLabel),
        ),
      ],
    );
  }
}

/// The person signed in chooses a new PIN: when someone else set theirs
/// (HL7 EHR-S FM TI.1.1-09), or whenever they want to.
class ChangePinScreen extends ConsumerStatefulWidget {
  const ChangePinScreen({super.key});

  @override
  ConsumerState<ChangePinScreen> createState() => _ChangePinState();
}

class _ChangePinState extends ConsumerState<ChangePinScreen> {
  bool _busy = false;
  String? _error;

  Future<void> _change(String pin, SecretKind kind) async {
    final l10n = context.l10n;
    final navigator = Navigator.of(context);
    final ctl = ref.read(sessionProvider.notifier);
    final session = ref.read(sessionProvider);
    final now = session is SessionUnlocked
        ? session.account.secretKind
        : SecretKind.pin;
    setState(() => _busy = true);
    try {
      final done = await verifyItsYou(
        context,
        reason: now == SecretKind.password
            ? l10n.verifyToChangePassword
            : l10n.verifyToChangePin,
        action: (confirm) =>
            ctl.changeOwnPin(pin, kind: kind, confirmPin: confirm),
      );
      if (!done) {
        if (mounted) setState(() => _busy = false);
        return;
      }
      // Pushed from People: go back there. Shown in place of the app when
      // the change was required: the app replaces it once the flag clears.
      if (mounted && navigator.canPop()) navigator.pop();
    } on Object catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = l10n.changePinFailed('$e');
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final session = ref.watch(sessionProvider);
    final required =
        session is SessionUnlocked && session.account.mustChangePin;
    return SignInFrame(
      children: [
        signInTitle(context, l10n.changePinTitle),
        const SizedBox(height: 8),
        if (required) Text(l10n.changePinBody, textAlign: TextAlign.center),
        _message(context, _error),
        const SizedBox(height: 16),
        NewPinForm(
          onChosen: _change,
          busy: _busy,
          name: session is SessionUnlocked ? session.account.name : null,
          initialKind: session is SessionUnlocked
              ? session.account.secretKind
              : SecretKind.pin,
        ),
      ],
    );
  }
}

/// Adds a person; [onAdd] does the work (signed in, or in recovery).
class AddPersonScreen extends ConsumerStatefulWidget {
  const AddPersonScreen({
    required this.onAdd,
    this.alwaysAddsPeople = false,
    super.key,
  });

  /// The person added can add people whatever is chosen: added in a
  /// recovery session, which only such a person may use (Grey 2026-11-25).
  final bool alwaysAddsPeople;

  /// Returns false when nothing was done ("Verify it's you" closed): the
  /// screen stays.
  final Future<Object?> Function(
    String name,
    Work work,
    String pin,
    SecretKind kind,
    String? personId,
  )
  onAdd;

  @override
  ConsumerState<AddPersonScreen> createState() => _AddPersonState();
}

class _AddPersonState extends ConsumerState<AddPersonScreen> {
  bool _busy = false;
  String? _error;

  Future<void> _add(
    String name,
    Work work,
    String pin,
    SecretKind kind,
    String? personId,
  ) async {
    final l10n = context.l10n;
    setState(() => _busy = true);
    try {
      if (await widget.onAdd(name, work, pin, kind, personId) == false) {
        if (mounted) setState(() => _busy = false);
        return;
      }
      if (mounted) Navigator.of(context).pop();
    } on Object catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = switch (e) {
            PersonAlreadyHere(:final name) => l10n.personAlreadyHere(name),
            _ => l10n.addPersonFailed('$e'),
          };
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(context.l10n.peopleAddPerson)),
    body: SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(context.l10n.addPersonBody, textAlign: TextAlign.center),
            if (_biometricOn(ref.watch(sessionProvider))) ...[
              const SizedBox(height: 8),
              Text(
                context.l10n.addPersonBiometricOff,
                key: const ValueKey('add-person-biometric-off'),
                textAlign: TextAlign.center,
              ),
            ],
            const SizedBox(height: 12),
            _message(context, _error),
            NameThenPin(
              nameLabel: context.l10n.addPersonTheirName,
              forSelf: false,
              offerAddsPeople: !widget.alwaysAddsPeople,
              alwaysAddsPeople: widget.alwaysAddsPeople,
              onChosen: _add,
              busy: _busy,
            ),
          ],
        ),
      ),
    ),
  );
}

/// Sets a new PIN for [account]; [onReset] does the work (signed in, or in
/// recovery).
class ResetPinScreen extends ConsumerStatefulWidget {
  const ResetPinScreen({
    required this.account,
    required this.onReset,
    super.key,
  });

  final DeviceAccount account;

  /// Returns false when nothing was done ("Verify it's you" closed): the
  /// screen stays.
  final Future<Object?> Function(String pin, SecretKind kind) onReset;

  @override
  ConsumerState<ResetPinScreen> createState() => _ResetPinState();
}

class _ResetPinState extends ConsumerState<ResetPinScreen> {
  bool _busy = false;
  String? _error;

  Future<void> _reset(String pin, SecretKind kind) async {
    final l10n = context.l10n;
    setState(() => _busy = true);
    try {
      if (await widget.onReset(pin, kind) == false) {
        if (mounted) setState(() => _busy = false);
        return;
      }
      if (mounted) Navigator.of(context).pop();
    } on Object catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = l10n.resetPinFailed('$e');
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(context.l10n.resetPinTitle(widget.account.name)),
    ),
    body: SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              context.l10n.resetPinBody(widget.account.name),
              textAlign: TextAlign.center,
            ),
            _message(context, _error),
            const SizedBox(height: 16),
            NewPinForm(
              onChosen: _reset,
              busy: _busy,
              name: widget.account.name,
              initialKind: widget.account.secretKind,
            ),
          ],
        ),
      ),
    ),
  );
}

/// A card with a title, a line under it, and an action. The action sits
/// below, not beside, so a long label in any language leaves the title its
/// width (a ListTile's trailing button took the whole row in Spanish on a
/// 360-wide phone).
class ActionCard extends StatelessWidget {
  const ActionCard({
    required this.title,
    required this.subtitle,
    this.action,
    this.leading,
    this.below,
    super.key,
  });

  final String title;
  final String subtitle;
  final Widget? action;
  final Widget? leading;

  /// Shown under the title, above the action.
  final Widget? below;

  @override
  Widget build(BuildContext context) => Card(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ListTile(
          leading: leading,
          title: Text(title),
          subtitle: Text(subtitle),
        ),
        ?below,
        if (action != null)
          Padding(
            padding: const EdgeInsetsDirectional.only(end: 8, bottom: 4),
            child: Align(
              alignment: AlignmentDirectional.centerEnd,
              child: action,
            ),
          ),
      ],
    ),
  );
}

/// A person's sign-in state for the people and recovery screens, in the
/// words for their PIN or password.
String accountStatus(AppLocalizations l10n, DeviceAccount a) {
  final password = a.secretKind == SecretKind.password;
  if (a.disabled) {
    return password ? l10n.peoplePasswordStopped : l10n.peoplePinStopped;
  }
  if (a.failures > 0) {
    return password
        ? l10n.peopleWrongPasswords(a.failures)
        : l10n.peopleWrongPins(a.failures);
  }
  return l10n.peopleCanSignIn;
}

bool _biometricOn(SessionState s) =>
    s is SessionUnlocked && s.account.biometric;

/// The fingerprint-or-face switch on the person's own card in People, or
/// the reason it is not there. Nothing when the organisation turned it off.
class _BiometricSetting extends ConsumerStatefulWidget {
  const _BiometricSetting({required this.me, required this.people});

  final DeviceAccount me;

  /// How many people the screen lists. The offer depends on it (one
  /// person only), so it is read again when it changes: after a person
  /// was added the switch stayed (OnePlus CPH2749, 2026-12-08).
  final int people;

  @override
  ConsumerState<_BiometricSetting> createState() => _BiometricSettingState();
}

class _BiometricSettingState extends ConsumerState<_BiometricSetting> {
  late Future<BiometricOffer> _offer = _read();
  bool _busy = false;

  Future<BiometricOffer> _read() =>
      ref.read(sessionProvider.notifier).biometricOffer();

  @override
  void didUpdateWidget(_BiometricSetting old) {
    super.didUpdateWidget(old);
    if (old.people != widget.people) _offer = _read();
  }

  Future<void> _set(bool on) async {
    final l10n = context.l10n;
    final messenger = ScaffoldMessenger.of(context);
    final ctl = ref.read(sessionProvider.notifier);
    setState(() => _busy = true);
    try {
      if (on) {
        await verifyItsYou(
          context,
          reason: l10n.verifyToTurnOnBiometric,
          action: (confirm) => ctl.enableBiometric(confirmPin: confirm),
        );
      } else {
        await ctl.disableBiometric();
      }
    } on VaultCancelled {
      // Dismissed the fingerprint prompt: nothing changed.
    } on Object catch (e) {
      messenger.showSnackBar(
        SnackBar(content: Text(l10n.biometricFailed('$e'))),
      );
    }
    if (mounted) {
      setState(() {
        _busy = false;
        _offer = _read();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final session = ref.watch(sessionProvider);
    final on = session is SessionUnlocked && session.account.biometric;
    return FutureBuilder(
      future: _offer,
      builder: (context, snap) {
        Widget note(String text) => Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: Text(
            text,
            key: const ValueKey('biometric-note'),
            style: Theme.of(context).textTheme.bodySmall,
          ),
        );
        return switch (snap.data) {
          null || BiometricOffer.turnedOff => const SizedBox.shrink(),
          BiometricOffer.offered => SwitchListTile(
            key: const ValueKey('biometric-switch'),
            secondary: const Icon(Icons.fingerprint),
            title: Text(l10n.biometricSwitch),
            subtitle: Text(l10n.biometricOnHint),
            value: on,
            onChanged: _busy ? null : _set,
          ),
          BiometricOffer.notEnrolled => note(l10n.biometricNotEnrolled),
          BiometricOffer.sharedDevice => note(l10n.biometricShared),
          BiometricOffer.noSensor => note(l10n.biometricNoSensor),
        };
      },
    );
  }
}
