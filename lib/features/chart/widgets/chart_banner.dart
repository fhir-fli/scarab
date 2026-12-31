import 'dart:math' as math;

import 'package:auto_route/auto_route.dart';
import 'package:fhir_r4/fhir_r4.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scarab/core/fhir/fhir_extensions.dart';
import 'package:scarab/core/fhir/patient_facts.dart';
import 'package:scarab/features/chart/allergy_record.dart';
import 'package:scarab/features/chart/chart_data.dart';
import 'package:scarab/features/chart/widgets/chart_card.dart';
import 'package:scarab/l10n/l10n.dart';
import 'package:scarab/shared/l10n_fhir.dart';

/// The patient banner (NHS CUI patient banner, visit-v44): who this is, in
/// the facts that identify them and rarely change, and their allergies.
/// On a phone (Grey 2026-12-20, shorter than visit-v48): back, photo and
/// name in one row, the name opening Demographics; under them the facts on
/// the left and the allergy button on the right. The menu is in the chart's
/// bottom bar there.
class ChartBanner extends StatelessWidget {
  const ChartBanner({
    required this.patient,
    required this.allergies,
    required this.phone,
    required this.onDemographics,
    required this.onAllAllergies,
    this.maxHeight,
    super.key,
  });

  /// The most a phone's banner may take; past it, the banner scrolls inside
  /// its own frame. Given by the chart, which sees the keyboard (inside the
  /// Scaffold the keyboard is already taken off).
  final double? maxHeight;

  final Patient patient;
  final AsyncValue<AllergyRecord> allergies;

  /// The phone layout.
  final bool phone;
  final VoidCallback onDemographics;
  final VoidCallback onAllAllergies;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final name = patient.mainName;
    final family = name?.family?.valueString ?? '';
    final given = (name?.given ?? []).map((g) => g.valueString).join(' ');
    // A birth date guessed from an estimated age is never shown as a date
    // of birth: "about" and the age instead.
    final estimated = isBirthDateEstimated(patient);
    final birth = estimated ? null : patient.birthDate?.valueDateTime;
    final about = estimated
        ? PatientFacts.of(patient).ageOn(DateTime.now())
        : null;
    final gender = genderIdentity(patient);

    final back = IconButton(
      tooltip: l.chartBack,
      onPressed: () => context.router.maybePop(),
      icon: const Icon(Icons.arrow_back),
    );
    // On a phone the photo sits beside back, in the name's row.
    final side = phone ? 40.0 : 52.0;
    final photo = Container(
      width: side,
      height: side,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: scheme.primaryContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        [given, family].map((s) => s.isEmpty ? '' : s[0]).join(),
        style: text.titleMedium?.copyWith(color: scheme.onPrimaryContainer),
      ),
    );
    final nameText = Text(
      bannerName(l, patient),
      style: text.titleLarge?.copyWith(fontWeight: FontWeight.w700),
    );
    final facts = Wrap(
      spacing: 14,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (birth != null) _Fact(l.bannerDob, patient.birthDate!.valueString!),
        // An age only from a full date: a year or month alone leaves
        // it a year uncertain.
        if (birth != null && patient.birthDate!.valueString!.length == 10)
          _Fact('', l.bannerAge(yearsOld(birth))),
        if (about != null)
          _Fact('', l.ptAbout(l.ptAge(about.count, about.unit.name))),
        if (l.genderOf(patient) case final sex?) _Fact(l.bannerSex, sex),
        if (gender != null) _Fact(l.bannerGender, gender),
        for (final id in patient.identifier ?? <Identifier>[])
          if (id.value?.valueString case final v?) _Fact(l.bannerNumber, v),
        if (!phone)
          TextButton(
            onPressed: onDemographics,
            child: Text(l.bannerDemographics),
          ),
      ],
    );
    final who = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [nameText, facts],
    );
    // A phone has no room for the Demographics link on a line of its own:
    // the name opens Demographics, as tapping the patient header does in
    // Epic Haiku, and the arrow says it can be tapped.
    final phoneName = Semantics(
      button: true,
      hint: l.bannerDemographics,
      child: InkWell(
        onTap: onDemographics,
        borderRadius: BorderRadius.circular(8),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Row(
            children: [
              Flexible(child: nameText),
              Icon(Icons.chevron_right, color: scheme.onSurfaceVariant),
            ],
          ),
        ),
      ),
    );
    final allergy = _AllergyButton(
      allergies: allergies,
      onAll: onAllAllergies,
    );

    // Text set larger than 130% on the phone.
    final large = MediaQuery.textScalerOf(context).scale(10) > 13;
    final box = DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHigh,
        border: Border(bottom: BorderSide(color: scheme.outline, width: 2)),
      ),
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: 8, vertical: phone ? 2 : 8),
        child: !phone
            ? Row(
                children: [
                  back,
                  const SizedBox(width: 8),
                  photo,
                  const SizedBox(width: 14),
                  Expanded(child: who),
                  Flexible(child: allergy),
                ],
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      back,
                      const SizedBox(width: 4),
                      photo,
                      const SizedBox(width: 10),
                      Expanded(child: phoneName),
                    ],
                  ),
                  // The facts on the left, the allergies on the right; with
                  // large text, the allergies under the facts, as there is
                  // no room for two columns.
                  Padding(
                    padding: const EdgeInsetsDirectional.only(start: 8),
                    child: large
                        ? Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [facts, allergy],
                          )
                        : Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(child: facts),
                              const SizedBox(width: 8),
                              // Never cut short: in a long language the
                              // warning takes a second line.
                              Flexible(child: allergy),
                            ],
                          ),
                  ),
                ],
              ),
      ),
    );
    if (maxHeight == null) return box;
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: maxHeight!),
      child: SingleChildScrollView(child: box),
    );
  }
}

