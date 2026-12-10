import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scarab/core/security/pin_rules.dart';
import 'package:scarab/core/security/session.dart';
import 'package:scarab/features/auth/widgets/password_field.dart';
import 'package:scarab/features/auth/widgets/pin_pad.dart';
import 'package:scarab/l10n/l10n.dart';

/// Asks for a new PIN or password twice and checks it against the rules
/// before handing it on.
///
/// The person picks which: a PIN of digits on the keypad (the default,
/// "People are used to a pin being digits, plus it means you only need to
/// deal with the numbers keypad"), or a password with letters, called a
/// password (Grey, 2026-11-29).
class NewPinForm extends ConsumerStatefulWidget {
  const NewPinForm({
    required this.onChosen,
    this.busy = false,
    this.name,
    this.initialKind = SecretKind.pin,
    super.key,
  });

  /// Called with the secret and its kind once it is entered twice and
  /// passes the rules.
  final void Function(String secret, SecretKind kind) onChosen;
  final bool busy;

  /// The person's name, refused as a password.
  final String? name;

  final SecretKind initialKind;

  @override
  ConsumerState<NewPinForm> createState() => _NewPinFormState();
}

class _NewPinFormState extends ConsumerState<NewPinForm> {
  late SecretKind _kind = widget.initialKind;
  String? _first;
  PinProblem? _problem;
  bool _different = false;

  void _choose(SecretKind kind) => setState(() {
    _kind = kind;
    _first = null;
    _problem = null;
    _different = false;
  });

  void _entered(String secret) {
    final first = _first;
    if (first == null) {
      final problem = ref
          .read(pinRulesProvider)
          .check(secret, kind: _kind, name: widget.name);
      setState(() {
        _problem = problem;
        _different = false;
        _first = problem == null ? secret : null;
      });
      return;
    }
    if (PinRules.normalize(secret, _kind) != PinRules.normalize(first, _kind)) {
      setState(() {
        _first = null;
        _problem = null;
        _different = true;
      });
      return;
    }
    setState(() {
      _first = null;
      _problem = null;
      _different = false;
    });
    widget.onChosen(secret, _kind);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    final password = _kind == SecretKind.password;
    final problem = switch (_problem) {
      PinProblem.notDigits => l10n.pinNotDigits,
      PinProblem.tooShort =>
        password
            ? l10n.passwordTooShort(PinRules.minLength)
            : l10n.pinTooShort(PinRules.minLength),
      PinProblem.tooLong =>
        password
            ? l10n.passwordTooLong(PinRules.passwordMaxLength)
            : l10n.pinTooLong(PinRules.maxLength),
      PinProblem.common => password ? l10n.passwordCommon : l10n.pinCommon,
      PinProblem.contextWord => l10n.passwordContextWord,
      null =>
        _different
            ? (password ? l10n.passwordDifferent : l10n.pinDifferent)
            : null,
    };
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Visible choices, not a drop-down (UI-EVIDENCE rule 4). Each a
        // full-width row, so a long label in any language has its room.
        if (_first == null) ...[
          RadioGroup<SecretKind>(
            groupValue: _kind,
            onChanged: (k) {
              if (k != null && !widget.busy) _choose(k);
            },
            child: Column(
              children: [
                RadioListTile<SecretKind>(
                  key: const ValueKey('secret-kind-pin'),
                  value: SecretKind.pin,
                  title: Text(l10n.secretKindPin),
                ),
                RadioListTile<SecretKind>(
                  key: const ValueKey('secret-kind-password'),
                  value: SecretKind.password,
                  title: Text(l10n.secretKindPassword),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
        ],
        Text(
          _first != null
              ? l10n.pinAgain
              : password
              ? l10n.passwordChoose(PinRules.minLength)
              : l10n.pinChoose(PinRules.minLength),
          style: theme.textTheme.titleMedium,
          textAlign: TextAlign.center,
        ),
        if (problem != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              problem,
              key: const ValueKey('pin-problem'),
              style: TextStyle(color: theme.colorScheme.error),
              textAlign: TextAlign.center,
            ),
          ),
        const SizedBox(height: 12),
        if (password)
          // A new field for the second entry, so the first is not kept in it.
          PasswordField(
            key: ValueKey('new-password-${_first == null ? 1 : 2}'),
            onSubmit: _entered,
            busy: widget.busy,
          )
        else
          Center(
            child: PinPad(
              key: ValueKey('new-pin-${_first == null ? 1 : 2}'),
              onSubmit: _entered,
              busy: widget.busy,
            ),
          ),
      ],
    );
  }
}
