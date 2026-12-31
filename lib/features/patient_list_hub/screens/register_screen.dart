import 'dart:async';
import 'dart:math';

import 'package:fhir_r4/fhir_r4.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scarab/core/fhir/fhir_store.dart';
import 'package:scarab/core/fhir/patient_facts.dart';
import 'package:scarab/core/fhir/registration.dart';
import 'package:scarab/core/security/access.dart';
import 'package:scarab/core/security/session.dart';
import 'package:scarab/features/patient_list_hub/widgets/patient_views.dart';
import 'package:scarab/l10n/l10n.dart';
import 'package:scarab/shared/providers/store_provider.dart';
import 'package:scarab/shared/widgets/text_menu.dart';

/// What the register form ended with.
sealed class RegisterOutcome {
  const RegisterOutcome(this.patientId);
  final String patientId;
}

/// A new patient was stored.
class NewPatient extends RegisterOutcome {
  const NewPatient(super.patientId, {required this.name, required this.number});
  final String name;
  final String number;
}

/// The same-person check found them already on the phone.
class AlreadyHere extends RegisterOutcome {
  const AlreadyHere(super.patientId);
}

/// The form is as wide as patients-v15's (45rem).
const formMaxWidth = 720.0;
const _gap = 24.0;

/// Every box and button shares the form's left and right edges, as in
/// Google Contacts, Simple and OpenMRS on a phone; Material 3 lets text
/// fields span a compact screen (UI-EVIDENCE §14). Boxes that share a row
/// split it, as Simple's age and birth date do.
///
/// Given and family names sit side by side only when each gets this much.
const _nameMin = 224.0;

/// Room either side of a box's label: drawn with Scarab's theme on a
/// Pixel 7, the label starts 16 in from the border.
const double _labelRoom = 2 * 16.0;

/// Registering a patient (the-tinkering patients-v15 formPage, accepted
/// 2026-12-13), laid out as Simple's patient entry
/// (simpledotorg/simple-android screen_manual_patient_entry.xml, read
/// 2026-12-16): Age "Or" Date of birth on one row, whichever is typed in
/// hiding the other; optional fields say so in their label (GOV.UK);
/// choices of three or more stacked (GOV.UK and NHS radios: stacked on
/// small screens; OpenMRS 3 sex field); Save pinned under the form. What
/// widely used apps agree on (UI-EVIDENCE §14, read 2026-12-17): rarely
/// used fields behind "Add ..." buttons (Google and Samsung Contacts,
/// Baymard); an error shown on leaving its box (Apple HIG, Google Open
/// Health Stack); closing with something typed asks first (Material 3
/// full-screen dialog, Apple HIG modality). Left out until designed: the
/// photo (Grey 2026-12-14).
class RegisterScreen extends ConsumerStatefulWidget {
  const RegisterScreen({required this.form, required this.all, super.key});

  /// The answers it opens with: the name typed in the search.
  final RegisterForm form;

  /// Everyone on this phone: for the same-person check, the record
  /// numbers and temporary names already used.
  final List<PatientFacts> all;

  @override
  ConsumerState<RegisterScreen> createState() => _RegisterState();
}

class _RegisterState extends ConsumerState<RegisterScreen> {
  late final RegisterForm _f = widget.form;
  final _random = Random.secure();
  List<RegisterError> _errors = const [];
  bool _saving = false;

  late final TextEditingController _given = _controller(
    _f.given,
    (v) => _f.given = v,
  );
  late final TextEditingController _family = _controller(
    _f.family,
    (v) => _f.family = v,
  );
  late final TextEditingController _aka = _controller(
    _f.aka,
    (v) => _f.aka = v,
  );
  late final TextEditingController _day = _controller(
    _f.day,
    (v) => _f.day = v,
  );
  late final TextEditingController _month = _controller(
    _f.month,
    (v) => _f.month = v,
  );
  late final TextEditingController _year = _controller(
    _f.year,
    (v) => _f.year = v,
  );
  late final TextEditingController _age = _controller(
    _f.age,
    (v) => _f.age = v,
  );
  late final TextEditingController _caregiver = _controller(
    _f.caregiver,
    (v) => _f.caregiver = v,
  );
  late final TextEditingController _lives = _controller(
    _f.lives,
    (v) => _f.lives = v,
  );
  late final TextEditingController _phone = _controller(
    _f.phone,
    (v) => _f.phone = v,
  );