class _Fact extends StatelessWidget {
  const _Fact(this.label, this.value);

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Text.rich(
    TextSpan(
      children: [
        if (label.isNotEmpty) TextSpan(text: '$label '),
        TextSpan(
          text: value,
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
      ],
    ),
  );
}

/// The allergy button: what the patient's allergy record says, always in
/// the banner (NICE CG183 1.2.5: the record is seen by whoever prescribes).
/// With an allergy in force it is red, as an allergy is a safety warning,
/// and names how many; with none it says which of the other three states
/// the record is in. A tap lists each allergy with its reactions, or says
/// who last asked (the-tinkering allergies-v1, accepted 2026-12-28).
class _AllergyButton extends StatelessWidget {
  const _AllergyButton({required this.allergies, required this.onAll});

  final AsyncValue<AllergyRecord> allergies;
  final VoidCallback onAll;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    // Until the allergies are read, and if they cannot be, the banner says
    // so: an empty place could be read as no allergies.
    if (allergies.hasError) {
      return Text(l.allergiesUnread, style: TextStyle(color: scheme.error));
    }
    final record = allergies.value;
    if (record == null) {
      return const SizedBox.square(
        dimension: 24,
        child: CircularProgressIndicator(strokeWidth: 3),
      );
    }
    final listed = record.active.isNotEmpty;
    final screen = MediaQuery.sizeOf(context);
    // The keyboard's height is read from the view: inside the chart's
    // Scaffold it is already taken off what MediaQuery reports, and the
    // popup is drawn over the whole screen.
    final view = View.of(context);
    final keyboard = view.viewInsets.bottom / view.devicePixelRatio;
    final height = (screen.height - keyboard) * 0.7;
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(8),
    );

    return MenuAnchor(
      style: MenuStyle(
        maximumSize: WidgetStatePropertyAll(Size(_popupWidth, height)),
      ),
      builder: (context, menu, _) {
        void toggle() => menu.isOpen ? menu.close() : menu.open();
        return listed
            ? FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: scheme.errorContainer,
                  foregroundColor: scheme.onErrorContainer,
                  side: BorderSide(color: scheme.error, width: 2),
                  shape: shape,
                ),
                onPressed: toggle,
                icon: const Icon(Icons.warning_amber),
                label: Text(l.allergiesKnown(record.active.length)),
              )
            : OutlinedButton.icon(
                style: OutlinedButton.styleFrom(shape: shape),
                onPressed: toggle,
                iconAlignment: IconAlignment.end,
                icon: const Icon(Icons.arrow_drop_down),
                label: Text(switch (record.state) {
                  AllergyState.noneKnown => l.allergiesNone,
                  AllergyState.couldNotAsk => l.allergiesCouldNotAsk,
                  _ => l.allergiesNotAsked,
                }),
              );
      },
      menuChildren: [
        // A menu lays its children out as wide as their words and cuts
        // what passes its edge (material_ui menu_anchor.dart, _MenuPanel:
        // IntrinsicWidth in an UnconstrainedBox with Clip.hardEdge, read
        // 2026-12-30). A set width makes long lines wrap, so a severity or
        // a name at the end of a line is never cut off.
        SizedBox(
          width: math.min(_popupWidth, screen.width - 2 * _popupMargin),
          child: _AllergyPopup(record: record, onAll: onAll, height: height),
        ),
      ],
    );
  }
}

