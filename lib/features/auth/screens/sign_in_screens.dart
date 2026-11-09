import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:scarab/core/security/account_registry.dart';
import 'package:scarab/core/security/key_vault.dart';
import 'package:scarab/core/security/session.dart';
import 'package:scarab/features/auth/widgets/new_pin_form.dart';
import 'package:scarab/features/auth/widgets/pin_pad.dart';

/// Scrollable, centred, at most phone width: every sign-in screen.
class _Frame extends StatelessWidget {
  const _Frame({required this.children});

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

Widget _title(BuildContext context, String text) => Text(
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
  Widget build(BuildContext context) => _Frame(
    children: [
      _title(context, 'This phone cannot keep records safe yet'),
      const SizedBox(height: 16),
      if (!status.screenLockSet)
        const Text(
          'Set a screen lock (a PIN, pattern or password) in the phone '
          'settings, then open Scarab again.',
          textAlign: TextAlign.center,
        )
      else
        Text(
          'This phone has no security hardware to hold the key that '
          'protects the records'
          '${status.platform.isEmpty ? '' : ' (${status.platform})'}. '
          'Use another phone.',
          textAlign: TextAlign.center,
        ),
    ],
  );
}

/// A new device: the first person makes their account.
class FirstAccountScreen extends ConsumerStatefulWidget {
  const FirstAccountScreen({super.key});

  @override
  ConsumerState<FirstAccountScreen> createState() => _FirstAccountState();
}

class _FirstAccountState extends ConsumerState<FirstAccountScreen> {
  final _name = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _create(String pin) async {
    final name = _name.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'Enter your name first.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref
          .read(sessionProvider.notifier)
          .createFirstAccount(name: name, pin: pin);
    } on Object catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = e is VaultCancelled
              ? 'The phone screen lock was not confirmed. Try again.'
              : 'Could not create the account: $e';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => _Frame(
    children: [
      _title(context, 'Set up this device'),
      const SizedBox(height: 8),
      const Text(
        'You will be its first user. You can add colleagues after.',
        textAlign: TextAlign.center,
      ),
      const SizedBox(height: 16),
      TextField(
        key: const ValueKey('first-account-name'),
        controller: _name,
        enabled: !_busy,
        decoration: const InputDecoration(labelText: 'Your name'),
        textCapitalization: TextCapitalization.words,
      ),
      _message(context, _error),
      const SizedBox(height: 16),
      NewPinForm(onChosen: _create, busy: _busy),
    ],
  );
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

  Future<void> _unlock(String pin) async {
    final id = _chosenId;
    if (id == null) return;
    setState(() => _busy = true);
    await ref.read(sessionProvider.notifier).unlock(accountId: id, pin: pin);
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final accounts = widget.locked.accounts;
    final chosen =
        accounts.where((a) => a.id == _chosenId).firstOrNull ??
        (accounts.length == 1 ? accounts.single : null);
    if (chosen != null && _chosenId != chosen.id) _chosenId = chosen.id;

    if (chosen == null) {
      return _Frame(
        children: [
          _title(context, 'Who are you?'),
          _message(context, widget.locked.message),
          const SizedBox(height: 8),
          for (final a in accounts)
            _AccountRow(
              account: a,
              onTap: () {
                setState(() => _chosenId = a.id);
              },
            ),
        ],
      );
    }

    return _Frame(
      children: [
        _title(context, chosen.name),
        if (accounts.length > 1)
          TextButton(
            onPressed: _busy ? null : () => setState(() => _chosenId = null),
            child: const Text('Not you? Choose another person'),
          ),
        _message(context, widget.locked.message),
        const SizedBox(height: 8),
        if (chosen.disabled && widget.locked.message == null)
          Text(
            "${chosen.name}'s PIN has stopped working. Ask a colleague who "
            'can sign in here to set a new one.',
            textAlign: TextAlign.center,
          )
        else if (!chosen.disabled)
          PinPad(onSubmit: _unlock, busy: _busy),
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
      subtitle: account.disabled ? const Text('PIN stopped') : null,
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

  Future<List<DeviceAccount>> _read() =>
      ref.read(accountRegistryProvider).read();

  // A block, not an arrow: an arrow would hand setState the Future, which
  // setState refuses, and the list would not refresh.
  void _reload() => setState(() {
    _accounts = _read();
  });

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('People on this device')),
    floatingActionButton: FloatingActionButton.extended(
      icon: const Icon(Icons.person_add_alt),
      label: const Text('Add a person'),
      onPressed: () async {
        await Navigator.of(context).push(
          MaterialPageRoute<void>(builder: (_) => const _AddPersonScreen()),
        );
        _reload();
      },
    ),
    body: FutureBuilder(
      future: _accounts,
      builder: (context, snap) {
        final accounts = snap.data ?? const <DeviceAccount>[];
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            for (final a in accounts)
              Card(
                child: ListTile(
                  title: Text(a.name),
                  subtitle: Text(
                    a.disabled
                        ? 'PIN stopped after too many wrong tries'
                        : a.failures > 0
                        ? '${a.failures} wrong PIN tries'
                        : 'Can sign in',
                  ),
                  trailing: TextButton(
                    onPressed: () async {
                      await Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => _ResetPinScreen(account: a),
                        ),
                      );
                      _reload();
                    },
                    child: const Text('Set new PIN'),
                  ),
                ),
              ),
          ],
        );
      },
    ),
  );
}

class _AddPersonScreen extends ConsumerStatefulWidget {
  const _AddPersonScreen();

  @override
  ConsumerState<_AddPersonScreen> createState() => _AddPersonState();
}

class _AddPersonState extends ConsumerState<_AddPersonScreen> {
  final _name = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _add(String pin) async {
    final name = _name.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'Enter their name first.');
      return;
    }
    setState(() => _busy = true);
    try {
      await ref.read(sessionProvider.notifier).addAccount(name: name, pin: pin);
      if (mounted) Navigator.of(context).pop();
    } on Object catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = e is VaultCancelled
              ? 'The phone screen lock was not confirmed. Try again.'
              : 'Could not add them: $e';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Add a person')),
    body: SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Hand the phone to them to choose their own PIN.',
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _name,
            enabled: !_busy,
            decoration: const InputDecoration(labelText: 'Their name'),
            textCapitalization: TextCapitalization.words,
          ),
          _message(context, _error),
          const SizedBox(height: 16),
          NewPinForm(onChosen: _add, busy: _busy),
        ],
      ),
    ),
  );
}

class _ResetPinScreen extends ConsumerStatefulWidget {
  const _ResetPinScreen({required this.account});

  final DeviceAccount account;

  @override
  ConsumerState<_ResetPinScreen> createState() => _ResetPinState();
}

class _ResetPinState extends ConsumerState<_ResetPinScreen> {
  bool _busy = false;
  String? _error;

  Future<void> _reset(String pin) async {
    setState(() => _busy = true);
    try {
      await ref
          .read(sessionProvider.notifier)
          .resetPin(accountId: widget.account.id, newPin: pin);
      if (mounted) Navigator.of(context).pop();
    } on Object catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = e is VaultCancelled
              ? 'The phone screen lock was not confirmed. Try again.'
              : 'Could not set the PIN: $e';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text('New PIN for ${widget.account.name}')),
    body: SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Hand the phone to ${widget.account.name} to choose their PIN.',
            textAlign: TextAlign.center,
          ),
          _message(context, _error),
          const SizedBox(height: 16),
          NewPinForm(onChosen: _reset, busy: _busy),
        ],
      ),
    ),
  );
}
