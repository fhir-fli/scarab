import 'dart:async';
import 'dart:math';

import 'package:fhir_r4/fhir_r4.dart';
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
const _shortField = 88.0;
const _yearField = 112.0;
const _phoneField = 224.0;

/// Registering a patient (the-tinkering patients-v15 formPage, accepted
/// 2026-12-13): a full-screen dialog (Material 3), Close and Save in the
/// top bar. Left out until designed: the photo (Grey 2026-12-14).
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

  TextEditingController _controller(String text, void Function(String) set) {
    final c = TextEditingController(text: text);
    c.addListener(() => set(c.text));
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
    for (final f in _focus.values) {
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
                (x) =>
                    !x.temporary &&
                    x.name != null &&
                    similarNames(x.name!, preview.name!),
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
      records.patient.copyWith(id: FhirString(id)),
      if (carer != null)
        carer(id).copyWith(id: FhirString(newResourceId(_random))),
      if (pregnancy != null)
        pregnancy(id).copyWith(id: FhirString(newResourceId(_random))),
    ];
    try {
      await _store.createAll(all);
      if (!mounted) return;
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
      double? width,
      bool numeric = false,
      int? maxLength,
      TextInputType? keyboard,
      bool words = false,
      bool showError = true,
      bool marked = false,
    }) {
      final box = TextField(
        controller: c,
        focusNode: error == null ? null : _focus[error],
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
          labelText: label,
          helperText: help,
          errorMaxLines: 3,
          helperMaxLines: 3,
          errorText: marked || (error != null && _has(error))
              ? (showError && error != null ? _errorText(l, error) : '')
              : null,
        ),
      );
      return width == null ? box : SizedBox(width: width, child: box);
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
      child: Wrap(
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
          child: Wrap(
            spacing: 16,
            runSpacing: _gap,
            children: [
              ConstrainedBox(
                constraints: const BoxConstraints(minWidth: 224),
                key: _where[RegisterError.name],
                child: IntrinsicWidth(
                  child: field(
                    _given,
                    l.rgGiven,
                    error: RegisterError.name,
                    words: true,
                  ),
                ),
              ),
              ConstrainedBox(
                constraints: const BoxConstraints(minWidth: 224),
                child: IntrinsicWidth(
                  child: field(
                    _family,
                    l.rgFamily,
                    help: l.rgOptional,
                    words: true,
                  ),
                ),
              ),
            ],
          ),
        ),
      check(l.rgNoName, temp != null, _noName),
      Padding(
        padding: const EdgeInsets.only(top: 12),
        child: field(_aka, l.rgAka, help: l.rgOptional),
      ),
      group(
        l.rgDob,
        key: _where[RegisterError.birthDateMissing],
        error: _f.birthDateUnknown ? null : dobError,
        [
          if (_f.birthDateUnknown)
            Wrap(
              spacing: 16,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                KeyedSubtree(
                  key: _where[RegisterError.age],
                  child: field(
                    _age,
                    l.rgAge,
                    error: RegisterError.age,
                    width: _shortField,
                    numeric: true,
                    maxLength: 3,
                    showError: false,
                  ),
                ),
                choice(
                  [(AgeUnit.years, l.rgYears), (AgeUnit.months, l.rgMonths)],
                  _f.ageUnit,
                  (u) => _set(() => _f.ageUnit = u),
                ),
              ],
            )
          else
            Wrap(
              spacing: 16,
              runSpacing: 8,
              children: [
                field(
                  _day,
                  l.rgDay,
                  error: RegisterError.birthDateMissing,
                  width: _shortField,
                  numeric: true,
                  maxLength: 2,
                  showError: false,
                  marked: dobError != null,
                ),
                field(
                  _month,
                  l.rgMonth,
                  width: _shortField,
                  numeric: true,
                  maxLength: 2,
                  marked: dobError != null,
                ),
                field(
                  _year,
                  l.rgYear,
                  width: _yearField,
                  numeric: true,
                  maxLength: 4,
                  marked: dobError != null,
                ),
              ],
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
          check(
            l.rgDobUnknown,
            _f.birthDateUnknown,
            (v) => _set(() => _f.birthDateUnknown = v, const [
              RegisterError.birthDateMissing,
              RegisterError.birthDateWrong,
              RegisterError.age,
            ]),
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
      Padding(
        padding: const EdgeInsets.only(top: _gap),
        child: Wrap(
          spacing: 16,
          runSpacing: _gap,
          children: [
            ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 224),
              child: IntrinsicWidth(
                child: field(_lives, l.rgLives, help: l.rgLivesHelp),
              ),
            ),
            field(
              _phone,
              l.rgPhone,
              help: l.rgOptional,
              width: _phoneField,
              keyboard: TextInputType.phone,
            ),
          ],
        ),
      ),
      const SizedBox(height: 32),
    ];

    // Not closed while saving: the result is what the Patients screen
    // needs to show the new patient and their number.
    return PopScope(
      canPop: !_saving,
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            tooltip: l.rgClose,
            icon: const Icon(Icons.close),
            onPressed: _saving ? null : () => Navigator.pop(context),
          ),
          title: Text(l.rgTitle),
          actions: [
            Padding(
              padding: const EdgeInsetsDirectional.only(end: 8),
              child: FilledButton(
                onPressed: _saving ? null : () => unawaited(_save()),
                child: Text(l.rgSave),
              ),
            ),
          ],
        ),
        body: SafeArea(
          child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: formMaxWidth),
              child: ListView(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                children: form,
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
            PatientTiles(
              hits: [SearchHit(match)],
              similar: const {},
              today: today,
              actions: const RowActions(),
            ),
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