/// The popup's width where the screen has room, and the room left each
/// side of it on a narrower screen.
const _popupWidth = 360.0;
const _popupMargin = 8.0;

/// What the allergy button opens: every allergy in force, or what the
/// record says with none; under it the link to the Allergies page. The
/// list scrolls in its own frame, with its bar always shown so a long list
/// is seen to be longer than its frame, and the link stays in reach.
class _AllergyPopup extends StatefulWidget {
  const _AllergyPopup({
    required this.record,
    required this.onAll,
    required this.height,
  });

  final AllergyRecord record;
  final VoidCallback onAll;

  /// The most the menu may take of the screen's height.
  final double height;

  @override
  State<_AllergyPopup> createState() => _AllergyPopupState();
}

class _AllergyPopupState extends State<_AllergyPopup> {
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final record = widget.record;
    final listed = record.active.isNotEmpty;
    return ConstrainedBox(
      // Less the menu's own padding above and below.
      constraints: BoxConstraints(maxHeight: widget.height - 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
            child: Text(
              listed ? l.allergiesTitle : l.sectionAllergies,
              style: TextStyle(
                color: listed ? scheme.onErrorContainer : null,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          Flexible(
            child: Scrollbar(
              controller: _scroll,
              thumbVisibility: true,
              child: SingleChildScrollView(
                controller: _scroll,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Each row takes the keyboard's focus in turn, and the
                    // list scrolls to the row in focus: with a keyboard
                    // alone every allergy can be reached.
                    for (final a in record.active)
                      _FocusRow(child: _AllergyRow(a)),
                    if (!listed) _AllergyStatus(record),
                    // "No known food allergy" and its like: shown as
                    // recorded, never as an allergy or as none known.
                    for (final a in record.oneKind)
                      _FocusRow(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                          child: Text(allergyName(l, a)),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
          MenuItemButton(
            onPressed: widget.onAll,
            child: Text(listed ? l.allergiesViewAll : l.allergiesOpen),
          ),
        ],
      ),
    );
  }
}

/// A row the keyboard can move to, marked while it has the focus.
class _FocusRow extends StatefulWidget {
  const _FocusRow({required this.child});

  final Widget child;

  @override
  State<_FocusRow> createState() => _FocusRowState();
}

class _FocusRowState extends State<_FocusRow> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    return Focus(
      onFocusChange: (f) => setState(() => _focused = f),
      // An outline in the theme's main colour: a tint of the surface is
      // too faint to see (WCAG 2.2, 1.4.11, asks 3 to 1 for a focus mark).
      child: DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
          border: _focused
              ? Border.all(
                  color: Theme.of(context).colorScheme.primary,
                  width: 2,
                )
              : null,
        ),
        child: widget.child,
      ),
    );
  }
}

/// The substance of [a], or that none is recorded: never a blank line.
String allergyName(AppLocalizations l, AllergyIntolerance a) {
  final words = allergySubstance(a);
  if (words.isEmpty) return l.allergySubstanceNone;
  // "No known food allergy" recorded as a code with no words: its name,
  // never the bare number.
  final codes = [
    for (final c in a.code?.coding ?? <Coding>[]) ?c.code?.valueString,
  ];
  if (!codes.contains(words)) return words;
  final named = l.allergyNoKnownKind(words);
  return named.isEmpty ? words : named;
}

/// With no allergy in force: what the record says, and who last asked.
class _AllergyStatus extends StatelessWidget {
  const _AllergyStatus(this.record);

  final AllergyRecord record;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    final asked = allergyAskedWords(l, record);
    final why = record.couldNotAskWhy?.trim() ?? '';
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            switch (record.state) {
              AllergyState.noneKnown => l.allergiesNone,
              AllergyState.couldNotAsk =>
                why.isEmpty
                    ? l.allergiesCouldNotAsk
                    : l.allergiesCouldNotAskWhy(why),
              _ => l.allergiesNotAskedYet,
            },
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
          if (asked != null)
            Text(asked, style: TextStyle(color: muted, fontSize: 12.5)),
        ],
      ),
    );
  }
}

