import 'package:material_ui/material_ui.dart';
import 'package:scarab/core/security/pin_rules.dart';
import 'package:scarab/features/auth/widgets/new_pin_form.dart';
import 'package:scarab/l10n/l10n.dart';

/// Asks for a person's name, then their new PIN or password.
///
/// The PIN pad shows only once there is a name, so a chosen PIN is never
/// thrown away for want of one (Grey on the device, 2026-11-28: "you should
/// put in your name ... before a pin number").
class NameThenPin extends StatefulWidget {
  const NameThenPin({
    required this.nameLabel,
    required this.onChosen,
    this.busy = false,
    super.key,
  });

  final String nameLabel;

  /// Called with the trimmed name and the PIN or password, entered twice.
  final void Function(String name, String pin, SecretKind kind) onChosen;
  final bool busy;

  @override
  State<NameThenPin> createState() => _NameThenPinState();
}

class _NameThenPinState extends State<NameThenPin> {
  final _name = TextEditingController();
  String? _named;

  @override
  void initState() {
    super.initState();
    _name.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _next() {
    final name = _name.text.trim();
    if (name.isEmpty) return;
    setState(() => _named = name);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final named = _named;
    if (named == null) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            key: const ValueKey('person-name'),
            controller: _name,
            autofocus: true,
            decoration: InputDecoration(labelText: widget.nameLabel),
            textCapitalization: TextCapitalization.words,
            textInputAction: TextInputAction.next,
            onSubmitted: (_) => _next(),
          ),
          const SizedBox(height: 16),
          FilledButton(
            key: const ValueKey('person-name-next'),
            onPressed: _name.text.trim().isEmpty ? null : _next,
            child: Text(l10n.nameNext),
          ),
        ],
      );
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          named,
          style: Theme.of(context).textTheme.titleLarge,
          textAlign: TextAlign.center,
        ),
        TextButton(
          key: const ValueKey('person-name-change'),
          onPressed: widget.busy ? null : () => setState(() => _named = null),
          child: Text(l10n.nameChange),
        ),
        const SizedBox(height: 8),
        NewPinForm(
          onChosen: (pin, kind) => widget.onChosen(named, pin, kind),
          busy: widget.busy,
          name: named,
        ),
      ],
    );
  }
}
