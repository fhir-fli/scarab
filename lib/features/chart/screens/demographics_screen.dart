import 'package:auto_route/auto_route.dart';
import 'package:fhir_r4/fhir_r4.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:material_ui/material_ui.dart';
import 'package:scarab/core/fhir/fhir_extensions.dart';
import 'package:scarab/features/chart/chart_data.dart';
import 'package:scarab/features/chart/widgets/chart_card.dart';
import 'package:scarab/l10n/l10n.dart';
import 'package:scarab/shared/l10n_fhir.dart';

const _estimatedAge =
    'http://fhir-fli.dev/bumblebee/StructureDefinition/estimated-age';

/// The Demographics & social needs page (the-tinkering visit-v42): who
/// the patient is and how to reach them, then the five core domains of the
/// AHC social needs screening tool, each Need, No need, Declined to answer
/// or Not asked, with the date asked.
@RoutePage()
class DemographicsScreen extends ConsumerWidget {
  const DemographicsScreen({
    @PathParam.inherit('patientId') required this.patientId,
    super.key,
  });

  final String patientId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l10n;
    Widget failed(Object e, StackTrace _) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: Text(l.loadFailed('$e')),
    );
    const loading = LinearProgressIndicator.new;
    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 88),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 4, 4, 8),
          child: Text(
            l.menuDemographics,
            style: Theme.of(context).textTheme.titleLarge,
          ),
        ),
        ChartCard(
          title: l.demCard,
          child: ref
              .watch(chartPatientProvider(patientId))
              .when(loading: loading, error: failed, data: _Demographics.new),
        ),
        ChartCard(
          title: l.snCard,
          child: ref
              .watch(socialNeedsProvider(patientId))
              .when(loading: loading, error: failed, data: _Needs.new),
        ),
      ],
    );
  }
}

/// A row of either card: the label, then the value; on a phone the label
/// takes its own line (visit-v42, under 600 px).
class _Row extends StatelessWidget {
  const _Row(this.label, this.value, [this.note]);

  final String label;
  final Widget value;
  final String? note;

  /// The prototype's label column on this page.
  static const _label = 150.0;
  static const _phone = 600.0;

  @override
  Widget build(BuildContext context) {
    final name = Text(
      label,
      style: const TextStyle(fontWeight: FontWeight.w600),
    );
    final end = [
      if (note case final n? when n.isNotEmpty) ...[
        const SizedBox(width: 12),
        Text(n, style: chartMuted(context)),
      ],
    ];
    // The prototype's breakpoint is the window's width, not the card's.
    return MediaQuery.sizeOf(context).width < _phone
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              name,
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: value),
                  ...end,
                ],
              ),
            ],
          )
        : Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ConstrainedBox(
                constraints: const BoxConstraints(
                  minWidth: _label,
                  maxWidth: _label * 2,
                ),
                child: name,
              ),
              const SizedBox(width: 12),
              Expanded(child: value),
              ...end,
            ],
          );
  }
}

/// Grey italic words for a blank: "Not recorded", "Not asked".
Widget _blank(BuildContext context, String words) => Text(
  words,
  style: chartMuted(context).copyWith(fontStyle: FontStyle.italic),
);

/// The fields of the registration form (patients-v12), the preferred
/// language and the person to contact, in visit-v42's order. A blank reads
/// "Not recorded".
class _Demographics extends StatelessWidget {
  const _Demographics(this.patient);