/// Who last confirmed [record] and when, in words; for a record that says
/// could not ask, who recorded that and when. "Not confirmed yet" when
/// allergies or none known are on record and no list confirms them. Null
/// when nobody has asked.
String? allergyAskedWords(AppLocalizations l, AllergyRecord record) {
  if (record.state == AllergyState.notAsked) return null;
  final asked = record.confirmed;
  // As precise as the list's date was written: no time is made up for a
  // day, nor a day for a year.
  final when = asked == null ? '' : writtenTime(l, record.list?.date);
  if (asked == null || when.isEmpty) return l.allergiesNotConfirmed;
  final who = asked.by?.display?.valueString?.trim() ?? '';
  if (record.state == AllergyState.couldNotAsk) {
    return who.isEmpty
        ? l.allergiesTriedAt(when)
        : l.allergiesTriedBy(when, who);
  }
  return who.isEmpty
      ? l.allergiesConfirmedAt(when)
      : l.allergiesConfirmedBy(when, who);
}

/// When the allergy [a] began or was identified (AllergyIntolerance
/// onset[x]), in words: a date as precise as it was written, the words
/// given, an age, a span of dates, or a span of ages. A span with one end
/// says which end it has. Null when none is recorded.
String? allergyWhenWords(AppLocalizations l, AllergyIntolerance a) {
  final words = switch (a.onsetX) {
    final FhirDateTime d => writtenTime(l, d),
    final FhirString s => s.valueString?.trim() ?? '',
    final Age age => switch (ageYears(age)) {
      final years? => l.atAge(years),
      null => ageText(l, age),
    },
    final Period p => switch ((
      writtenTime(l, p.start),
      writtenTime(l, p.end),
    )) {
      ('', '') => '',
      (final from, '') => l.allergyWhenFrom(from),
      ('', final to) => l.allergyWhenUntil(to),
      (final from, final to) => '$from – $to',
    },
    final Range r => ageRangeText(l, r),
    _ => '',
  };
  return words.isEmpty ? null : words;
}

/// One reaction of an allergy in words: its signs, its severity, when it
/// began; and what was written about it. A severity outside the three
/// codes is shown as written, never dropped.
List<String> allergyReactionLines(
  AppLocalizations l,
  AllergyIntoleranceReaction r,
) {
  final severity = r.severity?.valueString?.trim() ?? '';
  final named = severity.isEmpty ? '' : l.allergySeverity(severity);
  return [
    [
      r.manifestation
          .map(reactionWords)
          .where((w) => w.isNotEmpty)
          .join(l.listComma),
      if (named.isEmpty) severity else named,
      writtenTime(l, r.onset),
    ].where((s) => s.isNotEmpty).join(' · '),
    r.description?.valueString?.trim() ?? '',
  ].where((s) => s.isNotEmpty).toList();
}

class _AllergyRow extends StatelessWidget {
  const _AllergyRow(this.a);

  final AllergyIntolerance a;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    // Every reaction, each with its own severity: a record from elsewhere
    // may hold several.
    final reactions = [
      for (final r in a.reaction ?? <AllergyIntoleranceReaction>[])
        ...allergyReactionLines(l, r),
    ];
    final when = allergyWhenWords(l, a);
    final recorded = a.recordedDate?.valueDateTime == null
        ? null
        : writtenTime(l, a.recordedDate);
    final small = TextStyle(color: muted, fontSize: 12.5);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            allergyName(l, a),
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
          if (reactions.isEmpty)
            Text(l.allergyReactionNone, style: TextStyle(color: muted))
          else
            for (final r in reactions) Text(r, style: TextStyle(color: muted)),
          Wrap(
            spacing: 12,
            children: [
              Text(
                when == null ? l.allergyWhenNone : l.allergyWhen(when),
                style: small,
              ),
              if (recorded != null)
                Text(l.allergyRecorded(recorded), style: small),
            ],
          ),
        ],
      ),
    );
  }
}

/// The patient's name as the banner shows it: family, given; or the
/// app's usual name when there is no family name. The log of who looked
/// names the patient the same way.
String bannerName(AppLocalizations l, Patient patient) {
  final name = patient.mainName;
  final family = name?.family?.valueString ?? '';
  final given = (name?.given ?? []).map((g) => g.valueString).join(' ');
  return family.isEmpty ? l.patientName(patient) : '$family, $given';
}
