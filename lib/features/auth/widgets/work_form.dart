import 'package:material_ui/material_ui.dart';
import 'package:scarab/core/fhir/specialty.dart';
import 'package:scarab/core/security/roles.dart';
import 'package:scarab/features/auth/widgets/specialty_field.dart';
import 'package:scarab/l10n/l10n.dart';
import 'package:scarab/shared/widgets/text_menu.dart';

/// "Your work" or "Their work": roles as check boxes, occupation as a
/// drop-down and the optional specialty under it, between the name and
/// the PIN (the-tinkering people-v1,
/// accepted 2026-12-13). Material 3 checkbox list items and outlined
/// drop-down (Flutter CheckboxListTile, DropdownMenu).
class WorkForm extends StatefulWidget {
  const WorkForm({
    required this.forSelf,
    required this.offerAddsPeople,
    required this.alwaysAddsPeople,
    required this.onDone,
    this.initial,
    this.busy = false,
    super.key,
  });

  /// The person is choosing for themselves ("your" not "their").
  final bool forSelf;

  /// The person can add people whatever is chosen (setting up the phone,
  /// or added in a recovery session), so needs no other role.
  final bool alwaysAddsPeople;

  /// The ability to add people is one of the boxes (adding someone signed in,
  /// not setup or recovery, where the person always has it).
  final bool offerAddsPeople;

  final Work? initial;
  final bool busy;
  final void Function(Work work) onDone;

  @override
  State<WorkForm> createState() => _WorkFormState();
}

/// The drop-down's value for "Another occupation".
const _other = 'other';

class _WorkFormState extends State<WorkForm> {
  late final Set<ScarabRole> _roles = {...?widget.initial?.roles};
  late bool _addsPeople = widget.initial?.addsPeople ?? false;
  late String? _choice = switch (widget.initial?.occupation) {
    null => null,
    final o => o.code ?? _other,
  };
  late final _words = TextEditingController(
    text: widget.initial?.occupation.code == null
        ? widget.initial?.occupation.title
        : null,
  );
  late Specialty? _specialty = widget.initial?.specialty;
  bool _tried = false;

  @override
  void dispose() {
    _words.dispose();
    super.dispose();
  }

  bool get _needRole =>
      !widget.alwaysAddsPeople && _roles.isEmpty && !_addsPeople;
  bool get _needChoice => _choice == null;
  bool get _needWords => _choice == _other && _words.text.trim().isEmpty;

  void _next() {
    setState(() => _tried = true);
    if (_needRole || _needChoice || _needWords) return;
    final occupation = _choice == _other
        ? Occupation.other(_words.text.trim())
        : Occupation.usual.firstWhere((o) => o.code == _choice);
    widget.onDone(
      Work(
        roles: {..._roles},
        occupation: occupation,
        specialty: _specialty,
        addsPeople: _addsPeople || widget.alwaysAddsPeople,
      ),
    );
  }