  final Patient patient;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final p = patient;
    final now = p.currentNames.toList();
    final main = p.mainName;
    final given = _words([...?main?.given?.map((g) => g.valueString)], ' ');
    final family = main?.family?.valueString;
    final rows = <(String, String?)>[
      // A name written whole, with no parts, is shown whole.
      if (given == null && family == null && main?.text != null)
        (l.demName, main!.text!.valueString)
      else ...[
        (l.demGiven, given),
        (l.demFamily, family),
      ],
      (
        l.demAka,
        _words([
          for (final n in now)
            if (!identical(n, main)) _name(n),
        ], '; '),
      ),
      (l.demDob, _born(l, p)),
      (l.demSex, l.genderOf(p)),
      (l.demGender, genderIdentity(p)),
      (l.demLanguage, _languages(l, p.communication ?? [])),
      (
        l.demWhere,
        _words([
          // Where they live now: not a work, billing or former address.
          for (final a in p.address ?? <Address>[])
            if (a.use != AddressUse.old &&
                a.use != AddressUse.work &&
                a.use != AddressUse.billing &&
                inPeriod(a.period))
              _address(a),
        ], '; '),
      ),
      (l.demPhone, _phones(p.telecom)),
      (
        l.demContact,
        _words([
          for (final c in p.contact ?? <PatientContact>[])
            if (inPeriod(c.period))
              _words([
                if (c.name case final n?) _name(n),
                c.relationship?.firstOrNull?.display,
                _phones(c.telecom),
              ], ', '),
        ], '; '),
      ),
    ];
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: ChartRows([
        for (final (label, value) in rows)
          _Row(
            label,
            value == null ? _blank(context, l.demNotRecorded) : Text(value),
          ),
      ]),
    );
  }

  /// [parts] that say something, joined; null when none do.
  static String? _words(List<String?> parts, String between) {
    final said = parts.nonNulls.map((s) => s.trim()).where((s) => s.isNotEmpty);
    return said.isEmpty ? null : said.join(between);
  }

  static String? _name(HumanName n) =>
      n.text?.valueString ??
      _words([
        ...?n.given?.map((g) => g.valueString),
        n.family?.valueString,
      ], ' ');

  /// The date of birth as precise as it was written; with a whole date,
  /// the age it gives. No date: the estimated age, if one was recorded.
  static String? _born(AppLocalizations l, Patient p) {
    final born = p.birthDate;
    final time = born?.valueDateTime;
    if (time != null) {
      final f = l.formatLocale;
      return switch (born!.valueString!.length) {
        10 => l.demBorn(DateFormat.yMMMMd(f).format(time), yearsOld(time)),
        7 => DateFormat.yMMMM(f).format(time),
        _ => DateFormat.y(f).format(time),
      };
    }
    for (final e in p.extension_ ?? <FhirExtension>[]) {
      if (e.url.valueString == _estimatedAge && e.valueX is Age) {
        return l.demAgeEstimated(ageText(l, e.valueX! as Age));
      }
    }
    return null;
  }

  /// The preferred language, then any others ("also speaks"); with none
  /// marked preferred, every language as recorded.
  static String? _languages(
    AppLocalizations l,
    List<PatientCommunication> spoken,
  ) {
    bool preferred(PatientCommunication c) =>
        c.preferred?.valueBoolean ?? false;
    final first = _words([
      for (final c in spoken)
        if (preferred(c)) c.language.display,
    ], ', ');
    final others = _words([
      for (final c in spoken)
        if (!preferred(c)) c.language.display,
    ], ', ');
    if (first == null || others == null) return first ?? others;
    return l.demAlsoSpeaks(first, others);
  }

  static String? _address(Address a) =>
      a.text?.valueString ??
      _words([
        ...?a.line?.map((x) => x.valueString),
        a.city?.valueString,
        a.district?.valueString,
        a.state?.valueString,
        a.postalCode?.valueString,
        a.country?.valueString,
      ], ', ');

  static String? _phones(List<ContactPoint>? telecom) => _words([
    for (final t in telecom ?? <ContactPoint>[])
      if (t.system == ContactPointSystem.phone &&
          t.use != ContactPointUse.old &&
          inPeriod(t.period))
        t.value?.valueString,
  ], ', ');
}

/// One row per AHC domain, in the tool's order, then any other social
/// need recorded.
class _Needs extends StatelessWidget {
  const _Needs(this.needs);

  final SocialNeeds needs;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: ChartRows([
        for (final domain in NeedDomain.values)
          switch (needs.domains[domain]) {
            null => _Row(
              l.snDomain(domain.name),
              _blank(context, l.historyNotAsked),
            ),
            final need => _Row(
              l.snDomain(domain.name),
              _Verdict(need.verdict, _said(l, need)),
              switch (writtenTime(
                l,
                need.answers.first.effectiveDateTime ??
                    need.answers.first.effectiveInstant ??
                    need.answers.first.effectivePeriod?.start,
              )) {
                '' => null,
                final date => l.snAsked(date),
              },
            ),
          },
        for (final c in needs.other)
          _Row(c.code?.display ?? '', const _Verdict(NeedVerdict.need, '')),
      ]),
    );
  }

  /// What to read beside the verdict: the need as recorded; else the safety
  /// score; else the answers given; none given, the reason recorded.
  static String _said(AppLocalizations l, SocialNeed n) {
    if (n.concerns.isNotEmpty) {
      return n.concerns.map((c) => c.code?.display ?? '').join('; ');
    }
    if (n.score case final s?) {
      // A whole number as one (a total written 12.0 reads 12).
      final w = s == s.roundToDouble() ? '${s.round()}' : '$s';
      return n.scoreSoFar ? l.snScoreSoFar(w) : l.snScore(w);
    }
    if (n.verdict == NeedVerdict.declined) return '';
    // The answers given; none given, why not.
    final given = n.answers.where((o) => o.valueX != null);
    return [
      if (given.isEmpty)
        for (final o in n.answers) o.dataAbsentReason?.display ?? ''
      else
        for (final o in given)
          switch (o.valueX) {
            final CodeableConcept c => c.display,
            final PrimitiveType p => p.valueString ?? '',
            _ => '',
          },
    ].where((s) => s.isNotEmpty).join('; ');
  }
}

/// The verdict as a tag (Need filled, the others plain), then the words.
class _Verdict extends StatelessWidget {
  const _Verdict(this.verdict, this.words);

  final NeedVerdict? verdict;
  final String words;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final need = verdict == NeedVerdict.need;
    return Text.rich(
      TextSpan(
        children: [
          if (verdict case final v?) ...[
            WidgetSpan(
              alignment: PlaceholderAlignment.baseline,
              baseline: TextBaseline.alphabetic,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
                decoration: need
                    ? BoxDecoration(
                        color: scheme.primaryContainer,
                        borderRadius: BorderRadius.circular(4),
                      )
                    : null,
                child: Text(
                  context.l10n.snVerdict(v.name),
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: need ? scheme.onPrimaryContainer : null,
                  ),
                ),
              ),
            ),
            const TextSpan(text: ' '),
          ],
          TextSpan(text: words),
        ],
      ),
    );
  }
}
