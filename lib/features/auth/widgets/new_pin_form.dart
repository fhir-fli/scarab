import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scarab/core/security/pin_rules.dart';
import 'package:scarab/core/security/session.dart';
import 'package:scarab/features/auth/widgets/pin_pad.dart';
import 'package:scarab/l10n/l10n.dart';

/// Asks for a new PIN twice and checks it against the PIN rules before
/// handing it on.
class NewPinForm extends ConsumerStatefulWidget {
  const NewPinForm({required this.onChosen, this.busy = false, super.key});

  /// Called with the PIN once it is entered twice and passes the rules.
  final ValueChanged<String> onChosen;
  final bool busy;

  @override
  ConsumerState<NewPinForm> createState() => _NewPinFormState();
}

class _NewPinFormState extends ConsumerState<NewPinForm> {
  String? _first;
  PinProblem? _problem;
  bool _different = false;

  void _entered(String pin) {
    final first = _first;
    if (first == null) {
      final problem = ref.read(pinRulesProvider).check(pin);
      setState(() {
        _problem = problem;
        _different = false;
        _first = problem == null ? pin : null;
      });
      return;
    }
    if (pin != first) {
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
    widget.onChosen(pin);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    final problem = switch (_problem) {
      PinProblem.notDigits => l10n.pinNotDigits,
      PinProblem.tooShort => l10n.pinTooShort(PinRules.minLength),
      PinProblem.tooLong => l10n.pinTooLong(PinRules.maxLength),
      PinProblem.common => l10n.pinCommon,
      null => _different ? l10n.pinDifferent : null,
    };
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          _first == null ? l10n.pinChoose(PinRules.minLength) : l10n.pinAgain,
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
        PinPad(onSubmit: _entered, busy: widget.busy),
      ],
    );
  }
}
