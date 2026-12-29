import 'package:material_ui/material_ui.dart';
import 'package:scarab/core/security/pin_rules.dart';
import 'package:scarab/core/security/roles.dart';
import 'package:scarab/features/auth/screens/person_code_screens.dart';
import 'package:scarab/features/auth/widgets/new_pin_form.dart';
import 'package:scarab/features/auth/widgets/work_form.dart';
import 'package:scarab/l10n/l10n.dart';
import 'package:scarab/shared/widgets/text_menu.dart';

/// Asks for a person's name, then what they do here (WorkForm), then their
/// new PIN or password (the-tinkering people-v1, accepted 2026-12-13: "Your
/// work" between the name and the PIN). Someone who already signs in on
/// another phone is added as the same person by the code from that phone
/// (ScanPersonCodeScreen).
///
/// The PIN pad shows only once there is a name, so a chosen PIN is never
/// thrown away for want of one (Grey on the device, 2026-11-28: "you should
/// put in your name ... before a pin number").
class NameThenPin extends StatefulWidget {
  const NameThenPin({
    required this.nameLabel,
    required this.onChosen,
    required this.forSelf,
    required this.offerAddsPeople,
    required this.alwaysAddsPeople,
    this.busy = false,
    super.key,
  });

  final String nameLabel;

  /// The person is setting up the phone for themselves (WorkForm.forSelf).
  final bool forSelf;

  /// The ability to add people is offered as a box (WorkForm.offerAddsPeople).
  final bool offerAddsPeople;

  /// They will be able to add people whatever is chosen
  /// (WorkForm.alwaysAddsPeople).
  final bool alwaysAddsPeople;

  /// Called with the trimmed name, what they do, the PIN or password,
  /// entered twice, and the person's id from their other phone, if one was
  /// given.
  final void Function(
    String name,
    Work work,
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

  /// What they do, once the work step is done.
  Work? _work;

  /// Going through the work step again, keeping what was chosen.
  bool _changingWork = false;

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
            autofillHints: null,
            contextMenuBuilder: scarabTextMenu,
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
          // Back to the name, then through the work step again with what
          // was chosen kept: one button, so the PIN pad stays on screen.
          onPressed: widget.busy
              ? null
              : () => setState(() {
                  _named = null;
                  _changingWork = _work != null;
                }),
          child: Text(l10n.nameChange),
        ),
        const SizedBox(height: 8),
        if (_personId != null) _linked(context),
        if (_work == null || _changingWork) ...[
          Text(
            widget.forSelf ? l10n.workTitleSelf : l10n.workTitleOther,
            style: Theme.of(context).textTheme.titleMedium,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 8),
          WorkForm(
            forSelf: widget.forSelf,
            offerAddsPeople: widget.offerAddsPeople,
            alwaysAddsPeople: widget.alwaysAddsPeople,
            initial: _work,
            busy: widget.busy,
            onDone: (work) => setState(() {
              _work = work;
              _changingWork = false;
            }),
          ),
        ] else ...[
          NewPinForm(
            onChosen: (pin, kind) =>
                widget.onChosen(named, _work!, pin, kind, _personId),
            busy: widget.busy,
            name: named,
          ),
        ],
      ],
    );
  }
}