  final Map<RegisterError, FocusNode> _focus = {
    for (final e in RegisterError.values) e: FocusNode(),
  };
  final _monthFocus = FocusNode();

  /// Boxes that move between rows (narrow screen, Age shown or hidden,
  /// names side by side or stacked) keep their text field, and with it
  /// the keyboard, only under a key of their own.
  final GlobalKey _familyKey = GlobalKey();
  final GlobalKey _dayKey = GlobalKey();
  final GlobalKey _monthKey = GlobalKey();
  final GlobalKey _yearKey = GlobalKey();
  final _yearFocus = FocusNode();
  final _akaFocus = FocusNode();
  final _livesFocus = FocusNode();
  final _phoneFocus = FocusNode();

  /// Rarely used fields wait behind an "Add ..." button until tapped,
  /// unless the form opens with something in them.
  late bool _showAka = _f.aka.trim().isNotEmpty;
  late bool _showLives = _f.lives.trim().isNotEmpty;
  late bool _showPhone = _f.phone.trim().isNotEmpty;

  /// Every answer, to tell whether anything was typed or picked since
  /// the form opened.
  List<Object?> _answers() => [
    _f.given, _f.family, _f.temporaryName, _f.aka, _f.day, _f.month, //
    _f.year, _f.age, _f.ageUnit, _f.sex, _f.pregnant, //
    _f.askPregnancyAnyway, _f.caregiver, _f.multipleBirth, _f.lives, //
    _f.phone,
  ];

  late final List<Object?> _opened;

  bool get _changed => !listEquals(_answers(), _opened);

  @override
  void initState() {
    super.initState();
    _opened = _answers();
    for (final n in _dateFocus) {
      n.addListener(_leftDate);
    }
    _focus[RegisterError.age]!.addListener(_leftAge);
  }

  List<FocusNode> get _dateFocus => [
    _focus[RegisterError.birthDateMissing]!,
    _monthFocus,
    _yearFocus,
  ];

  /// A date is checked once the cursor leaves all three of its boxes,
  /// not while moving between them.
  void _leftDate() {
    if (_dateFocus.any((n) => n.hasFocus)) return;
    if (<String>[_f.day, _f.month, _f.year].every((x) => x.trim().isEmpty)) {
      return;
    }
    // Something typed answers an earlier "missing" from Save; validate
    // never gives both, so recheck the two together.
    _checkNow(const [
      RegisterError.birthDateMissing,
      RegisterError.birthDateWrong,
    ]);
  }

  void _leftAge() {
    if (_focus[RegisterError.age]!.hasFocus) return;
    _checkNow(const [RegisterError.age]);
  }

  /// Shows or clears [kinds] as Save would find them now. Only errors
  /// about something typed: a box left empty is said at Save.
  void _checkNow(List<RegisterError> kinds) {
    if (!mounted) return;
    final now = validate(_f, _today).where(kinds.contains).toList();
    setState(() {
      _errors = [
        for (final e in _errors)
          if (!kinds.contains(e)) e,
        ...now,
      ];
    });
  }

