import 'package:material_ui/material_ui.dart';
import 'package:scarab/features/auth/widgets/pin_pad.dart';
import 'package:scarab/l10n/l10n.dart';
import 'package:scarab/shared/widgets/text_menu.dart';

/// A box for a password, with Show and OK.
///
/// NIST SP 800-63B-4 §3.1.1.2 (read 2026-11-29 at
/// pages.nist.gov/800-63-4/sp800-63b/authenticators/): verifiers "SHOULD
/// offer an option to display the password" while it is typed, and "SHALL
/// allow the use of password managers and autofill functionality", so the
/// box is marked as a password field for autofill and allows paste.
class PasswordField extends StatefulWidget {
  const PasswordField({
    required this.onSubmit,
    this.busy = false,
    this.submitLabel,
    super.key,
  });

  /// Called with the password as typed. The box clears itself.
  final ValueChanged<String> onSubmit;
  final bool busy;

  /// The button's text; the reader's word for OK when null.
  final String? submitLabel;

  @override
  State<PasswordField> createState() => _PasswordFieldState();
}

class _PasswordFieldState extends State<PasswordField> {
  final _text = TextEditingController();
  bool _show = false;

  @override
  void initState() {
    super.initState();
    _text.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _submit() {
    final value = _text.text;
    if (value.isEmpty || widget.busy) return;
    _text.clear();
    widget.onSubmit(value);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          contextMenuBuilder: scarabTextMenu,
          key: const ValueKey('password'),
          controller: _text,
          autofocus: true,
          enabled: !widget.busy,
          obscureText: !_show,
          autocorrect: false,
          enableSuggestions: false,
          keyboardType: TextInputType.visiblePassword,
          autofillHints: const [AutofillHints.password],
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => _submit(),
          decoration: InputDecoration(
            labelText: l10n.passwordLabel,
            suffixIcon: TextButton(
              key: const ValueKey('password-show'),
              onPressed: () => setState(() => _show = !_show),
              child: Text(_show ? l10n.passwordHide : l10n.passwordShow),
            ),
          ),
        ),
        const SizedBox(height: 16),
        SizedBox(
          height: pinKeySize,
          child: FilledButton(
            key: const ValueKey('password-ok'),
            onPressed: widget.busy || _text.text.isEmpty ? null : _submit,
            child: Text(widget.submitLabel ?? l10n.pinOk),
          ),
        ),
      ],
    );
  }
}