  Widget _box(
    String label,
    String hint,
    bool value,
    ValueChanged<bool> on,
    Key key,
  ) => CheckboxListTile(
    key: key,
    value: value,
    onChanged: widget.busy ? null : (v) => setState(() => on(v ?? false)),
    title: Text(label),
    subtitle: Text(hint),
    controlAffinity: ListTileControlAffinity.leading,
    contentPadding: EdgeInsets.zero,
  );

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final error = Theme.of(context).colorScheme.error;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          widget.forSelf ? l10n.workRolesSelf : l10n.workRolesOther,
          style: Theme.of(context).textTheme.labelLarge,
        ),
        for (final r in ScarabRole.values)
          _box(
            roleName(l10n, r),
            roleHint(l10n, r),
            _roles.contains(r),
            (v) => v ? _roles.add(r) : _roles.remove(r),
            ValueKey('work-role-${r.name}'),
          ),
        if (widget.offerAddsPeople)
          _box(
            l10n.peopleCanAddPeople,
            l10n.peopleCanAddPeopleHint,
            _addsPeople,
            (v) => _addsPeople = v,
            const ValueKey('work-role-adds-people'),
          ),
        if (_tried && _needRole)
          Text(
            l10n.workNeedRole,
            key: const ValueKey('work-need-role'),
            style: TextStyle(color: error),
          ),
        if (widget.alwaysAddsPeople) ...[
          const SizedBox(height: 8),
          Card.filled(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Text(
                widget.forSelf
                    ? l10n.workYouCanAddPeople
                    : l10n.workTheyCanAddPeople,
                key: const ValueKey('work-always-adds-people'),
              ),
            ),
          ),
        ],
        const SizedBox(height: 16),
        DropdownMenu<String>(
          key: const ValueKey('work-occupation'),
          expandedInsets: EdgeInsets.zero,
          enabled: !widget.busy,
          initialSelection: _choice,
          label: Text(l10n.occupationLabel),
          hintText: l10n.occupationChoose,
          errorText: _tried && _needChoice
              ? (widget.forSelf
                    ? l10n.workNeedOccupationSelf
                    : l10n.workNeedOccupationOther)
              : null,
          helperText: widget.forSelf
              ? l10n.occupationHintSelf
              : l10n.occupationHintOther,
          onSelected: (v) => setState(() => _choice = v),
          dropdownMenuEntries: [
            for (final o in Occupation.usual)
              DropdownMenuEntry(value: o.code!, label: occupationName(l10n, o)),
            DropdownMenuEntry(value: _other, label: l10n.occupationOther),
          ],
        ),
        if (_choice == _other) ...[
          const SizedBox(height: 16),
          TextField(
            autofillHints: null,
            contextMenuBuilder: scarabTextMenu,
            key: const ValueKey('work-occupation-words'),
            controller: _words,
            enabled: !widget.busy,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              labelText: widget.forSelf
                  ? l10n.occupationOtherSelf
                  : l10n.occupationOtherLabel,
              errorText: _tried && _needWords ? l10n.workNeedOtherWords : null,
            ),
          ),
        ],
        const SizedBox(height: 16),
        SpecialtyField(
          key: const ValueKey('work-specialty'),
          value: _specialty,
          enabled: !widget.busy,
          onSelected: (s) => setState(() => _specialty = s),
        ),
        const SizedBox(height: 16),
        FilledButton(
          key: const ValueKey('work-next'),
          onPressed: widget.busy ? null : _next,
          child: Text(l10n.nameNext),
        ),
      ],
    );
  }
}

/// [r]'s name in the reader's language.
String roleName(AppLocalizations l10n, ScarabRole r) => switch (r) {
  ScarabRole.clinician => l10n.roleClinician,
  ScarabRole.registration => l10n.roleRegistration,
  ScarabRole.protection => l10n.roleProtection,
};

/// [o]'s name for one person, in the reader's language. ISCO-08 titles name
/// groups ("Nursing Professionals"); the screen names the person
/// ("Professional nurse"), and the ILO title stays in the record. Their own
/// words, and a code with no name here, show as stored.
String occupationName(AppLocalizations l10n, Occupation o) => switch (o.code) {
  '2211' => l10n.occ2211,
  '2212' => l10n.occ2212,
  '2221' => l10n.occ2221,
  '2222' => l10n.occ2222,
  '2240' => l10n.occ2240,
  '3221' => l10n.occ3221,
  '3258' => l10n.occ3258,
  '3253' => l10n.occ3253,
  '3344' => l10n.occ3344,
  '3252' => l10n.occ3252,
  '4132' => l10n.occ4132,
  '1342' => l10n.occ1342,
  _ => o.title,
};

/// What [r] may do, in the reader's language.
String roleHint(AppLocalizations l10n, ScarabRole r) => switch (r) {
  ScarabRole.clinician => l10n.roleClinicianHint,
  ScarabRole.registration => l10n.roleRegistrationHint,
  ScarabRole.protection => l10n.roleProtectionHint,
};
