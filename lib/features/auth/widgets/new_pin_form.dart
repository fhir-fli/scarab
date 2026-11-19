import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scarab/core/security/session.dart';
import 'package:scarab/features/auth/widgets/pin_pad.dart';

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
  String? _problem;

  void _entered(String pin) {
    final first = _first;
    if (first == null) {
      final problem = ref.read(pinRulesProvider).check(pin);
      setState(() {
        _problem = problem?.message;
        _first = problem == null ? pin : null;
      });
      return;
    }
    if (pin != first) {
      setState(() {
        _first = null;
        _problem = 'The two PINs were different. Start again.';
      });
      return;
    }
    setState(() {
      _first = null;
      _problem = null;
    });
    widget.onChosen(pin);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          _first == null
              ? 'Choose a PIN of 6 or more digits'
              : 'Enter it again',
          style: theme.textTheme.titleMedium,
          textAlign: TextAlign.center,
        ),
        if (_problem != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              _problem!,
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
