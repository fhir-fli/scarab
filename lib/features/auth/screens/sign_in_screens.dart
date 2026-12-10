import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scarab/core/security/account_registry.dart';
import 'package:scarab/core/security/key_vault.dart';
import 'package:scarab/core/security/pin_rules.dart';
import 'package:scarab/core/security/session.dart';
import 'package:scarab/features/auth/screens/person_code_screens.dart';
import 'package:scarab/features/auth/screens/recovery_screens.dart';
import 'package:scarab/features/auth/session_message_text.dart';
import 'package:scarab/features/auth/widgets/name_then_pin.dart';
import 'package:scarab/features/auth/widgets/new_pin_form.dart';
import 'package:scarab/features/auth/widgets/password_field.dart';
import 'package:scarab/features/auth/widgets/pin_pad.dart';
import 'package:scarab/features/language/language_screen.dart';
import 'package:scarab/l10n/l10n.dart';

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
            pin: pin,
            kind: kind,
            personId: personId,
          );
    } on Object catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = e is VaultCancelled
              ? l10n.screenLockTryAgain
              : l10n.setupFailed('$e');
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

  String? _text(SessionMessage? m) =>
      m == null ? null : sessionMessageText(context.l10n, m);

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
    await ref.read(sessionProvider.notifier).unlock(accountId: id, pin: pin);
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _biometric(String id) async {
    _lastTryWasCode = false;
    _biometricAsked = id;
    setState(() => _busy = true);
    await ref.read(sessionProvider.notifier).unlockWithBiometric(accountId: id);
    if (mounted) setState(() => _busy = false);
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
            password
                ? l10n.signInPasswordStopped(chosen.name)
                : l10n.signInPinStopped(chosen.name),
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
    try {
      await ref.read(sessionProvider.notifier).replaceRecoveryCode();
    } on VaultCancelled {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(context.l10n.msgScreenLockNotConfirmed)),
        );
      }
    }
    _reload();
  }

  Widget _recoveryCard({required bool lead}) => FutureBuilder(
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
        // Only a lead may replace the code (SessionController
        // .replaceRecoveryCode).
        action: lead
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
    await Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => screen));
    _reload();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final session = ref.watch(sessionProvider);
    final me = session is SessionUnlocked ? session.account : null;
    final lead = me?.lead ?? false;
    final ctl = ref.read(sessionProvider.notifier);
    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.peopleTitle),
        actions: const [LanguageButton()],
      ),
      // Only a lead adds people or sets PINs (Grey, 2026-11-25).
      floatingActionButton: lead
          ? FloatingActionButton.extended(
              key: const ValueKey('add-person'),
              icon: const Icon(Icons.person_add_alt),
              label: Text(l10n.peopleAddPerson),
              onPressed: () => _push(
                AddPersonScreen(
                  onAdd: (name, pin, kind, personId) => ctl.addAccount(
                    name: name,
                    pin: pin,
                    kind: kind,
                    personId: personId,
                  ),
                ),
              ),
            )
          : null,
      body: FutureBuilder(
        future: _accounts,
        builder: (context, snap) {
          final accounts = snap.data ?? const <DeviceAccount>[];
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              _recoveryCard(lead: lead),
              const SizedBox(height: 8),
              if (!lead)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Text(
                    l10n.peopleOnlyLeads,
                    textAlign: TextAlign.center,
                  ),
                ),
              for (final a in accounts)
                ActionCard(
                  key: ValueKey('person-${a.id}'),
                  leading: a.lead
                      ? Tooltip(
                          message: l10n.peopleLead,
                          child: const Icon(Icons.verified_user_outlined),
                        )
                      : null,
                  title: a.name,
                  subtitle: [
                    if (a.lead) l10n.peopleLead,
                    accountStatus(l10n, a),
                  ].join(' · '),
                  below: a.id == me?.id
                      ? _BiometricSetting(me: a, people: accounts.length)
                      : null,
                  action: Wrap(
                    alignment: WrapAlignment.end,
                    children: [
                      // A person's code, to add them to another phone as
                      // the same person: their own, or anyone's for a lead.
                      if (a.id == me?.id || lead)
                        TextButton(
                          key: ValueKey('show-code-${a.id}'),
                          onPressed: () => _push(PersonCodeScreen(account: a)),
                          child: Text(l10n.peopleShowCode),
                        ),
                      if (a.id == me?.id)
                        TextButton(
                          key: const ValueKey('change-my-pin'),
                          onPressed: () => _push(const ChangePinScreen()),
                          child: Text(l10n.peopleChangeMyPin),
                        )
                      else if (lead)
                        TextButton(
                          key: ValueKey('set-pin-${a.id}'),
                          onPressed: () => _push(
                            ResetPinScreen(
                              account: a,
                              onReset: (pin, kind) => ctl.resetPin(
                                accountId: a.id,
                                newPin: pin,
                                kind: kind,
                              ),
                            ),
                          ),
                          child: Text(l10n.peopleSetNewPin),
                        ),
                      if (lead && !a.lead)
                        TextButton(
                          key: ValueKey('make-lead-${a.id}'),
                          onPressed: () async {
                            await ctl.makeLead(a.id);
                            _reload();
                          },
                          child: Text(l10n.peopleMakeLead),
                        ),
                    ],
                  ),
                ),
            ],
          );
        },
      ),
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
    setState(() => _busy = true);
    try {
      await ref.read(sessionProvider.notifier).changeOwnPin(pin, kind: kind);
      // Pushed from People: go back there. Shown in place of the app when
      // the change was required: the app replaces it once the flag clears.
      if (mounted && navigator.canPop()) navigator.pop();
    } on Object catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = e is VaultCancelled
              ? l10n.screenLockTryAgain
              : l10n.changePinFailed('$e');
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
  const AddPersonScreen({required this.onAdd, super.key});

  final Future<void> Function(
    String name,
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
    String pin,
    SecretKind kind,
    String? personId,
  ) async {
    final l10n = context.l10n;
    setState(() => _busy = true);
    try {
      await widget.onAdd(name, pin, kind, personId);
      if (mounted) Navigator.of(context).pop();
    } on Object catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = switch (e) {
            VaultCancelled() => l10n.screenLockTryAgain,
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
    body: SingleChildScrollView(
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
            onChosen: _add,
            busy: _busy,
          ),
        ],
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
  final Future<void> Function(String pin, SecretKind kind) onReset;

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
      await widget.onReset(pin, kind);
      if (mounted) Navigator.of(context).pop();
    } on Object catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = e is VaultCancelled
              ? l10n.screenLockTryAgain
              : l10n.resetPinFailed('$e');
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(context.l10n.resetPinTitle(widget.account.name)),
    ),
    body: SingleChildScrollView(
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
      on ? await ctl.enableBiometric() : await ctl.disableBiometric();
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
