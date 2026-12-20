import 'package:material_ui/material_ui.dart';
import 'package:scarab/core/security/pin_rules.dart';
import 'package:scarab/l10n/l10n.dart';

/// Touch targets of about 10 mm: 60–64 dp by the dp definition
/// (1 dp = 1/160 inch; 10 mm = 0.394 in = 63 dp, derived), the size
/// `UI-EVIDENCE.md` §0 rule 1 sets for routine controls.
const double pinKeySize = 10 / 25.4 * 160;

/// A numeric keypad that collects a PIN and shows only how many digits
/// are entered. Digits are never shown.
class PinPad extends StatefulWidget {
  const PinPad({
    required this.onSubmit,
    this.submitLabel,
    this.busy = false,
    super.key,
  });

  /// Called with the PIN when OK is pressed. The pad clears itself.
  final ValueChanged<String> onSubmit;

  /// What a screen reader says for the submit key, which shows a check
  /// mark; the reader's word for OK when null.
  final String? submitLabel;

  /// Disables the keys while the caller works.
  final bool busy;

  @override
  State<PinPad> createState() => _PinPadState();
}

class _PinPadState extends State<PinPad> {
  final _digits = StringBuffer();

  void _press(String d) {
    if (_digits.length >= PinRules.maxLength) return;
    setState(() => _digits.write(d));
  }

  void _back() {
    if (_digits.isEmpty) return;
    final s = _digits.toString();
    setState(
      () => _digits
        ..clear()
        ..write(s.substring(0, s.length - 1)),
    );
  }

  void _submit() {
    if (_digits.isEmpty) return;
    final pin = _digits.toString();
    setState(_digits.clear);
    widget.onSubmit(pin);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final l10n = context.l10n;
    // [id] names the key for tests and never changes with the language.
    Widget key(
      String id,
      String label,
      VoidCallback? onTap, {
      String? semantics,
      IconData? icon,
    }) => Padding(
      padding: const EdgeInsets.all(6),
      child: SizedBox.square(
        dimension: pinKeySize,
        child: FilledButton.tonal(
          key: ValueKey('pin-key-$id'),
          style: FilledButton.styleFrom(
            padding: EdgeInsets.zero,
            shape: const CircleBorder(),
          ),
          onPressed: widget.busy ? null : onTap,
          child: Semantics(
            label: semantics ?? label,
            // The label alone, not the label and the key's text.
            excludeSemantics: true,
            child: icon != null
                ? Icon(icon, size: pinKeySize / 2)
                : Text(
                    label,
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
          ),
        ),
      ),
    );

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Semantics(
          label: l10n.pinEntered(_digits.length),
          child: SizedBox(
            height: pinKeySize / 2,
            child: Text(
              _digits.isEmpty ? '' : '●' * _digits.length,
              key: const ValueKey('pin-dots'),
              style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                color: scheme.onSurface,
                letterSpacing: 6,
              ),
            ),
          ),
        ),
        // The keypad keeps 1-2-3 from the left in every language. Material
        // (m1.material.io/usability/bidirectionality.html, read 2026-11-20):
        // "Numbers, such as the clock and phone numbers" and "physical
        // keyboards ... should not be mirrored". A keypad is not named there;
        // treating it as both is our reading.
        Directionality(
          textDirection: TextDirection.ltr,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final row in const [
                ['1', '2', '3'],
                ['4', '5', '6'],
                ['7', '8', '9'],
              ])
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [for (final d in row) key(d, d, () => _press(d))],
                ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  key(
                    '⌫',
                    '⌫',
                    _back,
                    semantics: l10n.pinDelete,
                    icon: Icons.backspace_outlined,
                  ),
                  key('0', '0', () => _press('0')),
                  // An icon, not the word: "موافق" at 200% text and the
                  // longer submit labels ran out of the round key. The word
                  // stays as what a screen reader says.
                  key(
                    'OK',
                    widget.submitLabel ?? l10n.pinOk,
                    _submit,
                    icon: Icons.check,
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}
