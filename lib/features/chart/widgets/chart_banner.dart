import 'package:auto_route/auto_route.dart';
import 'package:fhir_r4/fhir_r4.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scarab/features/chart/chart_data.dart';
import 'package:scarab/l10n/l10n.dart';
import 'package:scarab/shared/l10n_fhir.dart';

const _genderIdentity =
    'http://hl7.org/fhir/StructureDefinition/individual-genderIdentity';

/// The patient banner (NHS CUI patient banner, visit-v44): who this is, in
/// the facts that identify them and rarely change, and their allergies.
/// On a phone it takes two rows: buttons and allergies, then the person.
class ChartBanner extends StatelessWidget {
  const ChartBanner({
    required this.patient,
    required this.allergies,
    required this.onMenu,
    required this.onDemographics,
    required this.onAllAllergies,
    super.key,
  });

  final Patient patient;
  final AsyncValue<List<AllergyIntolerance>> allergies;

  /// Opens the menu; null where the menu is always shown.
  final VoidCallback? onMenu;
  final VoidCallback onDemographics;
  final VoidCallback onAllAllergies;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final name = patient.name?.firstOrNull;
    final family = name?.family?.valueString ?? '';
    final given = (name?.given ?? []).map((g) => g.valueString).join(' ');
    final birth = patient.birthDate?.valueDateTime;
    final gender = _genderOf(patient);

    final back = IconButton(
      tooltip: l.chartBack,
      onPressed: () => context.router.maybePop(),
      icon: const Icon(Icons.arrow_back),
    );
    final photo = Container(
      width: 52,
      height: 52,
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
    final who = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          bannerName(l, patient),
          style: text.titleLarge?.copyWith(fontWeight: FontWeight.w700),
        ),
        Wrap(
          spacing: 14,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (birth != null)
              _Fact(l.bannerDob, patient.birthDate!.valueString!),
            if (birth != null) _Fact('', l.bannerAge(_years(birth))),
            if (l.genderOf(patient) case final sex?) _Fact(l.bannerSex, sex),
            if (gender != null) _Fact(l.bannerGender, gender),
            for (final id in patient.identifier ?? <Identifier>[])
              if (id.value?.valueString case final v?) _Fact(l.bannerNumber, v),
            TextButton(
              onPressed: onDemographics,
              child: Text(l.bannerDemographics),
            ),
          ],
        ),
      ],
    );
    final allergy = _AllergyButton(
      allergies: allergies,
      onAll: onAllAllergies,
    );

    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHigh,
        border: Border(bottom: BorderSide(color: scheme.outline, width: 2)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
        child: onMenu == null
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
                      IconButton(
                        tooltip: l.chartMenu,
                        onPressed: onMenu,
                        icon: const Icon(Icons.menu),
                      ),
                      // Never cut short: in a long language the warning
                      // takes a second line.
                      Expanded(
                        child: Align(
                          alignment: AlignmentDirectional.centerEnd,
                          child: allergy,
                        ),
                      ),
                    ],
                  ),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      photo,
                      const SizedBox(width: 8),
                      Expanded(child: who),
                    ],
                  ),
                ],
              ),
      ),
    );
  }

  static int _years(DateTime birth) {
    final now = DateTime.now();
    final had =
        now.month > birth.month ||
        (now.month == birth.month && now.day >= birth.day);
    return now.year - birth.year - (had ? 0 : 1);
  }

  /// The gender identity the patient gave, as written.
  static String? _genderOf(Patient p) {
    for (final e in p.extension_ ?? <FhirExtension>[]) {
      if (e.url.valueString != _genderIdentity) continue;
      for (final part in e.extension_ ?? <FhirExtension>[]) {
        if (part.url.valueString == 'value' && part.valueX is CodeableConcept) {
          final c = part.valueX! as CodeableConcept;
          return c.text?.valueString ??
              c.coding?.firstOrNull?.display?.valueString;
        }
      }
    }
    return null;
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

/// "Known allergies (n)": red, as an allergy is a safety warning, and a tap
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
        if (!isNoKnownAllergy(a)) a,
    ];
    if (list.isEmpty) {
      return Text(all.isEmpty ? l.noAllergies : l.allergiesNone);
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
    final recorded = a.recordedDate?.valueString;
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
              l.allergyRecorded(recorded.substring(0, 10)),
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
  final name = patient.name?.firstOrNull;
  final family = name?.family?.valueString ?? '';
  final given = (name?.given ?? []).map((g) => g.valueString).join(' ');
  return family.isEmpty ? l.patientName(patient) : '$family, $given';
}
