import 'package:material_ui/material_ui.dart';
import 'package:scarab/core/security/pin_rules.dart';
import 'package:scarab/features/auth/screens/person_code_screens.dart';
import 'package:scarab/features/auth/widgets/new_pin_form.dart';
import 'package:scarab/l10n/l10n.dart';

/// Asks for a person's name, then their new PIN or password. Someone who
/// already signs in on another phone is added as the same person by the
/// code from that phone (ScanPersonCodeScreen).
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

  /// Called with the trimmed name, the PIN or password, entered twice, and
  /// the person's id from their other phone, if one was given.
  final void Function(
    String name,
    String pin,
    SecretKind kind,
    String? personId,
  )
  onChosen;
  final bool busy;

  @override
  State<NameThenPin> createState() => _NameThenPinState();
}

class _NameThenPinState extends State<NameThenPin> {
  final _name = TextEditingController();
  String? _named;

  /// The person's id from the phone they already use.
  String? _personId;

  Future<void> _scan() async {
    final id = await Navigator.of(context).push<String>(
      MaterialPageRoute(builder: (_) => const ScanPersonCodeScreen()),
    );
    if (id != null && mounted) setState(() => _personId = id);
  }

  Widget _linked(BuildContext context) {
    final l10n = context.l10n;
    final id = _personId;
    if (id == null) {
      return TextButton.icon(
        key: const ValueKey('person-from-other-phone'),
        icon: const Icon(Icons.qr_code_scanner),
        label: Text(l10n.personFromOtherPhone),
        onPressed: widget.busy ? null : _scan,
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          l10n.personCodeLinked,
          key: const ValueKey('person-code-linked'),
          textAlign: TextAlign.center,
        ),
        TextButton(
          key: const ValueKey('person-code-unlink'),
          onPressed: widget.busy
              ? null
              : () => setState(() => _personId = null),
          child: Text(l10n.personCodeUnlink),
        ),
      ],
    );
  }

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
          const SizedBox(height: 8),
          _linked(context),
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
        if (_personId != null) _linked(context),
        NewPinForm(
          onChosen: (pin, kind) => widget.onChosen(named, pin, kind, _personId),
          busy: widget.busy,
          name: named,
        ),
      ],
    );
  }
}
