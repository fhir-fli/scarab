import 'package:auto_route/auto_route.dart';
import 'package:fhir_r4/fhir_r4.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scarab/core/fhir/fhir_extensions.dart';
import 'package:scarab/core/fhir/patient_facts.dart';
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
  final AsyncValue<List<AllergyIntolerance>> allergies;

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

/// "Allergies (n)": red, as an allergy is a safety warning, and a tap
/// lists each one with its reactions.
class _AllergyButton extends StatelessWidget {
  const _AllergyButton({required this.allergies, required this.onAll});

  final AsyncValue<List<AllergyIntolerance>> allergies;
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
    final all = allergies.value;
    if (all == null) {
      return const SizedBox.square(
        dimension: 24,
        child: CircularProgressIndicator(strokeWidth: 3),
      );
    }
    final list = [
      for (final a in all)
        if (!isNoKnownAllergy(a) && !isNoKnownOfOneKind(a)) a,
    ];
    if (list.isEmpty) {
      // "No known food allergy" alone does not say none are known.
      return Text(
        all.any(isNoKnownAllergy) ? l.allergiesNone : l.noAllergies,
      );
    }

    return MenuAnchor(
      style: MenuStyle(
        maximumSize: WidgetStatePropertyAll(
          Size(360, MediaQuery.sizeOf(context).height * 0.7),
        ),
      ),
      builder: (context, menu, _) => FilledButton.icon(
        style: FilledButton.styleFrom(
          backgroundColor: scheme.errorContainer,
          foregroundColor: scheme.onErrorContainer,
          side: BorderSide(color: scheme.error, width: 2),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        ),
        onPressed: () => menu.isOpen ? menu.close() : menu.open(),
        icon: const Icon(Icons.warning_amber),
        label: Text(l.allergiesKnown(list.length)),
      ),
      menuChildren: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
          child: Text(
            l.allergiesTitle,
            style: TextStyle(
              color: scheme.onErrorContainer,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        for (final a in list) _AllergyRow(a),
        MenuItemButton(onPressed: onAll, child: Text(l.allergiesViewAll)),
      ],
    );
  }
}

class _AllergyRow extends StatelessWidget {
  const _AllergyRow(this.a);

  final AllergyIntolerance a;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    final reaction = a.reaction?.firstOrNull;
    final what = [
      for (final m in reaction?.manifestation ?? <CodeableConcept>[])
        m.text?.valueString ?? m.coding?.firstOrNull?.display?.valueString,
    ].nonNulls.join(', ');
    final severity = reaction?.severity?.valueString;
    final recorded = a.recordedDate?.valueDateTime == null
        ? null
        : writtenTime(l, a.recordedDate);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            a.code?.text?.valueString ??
                a.code?.coding?.firstOrNull?.display?.valueString ??
                '',
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
          Text(
            [
              if (what.isNotEmpty) what,
              if (severity != null) l.allergySeverity(severity),
            ].join(' · '),
            style: TextStyle(color: muted),
          ),
          if (recorded != null)
            Text(
              l.allergyRecorded(recorded),
              style: TextStyle(color: muted, fontSize: 12.5),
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