  void _open(void Function() show, FocusNode focus) {
    setState(show);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) focus.requestFocus();
    });
  }

  /// Closing with something typed asks first (Material 3 full-screen
  /// dialog; Apple HIG modality).
  Future<void> _askToDiscard() async {
    final l = context.l10n;
    final discard = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(l.rgDiscardTitle),
        content: Text(l.rgDiscardBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: Text(l.rgKeepEditing),
          ),
          TextButton(
            onPressed: () => Navigator.pop(c, true),
            child: Text(l.rgDiscard),
          ),
        ],
      ),
    );
    if ((discard ?? false) && mounted) Navigator.pop(context);
  }

  TextEditingController _controller(String text, void Function(String) set) {
    final c = TextEditingController(text: text);
    c.addListener(() {
      set(c.text);
      // An age typed with no date of birth is the estimate; anything in
      // the date boxes makes it a date of birth (Simple: never both).
      final unknown =
          _f.age.trim().isNotEmpty &&
          <String>[_f.day, _f.month, _f.year].every((x) => x.trim().isEmpty);
      if (unknown != _f.birthDateUnknown) {
        _f.birthDateUnknown = unknown;
        // Switching between age and date answers the old errors of
        // both, as the tick box it replaces did.
        _errors = [
          for (final e in _errors)
            if (!const [
              RegisterError.birthDateMissing,
              RegisterError.birthDateWrong,
              RegisterError.age,
            ].contains(e))
              e,
        ];
      }
    });
    return c;
  }

  @override
  void dispose() {
    for (final c in [
      _given, _family, _aka, _day, _month, _year, _age, //
      _caregiver, _lives, _phone,
    ]) {
      c.dispose();
    }
    for (final f in [
      ..._focus.values, _monthFocus, _yearFocus, _akaFocus, //
      _livesFocus, _phoneFocus,
    ]) {
      f.dispose();
    }
    super.dispose();
  }

  DateTime get _today => ref.read(clockProvider)();

  FhirStore get _store => ref.read(fhirStoreProvider);

  /// Pregnancy is asked only when a clinician registers (Grey
  /// 2026-12-14): a role that may record observations.
  bool get _recordsPregnancy =>
      _store.allows(Interaction.create, 'Observation');

  bool _has(RegisterError e) => _errors.contains(e);

  /// Changes the form and drops the errors the change answers
  /// (patients-v15: a choice clears its own error).
  void _set(void Function() change, [List<RegisterError> answers = const []]) {
    setState(() {
      change();
      _errors = [
        for (final e in _errors)
          if (!answers.contains(e)) e,
      ];
    });
  }

  String _errorText(AppLocalizations l, RegisterError e) => switch (e) {
    RegisterError.name => l.rgErrName,
    RegisterError.birthDateMissing => l.rgErrDobMissing,
    RegisterError.birthDateWrong => l.rgErrDobWrong,
    RegisterError.age => l.rgErrAge,
    RegisterError.sex => l.rgErrSex,
  };

  /// Where each error is shown: scrolled to when it is the first.
  final Map<RegisterError, GlobalKey> _where = {
    RegisterError.name: GlobalKey(),
    RegisterError.birthDateMissing: GlobalKey(),
    RegisterError.age: GlobalKey(),
    RegisterError.sex: GlobalKey(),
  };

  /// The two date errors share Day's place and cursor (patients-v15: the
  /// date error focuses Day).
  RegisterError _home(RegisterError e) =>
      e == RegisterError.birthDateWrong ? RegisterError.birthDateMissing : e;

  Future<void> _save() async {
    if (_saving) return;
    final today = _today;
    final errors = validate(_f, today);
    if (errors.isNotEmpty) {
      setState(() => _errors = errors);
      final first = _home(errors.first);
      _focus[first]!.requestFocus();
      final at = _where[first]!.currentContext;
      if (at != null && at.mounted) {
        await Scrollable.ensureVisible(at, alignment: 0.2);
      }
      return;
    }
    setState(() => _saving = true);
    try {
      await _checkThenCommit(today);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _checkThenCommit(DateTime today) async {
    // The same-person check (patients-v15 save): someone not temporary
    // whose name is similar.
    final preview = PatientFacts.of(
      recordsOf(
        _f,
        number: '',
        today: today,
        now: today,
        recordsPregnancy: false,
      ).patient,
    );
    final match = _f.noName
        ? null
        : widget.all
              .where(
                (x) => !x.temporary && x.name != null && x.similarTo(preview),
              )
              .firstOrNull;
    if (match != null) {
      final same = await showDialog<bool>(
        context: context,
        builder: (_) => _SamePerson(match: match, registering: preview),
      );
      if (!mounted || same == null) return;
      if (same) {
        Navigator.pop(context, AlreadyHere(match.id));
        return;
      }
    }
    await _commit(preview);
  }

  /// Stores the patient and what goes with them in one transaction: all
  /// of them or none, so a failure never leaves half a registration that
  /// a second Save would duplicate.
  Future<void> _commit(PatientFacts preview) async {
    final number = newRecordNumber(_random, {
      for (final x in widget.all) ?x.number,
    });
    final records = recordsOf(
      _f,
      number: number,
      today: _today,
      now: _today,
      recordsPregnancy: _recordsPregnancy,
    );
    final id = newResourceId(_random);
    final carer = records.caregiver;
    final pregnancy = records.pregnancy;
    final all = <Resource>[
      records.patient.copyWith(id: FhirId(id)),
      if (carer != null) carer(id).copyWith(id: FhirId(newResourceId(_random))),
      if (pregnancy != null)
        pregnancy(id).copyWith(id: FhirId(newResourceId(_random))),
    ];
    try {
      final stored = await _store.createAll(all);
      if (!mounted) return;
      // Nothing was stored: the store already holds one of these ids. Again
      // with new ones.
      if (!stored) return await _commit(preview);
      Navigator.pop(
        context,
        NewPatient(id, name: preview.name ?? '', number: number),
      );
    } on Exception catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(context.l10n.errorDetail('$e'))));
    }
  }

  void _noName(bool on) => _set(() {
    _f.temporaryName = on
        ? newTemporaryName(_random, temporaryNamesGiven(widget.all))
        : null;
  }, const [RegisterError.name]);

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final today = _today;
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    String? err(RegisterError e) => _has(e) ? _errorText(l, e) : null;

    Widget field(
      TextEditingController c,
      String label, {
      RegisterError? error,
      String? help,
      bool numeric = false,
      int? maxLength,
      TextInputType? keyboard,
      bool words = false,
      bool showError = true,
      bool marked = false,
      bool optional = false,
      FocusNode? focus,
    }) {
      final box = TextField(
        autofillHints: null,
        contextMenuBuilder: scarabTextMenu,
        controller: c,
        focusNode: focus ?? (error == null ? null : _focus[error]),
        keyboardType: numeric ? TextInputType.number : keyboard,
        inputFormatters: [
          if (numeric) FilteringTextInputFormatter.digitsOnly,
          if (maxLength != null) LengthLimitingTextInputFormatter(maxLength),
        ],
        textCapitalization: words
            ? TextCapitalization.words
            : TextCapitalization.none,
        autocorrect: false,
        // Every answer can change what the form asks next (a child's
        // birth year brings the caregiver question; patients-v15 redraws
        // on every input), so every field redraws it.
        onChanged: (_) => setState(() {}),
        decoration: InputDecoration(
          border: const OutlineInputBorder(),
          labelText: optional ? l.rgOptionalLabel(label) : label,
          helperText: help,
          errorText: marked || (error != null && _has(error))
              ? (showError && error != null ? _errorText(l, error) : '')
              : null,
        ),
      );
      return box;
    }

    Widget group(
      String legend,
      List<Widget> children, {
      String? error,
      Key? key,
    }) => Padding(
      key: key,
      padding: const EdgeInsets.only(top: _gap),
      child: Semantics(
        container: true,
        label: legend,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              legend,
              style: text.titleMedium?.copyWith(
                color: error == null ? null : scheme.error,
              ),
            ),
            const SizedBox(height: 8),
            ...children,
            if (error != null)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  error,
                  style: text.bodySmall?.copyWith(color: scheme.error),
                ),
              ),
          ],
        ),
      ),
    );

    Widget choice<T extends Object>(
      List<(T, String)> options,
      T? value,
      void Function(T) onPick, {
      FocusNode? focus,
    }) => Focus(
      focusNode: focus,
      // GOV.UK and NHS radios: side by side only for two short options;
      // otherwise stacked, as they are on a phone.
      child: options.length > 2
          ? RadioGroup<T>(
              groupValue: value,
              onChanged: (v) {
                if (v != null) onPick(v);
              },
              child: Column(
                children: [
                  for (final (v, label) in options)
                    RadioListTile<T>(
                      contentPadding: EdgeInsets.zero,
                      value: v,
                      title: Text(label),
                    ),
                ],
              ),
            )
          : Wrap(
              children: [
                SegmentedButton<T>(
                  emptySelectionAllowed: true,
                  segments: [
                    for (final (v, label) in options)
                      ButtonSegment(value: v, label: Text(label)),
                  ],
                  selected: {?value},
                  onSelectionChanged: (s) {
                    if (s.isNotEmpty) onPick(s.first);
                  },
                ),
              ],
            ),
    );

    // Google Contacts' full-width tonal "Add email" buttons.
    Widget add(String label, IconData icon, VoidCallback onPressed) => Padding(
      padding: const EdgeInsets.only(top: 12),
      child: FilledButton.tonalIcon(
        onPressed: onPressed,
        icon: Icon(icon),
        label: Text(label),
      ),
    );

    Widget check(String label, bool value, void Function(bool) onChanged) =>
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            value: value,
            title: Text(label),
            onChanged: (v) => onChanged(v ?? false),
          ),
        );

    final years = _f.years(today);
    final ageNow = years == null
        ? null
        : PatientFacts.of(
            recordsOf(
              _f,
              number: '',
              today: today,
              now: today,
              recordsPregnancy: false,
            ).patient,
          ).ageOn(today);
    final temp = _f.temporaryName;
    final askPregnancy = _recordsPregnancy && _f.asksPregnancy(today);
    final dobError =
        err(RegisterError.birthDateMissing) ??
        err(RegisterError.birthDateWrong);
    final ageEmpty = _f.age.trim().isEmpty;
    final dateEmpty = <String>[
      _f.day,
      _f.month,
      _f.year,
    ].every((x) => x.trim().isEmpty);

    final form = <Widget>[
      if (temp != null)
        Container(
          margin: const EdgeInsets.only(top: 16),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(
            color: scheme.surfaceContainer,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Text(l.rgTempNote(temp), style: text.bodyMedium),
        )
      else
        Padding(
          padding: const EdgeInsets.only(top: _gap),
          child: LayoutBuilder(
            builder: (context, box) {
              final given = KeyedSubtree(
                key: _where[RegisterError.name],
                child: field(
                  _given,
                  l.rgGiven,
                  error: RegisterError.name,
                  words: true,
                ),
              );
              final family = KeyedSubtree(
                key: _familyKey,
                child: field(
                  _family,
                  l.rgFamily,
                  optional: true,
                  words: true,
                ),
              );
              return box.maxWidth >= 2 * _nameMin + 16
                  ? Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 16,
                      children: [
                        Expanded(child: given),
                        Expanded(child: family),
                      ],
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: 16,
                      children: [given, family],
                    );
            },
          ),
        ),
      check(l.rgNoName, temp != null, _noName),
      if (_showAka)
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: field(_aka, l.rgAka, optional: true, focus: _akaFocus),
        )
      else
        add(
          l.rgAddAka,
          Icons.badge_outlined,
          () => _open(() => _showAka = true, _akaFocus),
        ),
      group(
        l.rgDob,
        key: _where[RegisterError.birthDateMissing],
        error: _f.birthDateUnknown ? null : dobError,
        [
          LayoutBuilder(
            builder: (context, box) {
              final age = dateEmpty
                  ? Expanded(
                      child: KeyedSubtree(
                        key: _where[RegisterError.age],
                        child: field(
                          _age,
                          l.rgAge,
                          error: RegisterError.age,
                          numeric: true,
                          maxLength: 3,
                          showError: false,
                          marked: dobError != null,
                        ),
                      ),
                    )
                  : null;
              final or = dateEmpty && ageEmpty
                  ? Text(l.rgOr, style: text.bodyLarge)
                  : null;
              final date = ageEmpty
                  ? [
                      Expanded(
                        child: KeyedSubtree(
                          key: _dayKey,
                          child: field(
                            _day,
                            l.rgDay,
                            error: RegisterError.birthDateMissing,
                            numeric: true,
                            maxLength: 2,
                            showError: false,
                            marked: dobError != null,
                          ),
                        ),
                      ),
                      Expanded(
                        child: KeyedSubtree(
                          key: _monthKey,
                          child: field(
                            _month,
                            l.rgMonth,
                            focus: _monthFocus,
                            numeric: true,
                            maxLength: 2,
                            marked: dobError != null,
                          ),
                        ),
                      ),
                      Expanded(
                        child: KeyedSubtree(
                          key: _yearKey,
                          child: field(
                            _year,
                            l.rgYear,
                            focus: _yearFocus,
                            numeric: true,
                            maxLength: 4,
                            marked: dobError != null,
                          ),
                        ),
                      ),
                    ]
                  : null;
              Widget row(List<Widget> children) =>
                  Row(spacing: 8, children: children);
              // Age and the date share one row, each box as wide as the
              // others, when every box can show its whole label in this
              // language and text size; otherwise Age sits above the date.
              double wide(String s) => (TextPainter(
                text: TextSpan(text: s, style: text.bodyLarge),
                textDirection: Directionality.of(context),
                textScaler: MediaQuery.textScalerOf(context),
              )..layout()).width;
              final label = [
                l.rgAge,
                l.rgDay,
                l.rgMonth,
                l.rgYear,
              ].map(wide).reduce(max);
              if (age != null &&
                  date != null &&
                  4 * (label + _labelRoom) + wide(l.rgOr) + 4 * 8 >
                      box.maxWidth) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 8,
                  children: [
                    row([age, ?or]),
                    row(date),
                  ],
                );
              }
              return row([
                ?age,
                ?or,
                if (_f.birthDateUnknown)
                  choice(
                    [
                      (AgeUnit.years, l.rgYears),
                      (AgeUnit.months, l.rgMonths),
                    ],
                    _f.ageUnit,
                    (u) => _set(() => _f.ageUnit = u),
                  ),
                ...?date,
              ]);
            },
          ),
          if (_f.birthDateUnknown && _has(RegisterError.age))
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                l.rgErrAge,
                style: text.bodySmall?.copyWith(color: scheme.error),
              ),
            ),
          if (ageNow != null)
            Padding(
              padding: const EdgeInsetsDirectional.only(top: 8, start: 16),
              child: Text(
                l.rgAgeIs(ageWords(l, ageNow)),
                style: text.bodyMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ),
        ],
      ),
      group(
        l.rgSex,
        key: _where[RegisterError.sex],
        error: err(RegisterError.sex),
        [
          choice(
            [
              (SexAnswer.female, l.rgFemale),
              (SexAnswer.male, l.rgMale),
              (SexAnswer.other, l.rgOther),
              (SexAnswer.unknown, l.rgNotKnown),
            ],
            _f.sex,
            (s) => _set(() {
              _f.sex = s;
              if (s == SexAnswer.female) _f.askPregnancyAnyway = false;
            }, const [RegisterError.sex]),
            focus: _focus[RegisterError.sex],
          ),
        ],
      ),
      if (askPregnancy)
        group(l.rgPregnant, [
          choice(
            [
              (PregnancyAnswer.yes, l.rgYes),
              (PregnancyAnswer.no, l.rgNo),
              (PregnancyAnswer.notKnown, l.rgNotKnown),
            ],
            _f.pregnant,
            (p) => _set(() => _f.pregnant = p),
          ),
        ])
      else if (_recordsPregnancy &&
          _f.sex != null &&
          _f.sex != SexAnswer.female)
        Padding(
          padding: const EdgeInsets.only(top: 16),
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton(
              onPressed: () => _set(() => _f.askPregnancyAnyway = true),
              child: Text(l.rgRecordPregnancy),
            ),
          ),
        ),
      if (_f.isChild(today)) ...[
        Padding(
          padding: const EdgeInsets.only(top: _gap),
          child: field(_caregiver, l.rgCaregiver, words: true),
        ),
        group(l.rgTwin, [
          choice(
            [
              (MultipleBirth.no, l.rgNo),
              (MultipleBirth.twin, l.rgTwinTwin),
              (MultipleBirth.tripletOrMore, l.rgTriplet),
            ],
            _f.multipleBirth,
            (m) => _set(() => _f.multipleBirth = m),
          ),
        ]),
      ],
      const SizedBox(height: 12),
      if (_showLives)
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: field(
            _lives,
            l.rgLives,
            help: l.rgLivesHelp,
            optional: true,
            focus: _livesFocus,
          ),
        )
      else
        add(
          l.rgAddLives,
          Icons.place_outlined,
          () => _open(() => _showLives = true, _livesFocus),
        ),
      if (_showPhone)
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: field(
            _phone,
            l.rgPhone,
            optional: true,
            keyboard: TextInputType.phone,
            focus: _phoneFocus,
          ),
        )
      else
        add(
          l.rgAddPhone,
          Icons.phone_outlined,
          () => _open(() => _showPhone = true, _phoneFocus),
        ),
      const SizedBox(height: 32),
    ];

    // Not closed while saving: the result is what the Patients screen
    // needs to show the new patient and their number.
    return PopScope(
      canPop: !_saving && !_changed,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !_saving) unawaited(_askToDiscard());
      },
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            tooltip: l.rgClose,
            icon: const Icon(Icons.close),
            onPressed: _saving ? null : () => Navigator.maybePop(context),
          ),
          title: Text(l.rgTitle),
        ),
        body: SafeArea(
          child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: formMaxWidth),
              child: Column(
                children: [
                  // Every question built at once, not a lazy list: Save
                  // scrolls to the first wrong answer, which a lazy list
                  // may have dropped once the form is longer than the
                  // screen above the pinned Save.
                  Expanded(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: form,
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                    child: SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        onPressed: _saving ? null : () => unawaited(_save()),
                        child: Text(l.rgSave),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// "Is this the same person?" (patients-v15 dialog dup): the patient
/// already on the phone, then who is being registered.
class _SamePerson extends ConsumerWidget {
  const _SamePerson({required this.match, required this.registering});

  final PatientFacts match;
  final PatientFacts registering;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l10n;
    final today = ref.read(clockProvider)();
    final r = registering;
    final facts = [
      bornLine(l, r, today),
      sexWords(l, r),
      ?r.lives,
    ].join(' · ');
    return AlertDialog(
      title: Text(l.rgDupTitle),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(l.rgDupBody),
            const SizedBox(height: 16),
            PatientTile(match, today: today, actions: const RowActions()),
            const SizedBox(height: 16),
            Text(l.rgRegistering(shownName(l, r), facts)),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: Text(l.rgDupNew),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          child: Text(l.rgDupSame),
        ),
      ],
    );
  }
}
