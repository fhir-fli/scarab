import 'dart:async';

import 'package:auto_route/auto_route.dart';
import 'package:fhir_r4/fhir_r4.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scarab/core/fhir/fhir_store.dart';
import 'package:scarab/core/routing/router.dart';
import 'package:scarab/core/security/access.dart';
import 'package:scarab/core/security/session.dart';
import 'package:scarab/core/security/sign_in_audit.dart';
import 'package:scarab/features/chart/allergy_record.dart';
import 'package:scarab/features/chart/note_writer.dart';
import 'package:scarab/features/chart/screens/allergies_screen.dart';
import 'package:scarab/features/chart/widgets/chart_banner.dart';
import 'package:scarab/features/chart/widgets/chart_card.dart';
import 'package:scarab/l10n/l10n.dart';
import 'package:scarab/shared/providers/store_provider.dart';

import '../../../helpers/helpers.dart';

/// The Allergies page (the-tinkering allergies-v1, accepted 2026-12-28;
/// its flow check is tool/flow-allergies-v1.mjs there): what the record
/// says, each entry's facts, and every change the page saves, read back
/// from the store. Adding and changing an allergy need the form, which is
/// not built yet.
const _pid = 'p1';
const _practitioner = '00000000-0000-4000-8000-000000000001';
const _me = AuditPerson(
  practitionerId: _practitioner,
  personId: testPersonId,
  name: 'Dr. B. Osei',
);
const _nabirye = 'Dr. C. Nabirye';
const _other = 'urn:uuid:00000000-0000-4000-8000-0000000000a2';

const _clinical =
    'http://terminology.hl7.org/CodeSystem/allergyintolerance-clinical';
const _verification =
    'http://terminology.hl7.org/CodeSystem/allergyintolerance-verification';

CodeableConcept _code(String system, String code) => CodeableConcept(
  coding: [Coding(system: FhirUri(system), code: FhirCode(code))],
);

AllergyIntoleranceReaction _reaction(List<String> words, [String? severity]) =>
    AllergyIntoleranceReaction(
      manifestation: [
        for (final w in words) CodeableConcept(text: FhirString(w)),
      ],
      severity: severity == null ? null : AllergyIntoleranceSeverity(severity),
    );

AllergyIntolerance _allergy(
  String id,
  String text, {
  String? clinical = 'active',
  String? verification,
  List<AllergyIntoleranceReaction>? reactions,
  OnsetXAllergyIntolerance? onset,
  Reference? asserter,
  String? recorded,
  String? recorder,
  List<Annotation>? notes,
  String? snomed,
}) => AllergyIntolerance(
  id: FhirId(id),
  clinicalStatus: clinical == null ? null : _code(_clinical, clinical),
  verificationStatus: verification == null
      ? null
      : _code(_verification, verification),
  code: snomed == null
      ? CodeableConcept(text: FhirString(text))
      : CodeableConcept(
          coding: [
            Coding(
              system: FhirUri('http://snomed.info/sct'),
              code: FhirCode(snomed),
              display: FhirString(text),
            ),
          ],
        ),
  patient: Reference(reference: FhirString('Patient/$_pid')),
  onsetX: onset,
  asserter: asserter,
  recordedDate: recorded == null ? null : FhirDateTime.fromString(recorded),
  recorder: recorder == null ? null : Reference(display: FhirString(recorder)),
  reaction: reactions,
  note: notes,
);

FhirList _list({
  List<String> entries = const [],
  String date = '2026-12-20T09:15:00Z',
  String by = 'Nurse A. Akello',
  String? reason,
  String? why,
}) => FhirList(
  id: FhirId(allergyListId(_pid)),
  status: ListStatus('current'),
  mode: ListMode('working'),
  code: _code('http://loinc.org', '52472-8'),
  subject: Reference(reference: FhirString('Patient/$_pid')),
  date: FhirDateTime.fromString(date),
  source: Reference(
    reference: FhirString('Practitioner/dr'),
    display: FhirString(by),
  ),
  entry: [
    for (final e in entries)
      ListEntry(
        item: Reference(reference: FhirString('AllergyIntolerance/$e')),
      ),
  ],
  emptyReason: reason == null
      ? null
      : CodeableConcept(
          coding: [
            Coding(
              system: FhirUri(
                'http://terminology.hl7.org/CodeSystem/list-empty-reason',
              ),
              code: FhirCode(reason),
            ),
          ],
          text: why == null ? null : FhirString(why),
        ),
);

final AllergyIntolerance _penicillin = _allergy(
  'a1',
  'Penicillin',
  verification: 'confirmed',
  reactions: [
    _reaction(['Urticaria', 'Dyspnea'], 'severe'),
  ],
  onset: FhirDateTime.fromString('2010'),
  asserter: Reference(reference: FhirString('Patient/$_pid')),
  recorded: '2026-12-01T08:30:00Z',
  recorder: 'Dr. C. Nabirye',
);
final AllergyIntolerance _peanut = _allergy(
  'a2',
  'Peanuts',
  verification: 'unconfirmed',
  reactions: [
    _reaction(['Swollen lips'], 'mild'),
  ],
  onset: FhirString('as a child'),
  asserter: Reference(
    type: FhirUri('RelatedPerson'),
    display: FhirString('Family or carer'),
  ),
  recorded: '2026-12-02T10:00:00Z',
  recorder: 'Dr. C. Nabirye',
);

String _dec5(AppLocalizations l) =>
    clinicalDay(l).format(DateTime.parse('2026-12-05'));

/// A store that keeps the record of each read asked of it.
class _ReadLog extends FhirStore {
  _ReadLog({required super.device})
    : super(personId: testPersonId, access: clinicianAccess, onRefused: (_) {});

  final reads = <String>[];

  @override
  Future<Resource?> read({required String resourceType, required String id}) {
    reads.add('$resourceType/$id');
    return super.read(resourceType: resourceType, id: id);
  }
}

/// A store whose saves wait until [go] is completed.
class _SlowSaves extends FhirStore {
  _SlowSaves({required super.device})
    : super(personId: testPersonId, access: clinicianAccess, onRefused: (_) {});

  final go = Completer<void>();

  @override
  Future<bool> writeTogether({
    List<Resource> update = const [],
    List<Resource> create = const [],
    Map<String, String> ifVersions = const {},
    ({String patientId, String kind})? forgetUnsaved,
  }) async {
    await go.future;
    return super.writeTogether(
      update: update,
      create: create,
      ifVersions: ifVersions,
      forgetUnsaved: forgetUnsaved,
    );
  }
}

/// A store whose saves fail or are refused, as [fail] says.
class _BadSaves extends FhirStore {
  _BadSaves({required super.device, required this.fail})
    : super(personId: testPersonId, access: clinicianAccess, onRefused: (_) {});

  /// True: the save throws. False: the store says it already holds a
  /// record the save would make.
  final bool fail;

  @override
  Future<bool> writeTogether({
    List<Resource> update = const [],
    List<Resource> create = const [],
    Map<String, String> ifVersions = const {},
    ({String patientId, String kind})? forgetUnsaved,
  }) async => fail ? throw StateError('disk full') : false;
}

void main() {
  final l = lookupAppLocalizations(const Locale('en'));
  late FhirStore store;
  late DeviceStore device;

  /// Lets the store's reads and saves finish: they run outside the test's
  /// fake time.
  Future<void> load(WidgetTester tester, [int turns = 12]) async {
    for (var i = 0; i < turns; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
    }
  }

  Future<void> open(
    WidgetTester tester, {
    List<Resource> seed = const [],
    double width = 1440,
    double height = 900,
    Access? access,
    AuditPerson? person = _me,
    FhirStore Function(DeviceStore device)? make,
    Locale? locale,
  }) async {
    tester.view.physicalSize = Size(width, height) * 2;
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    store = (await tester.runAsync(() async {
      device = await memoryDevice();
      for (final r in [
        buildPatient(id: _pid),
        Practitioner(
          id: FhirId(_practitioner),
          name: [HumanName(text: FhirString('Dr. B. Osei'))],
        ),
        ...seed,
      ]) {
        await device.create(r);
      }
      return make?.call(device) ?? memoryStore(device: device, access: access);
    }))!;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          fhirStoreProvider.overrideWithValue(store),
          chartLogProvider.overrideWithValue(RecordingChartLog()),
          noteAuthorProvider.overrideWithValue(person),
        ],
        child: MaterialApp.router(
          locale: locale,
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          routerConfig: AppRouter().config(
            deepLinkBuilder: (_) =>
                const DeepLink.path('/patient/$_pid/allergies'),
          ),
        ),
      ),
    );
    await load(tester, 30);
    expect(find.byType(AllergiesScreen), findsOneWidget);
  }

  Future<AllergyRecord> record(WidgetTester tester) async =>
      (await tester.runAsync(() => readAllergyRecord(store, _pid)))!;

  Future<AllergyIntolerance> stored(WidgetTester tester, String id) async =>
      (await tester.runAsync(
            () => device.read(resourceType: 'AllergyIntolerance', id: id),
          ))!
          as AllergyIntolerance;

  Future<int> versions(WidgetTester tester, String type, String id) async =>
      (await tester.runAsync(
        () => device.history(resourceType: type, id: id),
      ))!.length;

  Future<void> press(WidgetTester tester, Finder button) async {
    // A row far down a long page is not built until scrolled to.
    if (button.evaluate().isEmpty) {
      await tester.scrollUntilVisible(
        button,
        120,
        scrollable: find
            .descendant(
              of: find.byType(AllergiesScreen),
              matching: find.byType(Scrollable),
            )
            .first,
      );
    }
    await tester.ensureVisible(button);
    await tester.pump();
    await tester.tap(button);
    await load(tester);
  }

  String state(WidgetTester tester) =>
      tester.widget<Text>(find.byKey(const ValueKey('allergy-state'))).data!;
  String? asked(WidgetTester tester) {
    final f = find.byKey(const ValueKey('allergy-asked'));
    return f.evaluate().isEmpty ? null : tester.widget<Text>(f).data;
  }

  String msg(WidgetTester tester) {
    final f = find.byKey(const ValueKey('allergy-msg'));
    return f.evaluate().isEmpty ? '' : tester.widget<Text>(f).data!;
  }

  Finder button(String words) => find.ancestor(
    of: find.text(words),
    matching: find.bySubtype<ButtonStyleButton>(),
  );
  bool enabled(WidgetTester tester, String words) =>
      tester.widget<ButtonStyleButton>(button(words)).onPressed != null;

  /// Every button on the page itself (the chart around it has its own).
  final pageButtons = find.descendant(
    of: find.byType(AllergiesScreen),
    matching: find.bySubtype<ButtonStyleButton>(),
  );

  /// A row's own button, by the name a screen reader says.
  Finder rowButton(String spoken) => find.bySemanticsLabel(spoken);

  group('nobody has asked', () {
    testWidgets('the page says so, and offers None known and Could not ask', (
      tester,
    ) async {
      await open(tester);
      expect(state(tester), l.allergiesNotAskedYet);
      expect(asked(tester), isNull);
      expect(find.text(l.allergiesActive), findsOneWidget);
      expect(find.text(l.allergiesEmptyNotAsked), findsOneWidget);
      expect(button(l.allergiesNoneKnown), findsOneWidget);
      expect(button(l.allergiesCouldNot), findsOneWidget);
      expect(button(l.allergiesConfirmNothingNew), findsNothing);
      expect(button(l.allergyEnteredInError), findsNothing);
      expect(find.textContaining('Not active'), findsNothing);
      expect(msg(tester), '');
    });

    testWidgets('None known saves the record, on the list, confirmed by the '
        'person signed in', (tester) async {
      await open(tester);
      await press(tester, button(l.allergiesNoneKnown));
      final r = await record(tester);
      expect(r.state, AllergyState.noneKnown);
      final made = r.noneKnown.single;
      expect(
        made.code?.coding?.single.code?.valueString,
        noKnownAllergyCode,
      );
      expect(listNames(r.list!), ['AllergyIntolerance/${made.id}']);
      expect(
        r.list!.source?.reference?.valueString,
        'Practitioner/$_practitioner',
      );
      expect(state(tester), l.allergiesNoneKnown);
      expect(asked(tester), startsWith('Last confirmed '));
      expect(asked(tester), endsWith(' by Dr. B. Osei'));
      expect(msg(tester), l.allergyMsgNone);
      expect(find.text(l.allergiesEmptyNone), findsOneWidget);
      // Now there is something to confirm, or to take back.
      expect(button(l.allergiesConfirmNothingNew), findsOneWidget);
      expect(button(l.allergyEnteredInError), findsOneWidget);
      expect(button(l.allergiesNoneKnown), findsNothing);
      expect(button(l.allergiesCouldNot), findsNothing);
    });

    testWidgets('Could not ask: a reason picked saves at once, as written', (
      tester,
    ) async {
      await open(tester);
      await press(tester, button(l.allergiesCouldNot));
      expect(find.text(l.allergyWhyCant), findsOneWidget);
      expect((await record(tester)).list, isNull);
      await press(tester, find.text(l.allergyCantUnconscious));
      final r = await record(tester);
      expect(r.state, AllergyState.couldNotAsk);
      expect(r.couldNotAskWhy, l.allergyCantUnconscious);
      expect(
        state(tester),
        l.allergiesCouldNotAskWhy(l.allergyCantUnconscious),
      );
      expect(asked(tester), startsWith('Recorded '));
      expect(asked(tester), endsWith(' by Dr. B. Osei'));
      expect(msg(tester), l.allergyMsgCant);
      expect(find.text(l.allergiesEmptyCant), findsOneWidget);
      expect(find.text(l.allergyWhyCant), findsNothing);
      // Still nothing to confirm: the asking is what is recorded.
      expect(button(l.allergiesNoneKnown), findsOneWidget);
      expect(button(l.allergiesConfirmNothingNew), findsNothing);
    });

    testWidgets('Could not ask: another reason is typed, and Save waits for '
        'it', (tester) async {
      await open(tester);
      await press(tester, button(l.allergiesCouldNot));
      expect(enabled(tester, l.allergySave), isFalse);
      await tester.enterText(find.byType(TextField), '   ');
      await tester.pump();
      expect(enabled(tester, l.allergySave), isFalse);
      await tester.enterText(find.byType(TextField), ' Intubated on arrival ');
      await tester.pump();
      await press(tester, button(l.allergySave));
      final r = await record(tester);
      expect(r.couldNotAskWhy, 'Intubated on arrival');
      expect(
        state(tester),
        l.allergiesCouldNotAskWhy('Intubated on arrival'),
      );
    });

    testWidgets('Could not ask, then Cancel: nothing is saved', (tester) async {
      await open(tester);
      await press(tester, button(l.allergiesCouldNot));
      await tester.enterText(find.byType(TextField), 'No time');
      await press(tester, button(l.cancel));
      expect(find.text(l.allergyWhyCant), findsNothing);
      expect((await record(tester)).list, isNull);
      expect(state(tester), l.allergiesNotAskedYet);
      // Opened again, the box is empty.
      await press(tester, button(l.allergiesCouldNot));
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        '',
      );
    });
  });

  group('none known', () {
    final none = _allergy(
      'nka',
      'No known allergy',
      verification: 'confirmed',
      snomed: noKnownAllergyCode,
      recorded: '2026-12-20T09:15:00Z',
      recorder: 'Nurse A. Akello',
    );

    testWidgets('Confirm nothing new moves the date and who, and nothing '
        'else', (tester) async {
      await open(
        tester,
        seed: [
          none,
          _list(entries: ['nka']),
        ],
      );
      expect(asked(tester), endsWith(' by Nurse A. Akello'));
      await press(tester, button(l.allergiesConfirmNothingNew));
      final r = await record(tester);
      expect(r.noneKnown.single.id?.valueString, 'nka');
      expect(listNames(r.list!), ['AllergyIntolerance/nka']);
      expect(
        r.list!.date!.valueDateTime!.isAfter(DateTime.utc(2026, 12, 21)),
        isTrue,
      );
      expect(asked(tester), endsWith(' by Dr. B. Osei'));
      expect(msg(tester), startsWith('Confirmed '));
      expect(msg(tester), endsWith(': nothing new.'));
      // The time said has its day with it.
      expect(msg(tester), contains('${DateTime.now().year}'));
      expect(await versions(tester, 'AllergyIntolerance', 'nka'), 1);
    });

    testWidgets('Entered in error: the record reads not asked, and the entry '
        'is kept among those not active', (tester) async {
      await open(
        tester,
        seed: [
          none,
          _list(entries: ['nka']),
        ],
      );
      await press(tester, button(l.allergyEnteredInError));
      final r = await record(tester);
      expect(r.state, AllergyState.notAsked);
      final kept = await stored(tester, 'nka');
      expect(
        kept.verificationStatus?.coding?.single.code?.valueString,
        'entered-in-error',
      );
      expect(kept.clinicalStatus, isNull);
      expect(kept.note!.single.text.valueString, l.allergyNoteNoneError);
      expect(state(tester), l.allergiesNotAskedYet);
      expect(msg(tester), l.allergyMsgNoneError);
      // Folded until opened.
      expect(find.text(l.allergiesNotActive(1)), findsOneWidget);
      expect(find.text('No known allergy'), findsNothing);
      await press(tester, find.text(l.allergiesNotActive(1)));
      expect(find.text('No known allergy'), findsOneWidget);
      expect(find.text(l.allergyEnteredInError), findsOneWidget);
      expect(find.textContaining(l.allergyNoteNoneError), findsOneWidget);
      // It is not an allergy: it cannot be made active again.
      expect(button(l.allergyMakeActiveAgain), findsNothing);
    });
  });

  group('allergies on record', () {
    final seed = [
      _penicillin,
      _peanut,
      _list(entries: ['a1', 'a2']),
    ];

    testWidgets('each with every fact, name beside value', (tester) async {
      await open(tester, seed: seed);
      expect(state(tester), l.allergyCount(2));
      expect(state(tester), '2 allergies');
      expect(find.text(l.allergiesActiveCount(2)), findsOneWidget);
      expect(button(l.allergiesConfirmNothingNew), findsOneWidget);
      expect(button(l.allergiesNoneKnown), findsNothing);
      // None known cannot be taken back when it was never said.
      expect(
        find.widgetWithText(OutlinedButton, l.allergyEnteredInError),
        findsNothing,
      );
      for (final label in [
        l.allergyFactReaction,
        l.allergyFactSeverity,
        l.allergyFactWhen,
        l.allergyFactWho,
        l.allergyFactSure,
        l.allergyFactRecorded,
      ]) {
        expect(find.text(label), findsNWidgets(2), reason: label);
      }
      for (final value in [
        'Penicillin',
        'Urticaria, Dyspnea',
        'Severe',
        '2010',
        'Patient',
        'Confirmed',
        'Peanuts',
        'Swollen lips',
        'Mild',
        'as a child',
        'Family or carer',
        'Reported, not confirmed',
        l.allergyByWho(
          dayAndTime(l, DateTime.parse('2026-12-01T08:30:00Z')),
          'Dr. C. Nabirye',
        ),
      ]) {
        expect(find.text(value), findsOneWidget, reason: value);
      }
      expect(find.text(l.allergyNotRecorded), findsNothing);
      expect(find.textContaining('changed'), findsNothing);
      // Risk and last reaction are not asked here: no empty rows for them.
      expect(find.text(l.allergyFactCriticality), findsNothing);
      expect(find.text(l.allergyFactLast), findsNothing);
    });

    testWidgets('one allergy is counted as one', (tester) async {
      await open(
        tester,
        seed: [
          _penicillin,
          _list(entries: ['a1']),
        ],
      );
      expect(state(tester), '1 allergy');
      expect(find.text(l.allergiesActiveCount(1)), findsOneWidget);
    });

    testWidgets('what nobody recorded reads Not recorded, never blank', (
      tester,
    ) async {
      await open(tester, seed: [_allergy('a9', 'Latex', clinical: null)]);
      // Reaction, severity, when, who said, how sure, recorded.
      expect(find.text(l.allergyNotRecorded), findsNWidgets(6));
      expect(asked(tester), l.allergiesNotConfirmed);
    });

    testWidgets('Confirm nothing new moves the date and who; the entries '
        'stay', (tester) async {
      await open(tester, seed: seed);
      expect(asked(tester), endsWith(' by Nurse A. Akello'));
      await press(tester, button(l.allergiesConfirmNothingNew));
      final r = await record(tester);
      expect(listNames(r.list!), [
        'AllergyIntolerance/a1',
        'AllergyIntolerance/a2',
      ]);
      expect(
        r.list!.source?.reference?.valueString,
        'Practitioner/$_practitioner',
      );
      expect(asked(tester), endsWith(' by Dr. B. Osei'));
      expect(msg(tester), startsWith('Confirmed '));
      expect(await versions(tester, 'AllergyIntolerance', 'a1'), 1);
      expect(await versions(tester, 'List', allergyListId(_pid)), 2);
    });

    testWidgets('two taps on Confirm save once', (tester) async {
      await open(tester, seed: seed);
      final confirm = button(l.allergiesConfirmNothingNew);
      await tester.tap(confirm);
      await tester.tap(confirm);
      await load(tester);
      expect(await versions(tester, 'List', allergyListId(_pid)), 2);
      // Nor is a second save tried and refused as somebody else's change.
      expect(find.text(l.allergyMsgChanged), findsNothing);
    });

    testWidgets('No longer active asks why, and saves only with a reason', (
      tester,
    ) async {
      await open(tester, seed: seed);
      await press(tester, rowButton(l.allergyInactiveFor('Peanuts')));
      expect(find.text(l.allergyWhyInactive('Peanuts')), findsOneWidget);
      expect(find.text(l.allergyWhyTolerated), findsOneWidget);
      expect(find.text(l.allergyWhyTested), findsOneWidget);
      expect(find.text(l.allergyWhyWrongPatient), findsNothing);
      expect(enabled(tester, l.allergyMarkInactive), isFalse);
      // A reason picked, then taken back: still no save.
      await press(tester, find.text(l.allergyWhyTolerated));
      expect(enabled(tester, l.allergyMarkInactive), isTrue);
      await press(tester, find.text(l.allergyWhyTolerated));
      expect(enabled(tester, l.allergyMarkInactive), isFalse);
      await press(tester, find.text(l.allergyWhyTolerated));
      await tester.enterText(find.byType(TextField), ' ate them in 2024 ');
      await tester.pump();
      await press(tester, button(l.allergyMarkInactive));

      final kept = await stored(tester, 'a2');
      expect(kept.clinicalStatus?.coding?.single.code?.valueString, 'inactive');
      expect(
        kept.verificationStatus?.coding?.single.code?.valueString,
        'unconfirmed',
      );
      final note = kept.note!.single;
      expect(
        note.text.valueString,
        l.allergyNoteInactive('Tolerated since: ate them in 2024'),
      );
      expect(
        note.authorReference?.reference?.valueString,
        'Practitioner/$_practitioner',
      );
      final r = await record(tester);
      expect(listNames(r.list!), ['AllergyIntolerance/a1']);
      // Retiring one is not a review of the rest.
      expect(r.list!.source?.display?.valueString, 'Nurse A. Akello');
      expect(state(tester), '1 allergy');
      expect(msg(tester), l.allergyMsgInactive('Peanuts'));
      expect(find.text(l.allergyWhyInactive('Peanuts')), findsNothing);
      expect(find.text('Peanuts'), findsNothing);
      await press(tester, find.text(l.allergiesNotActive(1)));
      expect(find.text('Peanuts'), findsOneWidget);
      expect(
        find.textContaining(
          l.allergyNoteInactive('Tolerated since: ate them in 2024'),
        ),
        findsOneWidget,
      );
      expect(
        tester
            .widget<Text>(
              find.textContaining(l.allergyNoteInactive('Tolerated since')),
            )
            .data,
        endsWith(' by Dr. B. Osei'),
      );
      // Its facts are still there to read.
      expect(find.text('Swollen lips'), findsOneWidget);
    });

    testWidgets('Entered in error asks why, with its own reasons', (
      tester,
    ) async {
      await open(tester, seed: seed);
      await press(tester, rowButton(l.allergyErrorFor('Penicillin')));
      expect(find.text(l.allergyWhyError('Penicillin')), findsOneWidget);
      expect(find.text(l.allergyWhyTolerated), findsNothing);
      expect(enabled(tester, l.allergyMarkError), isFalse);
      await press(tester, find.text(l.allergyWhyWrongPatient));
      await press(tester, button(l.allergyMarkError));
      final kept = await stored(tester, 'a1');
      expect(
        kept.verificationStatus?.coding?.single.code?.valueString,
        'entered-in-error',
      );
      // Rule ait-2: no clinical status on an entry entered in error.
      expect(kept.clinicalStatus, isNull);
      expect(
        kept.note!.single.text.valueString,
        l.allergyNoteError(l.allergyWhyWrongPatient),
      );
      expect(listNames((await record(tester)).list!), [
        'AllergyIntolerance/a2',
      ]);
      expect(msg(tester), l.allergyMsgError('Penicillin'));
      await press(tester, find.text(l.allergiesNotActive(1)));
      // The other row's button; then on the entry its tag, and how sure
      // it now reads. No way back for a mistake.
      expect(find.text(l.allergyEnteredInError), findsNWidgets(3));
      expect(button(l.allergyMakeActiveAgain), findsNothing);
    });

    testWidgets('a reason typed alone is enough', (tester) async {
      await open(tester, seed: seed);
      await press(tester, rowButton(l.allergyInactiveFor('Peanuts')));
      await tester.enterText(find.byType(TextField), 'Outgrew it');
      await tester.pump();
      await press(tester, button(l.allergyMarkInactive));
      expect(
        (await stored(tester, 'a2')).note!.single.text.valueString,
        l.allergyNoteInactive('Outgrew it'),
      );
    });

    testWidgets('Cancel saves nothing', (tester) async {
      await open(tester, seed: seed);
      await press(tester, rowButton(l.allergyErrorFor('Penicillin')));
      await press(tester, find.text(l.allergyWhyWrongSubstance));
      await press(tester, button(l.cancel));
      expect(find.text(l.allergyWhyError('Penicillin')), findsNothing);
      expect(await versions(tester, 'AllergyIntolerance', 'a1'), 1);
      expect(state(tester), '2 allergies');
      // Asked again, nothing is picked.
      await press(tester, rowButton(l.allergyErrorFor('Penicillin')));
      expect(enabled(tester, l.allergyMarkError), isFalse);
    });

    testWidgets('a reason half typed is not thrown away by another row', (
      tester,
    ) async {
      await open(tester, seed: seed);
      await press(tester, rowButton(l.allergyInactiveFor('Penicillin')));
      await tester.enterText(find.byType(TextField), 'Tolerated amox');
      await tester.pump();
      await press(tester, rowButton(l.allergyErrorFor('Peanuts')));
      expect(msg(tester), l.allergyMsgFinishFirst);
      expect(find.text(l.allergyWhyInactive('Penicillin')), findsOneWidget);
      expect(find.text(l.allergyWhyError('Peanuts')), findsNothing);
      expect(find.text('Tolerated amox'), findsOneWidget);
    });

    testWidgets('with nothing typed, another row takes the question, with '
        'nothing picked', (tester) async {
      await open(tester, seed: seed);
      await press(tester, rowButton(l.allergyInactiveFor('Penicillin')));
      await press(tester, find.text(l.allergyWhyTested));
      await press(tester, rowButton(l.allergyInactiveFor('Peanuts')));
      expect(find.text(l.allergyWhyInactive('Penicillin')), findsNothing);
      expect(find.text(l.allergyWhyInactive('Peanuts')), findsOneWidget);
      expect(enabled(tester, l.allergyMarkInactive), isFalse);
    });

    testWidgets('the last allergy retired: the record reads not asked, and '
        'the page says to ask again', (tester) async {
      await open(
        tester,
        seed: [
          _penicillin,
          _list(entries: ['a1']),
        ],
      );
      await press(tester, rowButton(l.allergyInactiveFor('Penicillin')));
      await press(tester, find.text(l.allergyWhyTested));
      await press(tester, button(l.allergyMarkInactive));
      final r = await record(tester);
      expect(r.state, AllergyState.notAsked);
      expect(state(tester), l.allergiesNotAskedYet);
      expect(
        msg(tester),
        '${l.allergyMsgInactive('Penicillin')} ${l.allergyMsgNowNotAsked}',
      );
      expect(button(l.allergiesNoneKnown), findsOneWidget);
    });

    testWidgets('retiring one of two does not say to ask again', (
      tester,
    ) async {
      await open(tester, seed: seed);
      await press(tester, rowButton(l.allergyInactiveFor('Penicillin')));
      await press(tester, find.text(l.allergyWhyTested));
      await press(tester, button(l.allergyMarkInactive));
      expect(msg(tester), l.allergyMsgInactive('Penicillin'));
    });

    testWidgets('an entry retired on another phone while its question is '
        'open: the question goes with it', (tester) async {
      await open(tester, seed: seed);
      await press(tester, rowButton(l.allergyInactiveFor('Peanuts')));
      expect(find.text(l.allergyWhyInactive('Peanuts')), findsOneWidget);
      await tester.runAsync(
        () => device.update(
          _peanut.copyWith(clinicalStatus: _code(_clinical, 'inactive')),
        ),
      );
      await load(tester);
      expect(find.text(l.allergyWhyInactive('Peanuts')), findsNothing);
      expect(button(l.allergyMarkInactive), findsNothing);
      expect(state(tester), '1 allergy');
    });
  });

  group('entries not active', () {
    AllergyIntolerance old(
      String id,
      String text, {
      String? clinical = 'inactive',
      String? verification,
    }) => _allergy(
      id,
      text,
      clinical: clinical,
      verification: verification,
      recorded: '2026-11-0${id.substring(1)}T08:00:00Z',
      notes: [
        Annotation(
          authorReference: Reference(display: FhirString('Dr. C. Nabirye')),
          time: FhirDateTime.fromString('2026-12-05T11:00:00Z'),
          text: FhirMarkdown('No longer active: Tolerated since'),
        ),
      ],
    );

    String notedBy() => l.allergyByWho(
      dayAndTime(l, DateTime.parse('2026-12-05T11:00:00Z')),
      _nabirye,
    );
    testWidgets('are folded, counted, and each says why it is not active', (
      tester,
    ) async {
      await open(
        tester,
        seed: [
          _penicillin,
          old('o1', 'Aspirin'),
          old('o2', 'Codeine', clinical: 'resolved'),
          old('o3', 'Sulfa', clinical: 'active', verification: 'refuted'),
          old('o4', 'Iodine', clinical: null, verification: 'entered-in-error'),
        ],
      );
      expect(find.text(l.allergiesNotActive(4)), findsOneWidget);
      for (final name in ['Aspirin', 'Codeine', 'Sulfa', 'Iodine']) {
        expect(find.text(name), findsNothing);
      }
      // They are not counted as allergies.
      expect(state(tester), '1 allergy');
      await press(tester, find.text(l.allergiesNotActive(4)));
      for (final name in ['Aspirin', 'Codeine', 'Sulfa', 'Iodine']) {
        expect(find.text(name), findsOneWidget);
      }
      expect(find.text(l.allergyNoLongerActive), findsNWidgets(2));
      expect(find.text(l.allergyTagResolved), findsOneWidget);
      // The tag, and how sure the entry reads.
      expect(find.text(l.allergyTagRefuted), findsNWidgets(2));
      // Penicillin's button; Iodine's tag, and how sure it reads.
      expect(find.text(l.allergyEnteredInError), findsNWidgets(3));
      expect(
        find.text(
          'No longer active: Tolerated since · ${notedBy()}',
        ),
        findsNWidgets(4),
      );
      // Only what was made inactive or resolved comes back.
      expect(button(l.allergyMakeActiveAgain), findsNWidgets(2));
      expect(rowButton(l.allergyActiveAgainFor('Aspirin')), findsOneWidget);
      expect(rowButton(l.allergyActiveAgainFor('Codeine')), findsOneWidget);
      // Folded again.
      await press(tester, find.text(l.allergiesNotActive(4)));
      expect(find.text('Aspirin'), findsNothing);
    });

    testWidgets('Make active again: active, on the list, with why it was '
        'retired kept', (tester) async {
      await open(
        tester,
        seed: [
          _penicillin,
          old('o1', 'Aspirin'),
          _list(entries: ['a1']),
        ],
      );
      await press(tester, find.text(l.allergiesNotActive(1)));
      await press(tester, rowButton(l.allergyActiveAgainFor('Aspirin')));
      final kept = await stored(tester, 'o1');
      expect(kept.clinicalStatus?.coding?.single.code?.valueString, 'active');
      expect(
        [for (final n in kept.note!) n.text.valueString],
        [
          'No longer active: Tolerated since',
          l.allergyNoteActiveAgain,
        ],
      );
      final r = await record(tester);
      expect(listNames(r.list!), [
        'AllergyIntolerance/a1',
        'AllergyIntolerance/o1',
      ]);
      expect(state(tester), '2 allergies');
      expect(msg(tester), l.allergyMsgActiveAgain('Aspirin'));
      expect(find.textContaining('Not active'), findsNothing);
      // Both notes are on the active row.
      expect(
        find.textContaining('No longer active: Tolerated since'),
        findsOneWidget,
      );
      expect(find.textContaining(l.allergyNoteActiveAgain), findsOneWidget);
    });

    testWidgets('Make active again is refused when the substance is already '
        'active', (tester) async {
      await open(
        tester,
        seed: [_penicillin, old('o1', ' penicillin ')],
      );
      await press(tester, find.text(l.allergiesNotActive(1)));
      await press(tester, button(l.allergyMakeActiveAgain));
      expect(msg(tester), l.allergyMsgAlready('penicillin'));
      expect(
        (await stored(
          tester,
          'o1',
        )).clinicalStatus?.coding?.single.code?.valueString,
        'inactive',
      );
      expect(await versions(tester, 'AllergyIntolerance', 'o1'), 1);
    });

    testWidgets('Make active again on a record that said none known ends '
        'none known, and says so', (tester) async {
      await open(
        tester,
        seed: [
          _allergy(
            'nka',
            'No known allergy',
            snomed: noKnownAllergyCode,
            verification: 'confirmed',
          ),
          old('o1', 'Aspirin'),
          _list(entries: ['nka']),
        ],
      );
      expect(state(tester), l.allergiesNoneKnown);
      await press(tester, find.text(l.allergiesNotActive(1)));
      await press(tester, rowButton(l.allergyActiveAgainFor('Aspirin')));
      final r = await record(tester);
      expect(r.noneKnown, isEmpty);
      expect(r.active.single.id?.valueString, 'o1');
      final none = await stored(tester, 'nka');
      expect(none.clinicalStatus?.coding?.single.code?.valueString, 'inactive');
      expect(none.note!.single.text.valueString, l.allergyNoteNoneEnded);
      expect(
        msg(tester),
        '${l.allergyMsgActiveAgain('Aspirin')} ${l.allergyMsgNoneGone}',
      );
      expect(state(tester), '1 allergy');
    });
  });

  group('records from elsewhere', () {
    testWidgets('several reactions: each on its line with its own severity', (
      tester,
    ) async {
      await open(
        tester,
        seed: [
          _allergy(
            'a1',
            'Penicillin',
            reactions: [
              _reaction(['Urticaria'], 'mild'),
              _reaction(['Anaphylaxis'], 'severe'),
            ],
          ),
        ],
      );
      expect(find.text('Urticaria · mild'), findsOneWidget);
      expect(find.text('Anaphylaxis · severe'), findsOneWidget);
      // No one severity stands for both.
      expect(find.text(l.allergyFactSeverity), findsNothing);
    });

    testWidgets('risk, last reaction, a note, a severity and a certainty '
        'outside the codes are shown as written', (tester) async {
      await open(
        tester,
        seed: [
          _allergy(
            'a1',
            'Penicillin',
            verification: 'presumed',
            reactions: [
              AllergyIntoleranceReaction(
                manifestation: [CodeableConcept(text: FhirString('Rash'))],
                description: FhirString('Widespread within an hour'),
              ),
            ],
            notes: [Annotation(text: FhirMarkdown('Carries adrenaline'))],
          ).copyWith(
            criticality: AllergyIntoleranceCriticality('high'),
            lastOccurrence: FhirDateTime.fromString('2024-03'),
          ),
        ],
      );
      expect(find.text(l.allergyFactCriticality), findsOneWidget);
      expect(find.text('High'), findsOneWidget);
      expect(find.text(l.allergyFactLast), findsOneWidget);
      expect(find.text('Mar 2024'), findsOneWidget);
      expect(find.text('Carries adrenaline'), findsOneWidget);
      expect(find.text('Rash · Widespread within an hour'), findsOneWidget);
      expect(find.text('Presumed'), findsOneWidget);
    });

    testWidgets('no known food allergy is shown as recorded, not counted, '
        'and can be retired', (tester) async {
      await open(
        tester,
        seed: [
          _allergy('f1', 'No known food allergy', snomed: '429625007'),
        ],
      );
      expect(state(tester), l.allergiesNotAskedYet);
      expect(find.text(l.allergiesActive), findsOneWidget);
      expect(find.text('No known food allergy'), findsOneWidget);
      // It has no reaction to tell of: only who recorded it.
      expect(find.text(l.allergyFactReaction), findsNothing);
      expect(find.text(l.allergyFactRecorded), findsOneWidget);
      await press(
        tester,
        rowButton(l.allergyErrorFor('No known food allergy')),
      );
      await press(tester, find.text(l.allergyWhyWrongPatient));
      await press(tester, button(l.allergyMarkError));
      expect(
        (await stored(
          tester,
          'f1',
        )).verificationStatus?.coding?.single.code?.valueString,
        'entered-in-error',
      );
      // Not the last allergy: nothing to ask again about.
      expect(msg(tester), l.allergyMsgError('No known food allergy'));
    });

    testWidgets('a recorder named only by reference is read by name', (
      tester,
    ) async {
      await open(
        tester,
        seed: [
          Practitioner(
            id: FhirId('pr9'),
            name: [
              HumanName(
                given: [FhirString('Grace')],
                family: FhirString('Atim'),
              ),
            ],
          ),
          _allergy('a1', 'Latex', recorded: '2026-12-01').copyWith(
            recorder: Reference(reference: FhirString('Practitioner/pr9')),
          ),
        ],
      );
      expect(
        find.text(
          l.allergyByWho(
            clinicalDay(l).format(DateTime.parse('2026-12-01')),
            'Grace Atim',
          ),
        ),
        findsOneWidget,
      );
    });
  });

  group('who changed an entry', () {
    Future<void> change(
      WidgetTester tester,
      String text, {
      String? as,
      bool unsaved = false,
    }) async {
      await tester.runAsync(() async {
        final next = _penicillin.copyWith(
          code: CodeableConcept(text: FhirString(text)),
        );
        if (unsaved) {
          await device.update(next);
        } else {
          final s = await memoryStore(device: device, personId: as!);
          await s.update(next);
        }
      });
      await load(tester);
    }

    Text recorded(WidgetTester tester) => tester.widget<Text>(
      find.textContaining('Dr. C. Nabirye'),
    );

    testWidgets('a change says when and who, by the name on their staff '
        'record', (tester) async {
      await open(tester, seed: [_penicillin]);
      expect(find.textContaining('changed'), findsNothing);
      await change(tester, 'Penicillin V', as: testPersonId);
      expect(find.text('Penicillin V'), findsOneWidget);
      final words = recorded(tester).data!;
      expect(words, contains('; changed '));
      expect(words, endsWith(' by Dr. B. Osei'));
      // The change's own day, with its year (the recorded date has one
      // too, before the semicolon).
      expect(
        words.split('; changed ').last,
        startsWith(dayAndTime(l, DateTime.now()).split(',').first),
      );
      expect(
        words.split('; changed ').last,
        contains('${DateTime.now().year}'),
      );
    });

    testWidgets('a person with no staff record on this phone is not named, '
        'and their id is never shown', (tester) async {
      await open(tester, seed: [_penicillin]);
      await change(tester, 'Penicillin V', as: _other);
      final words = recorded(tester).data!;
      expect(words, contains('; changed '));
      expect(words, isNot(contains(' by Dr. B. Osei')));
      expect(find.textContaining('00000000'), findsNothing);
      expect(find.textContaining('urn:uuid'), findsNothing);
    });

    testWidgets('a version a sync brought in says when, and names nobody', (
      tester,
    ) async {
      await open(tester, seed: [_penicillin]);
      await change(tester, 'Penicillin V', unsaved: true);
      final words = recorded(tester).data!;
      expect(words, contains('; changed '));
      expect(words.split('; changed ').last, isNot(contains(' by ')));
    });

    testWidgets('a status change alone is not a change to the entry: its '
        'note says who and when', (tester) async {
      await open(tester, seed: [_penicillin, _peanut]);
      await press(tester, rowButton(l.allergyInactiveFor('Penicillin')));
      await press(tester, find.text(l.allergyWhyTested));
      await press(tester, button(l.allergyMarkInactive));
      await press(tester, find.text(l.allergiesNotActive(1)));
      expect(find.text('Penicillin'), findsOneWidget);
      expect(find.textContaining('changed'), findsNothing);
      await press(tester, rowButton(l.allergyActiveAgainFor('Penicillin')));
      expect(find.textContaining('changed'), findsNothing);
    });

    testWidgets('the last change is the one named, after a later status '
        'change', (tester) async {
      await open(tester, seed: [_penicillin, _allergy('a2', 'Peanuts')]);
      await change(tester, 'Penicillin V', as: testPersonId);
      await press(tester, rowButton(l.allergyInactiveFor('Penicillin V')));
      await press(tester, find.text(l.allergyWhyTested));
      await press(tester, button(l.allergyMarkInactive));
      await press(tester, find.text(l.allergiesNotActive(1)));
      expect(recorded(tester).data, contains('; changed '));
      expect(recorded(tester).data, endsWith(' by Dr. B. Osei'));
    });
  });

  group('who may change the record', () {
    final seed = [
      _penicillin,
      _allergy('o1', 'Aspirin', clinical: 'inactive'),
      _list(entries: ['a1']),
    ];

    testWidgets('a person who may read and not write sees everything and no '
        'button', (tester) async {
      await open(
        tester,
        seed: seed,
        access: Access(const [
          'user/Patient.rs',
          'user/AllergyIntolerance.rs',
          'user/List.rs',
          'user/Encounter.rs',
          'user/Practitioner.r',
        ]),
      );
      expect(state(tester), '1 allergy');
      expect(find.text('Urticaria, Dyspnea'), findsOneWidget);
      await press(tester, find.text(l.allergiesNotActive(1)));
      expect(find.text('Aspirin'), findsOneWidget);
      expect(pageButtons, findsNothing);
    });

    testWidgets('may write allergies but not the list: no button', (
      tester,
    ) async {
      await open(
        tester,
        seed: seed,
        access: Access(const [
          'user/Patient.rs',
          'user/AllergyIntolerance.cruds',
          'user/List.rs',
          'user/Encounter.rs',
          'user/Practitioner.r',
        ]),
      );
      expect(pageButtons, findsNothing);
    });

    testWidgets('nobody signed in: no button', (tester) async {
      await open(tester, seed: seed, person: null);
      expect(state(tester), '1 allergy');
      expect(pageButtons, findsNothing);
    });

    testWidgets('a person who may not read allergies is told the page could '
        'not be read, and sees no state', (tester) async {
      await open(
        tester,
        seed: seed,
        access: Access(const ['user/Patient.rs', 'user/List.cruds']),
      );
      expect(find.byKey(const ValueKey('allergy-state')), findsNothing);
      expect(find.textContaining('Failed to load'), findsOneWidget);
      expect(find.text('Penicillin'), findsNothing);
      expect(pageButtons, findsNothing);
    });
  });

  group('a save that does not go through', () {
    final seed = [
      _penicillin,
      _list(entries: ['a1']),
    ];

    testWidgets('a failed save says nothing was changed', (tester) async {
      await open(
        tester,
        seed: seed,
        make: (d) => _BadSaves(device: d, fail: true),
      );
      await press(tester, button(l.allergiesConfirmNothingNew));
      expect(msg(tester), l.allergyMsgNotSaved);
      expect(asked(tester), endsWith(' by Nurse A. Akello'));
      // The button works again.
      expect(enabled(tester, l.allergiesConfirmNothingNew), isTrue);
    });

    testWidgets('a refused save says the record changed', (tester) async {
      await open(
        tester,
        seed: seed,
        make: (d) => _BadSaves(device: d, fail: false),
      );
      await press(tester, rowButton(l.allergyInactiveFor('Penicillin')));
      await press(tester, find.text(l.allergyWhyTested));
      await press(tester, button(l.allergyMarkInactive));
      expect(msg(tester), l.allergyMsgChanged);
      // The question stays, with its reason, to try again.
      expect(find.text(l.allergyWhyInactive('Penicillin')), findsOneWidget);
      expect(enabled(tester, l.allergyMarkInactive), isTrue);
    });
  });

  group('found by the review of 2026-12-30', () {
    Practitioner staff(String id, String given, String family) => Practitioner(
      id: FhirId(id),
      name: [
        HumanName(given: [FhirString(given)], family: FhirString(family)),
      ],
    );

    testWidgets('a recorder or note author that points nowhere readable is '
        'left unnamed: the allergies still show, and nothing is refused', (
      tester,
    ) async {
      final refusals = <AccessRefused>[];
      await open(
        tester,
        seed: [
          _allergy('a1', 'Latex', recorded: '2026-12-01').copyWith(
            recorder: Reference(
              reference: FhirString('https://example.org/staff/42'),
            ),
            note: [
              Annotation(
                text: FhirMarkdown('seen in clinic'),
                authorReference: Reference(
                  reference: FhirString('Practitioner/12/'),
                ),
              ),
            ],
          ),
          _allergy('a2', 'Eggs').copyWith(
            recorder: Reference(reference: FhirString('RelatedPerson/rp1')),
          ),
          _allergy('a3', 'Wool').copyWith(
            recorder: Reference(reference: FhirString('Practitioner/a b')),
          ),
        ],
        make: (d) => FhirStore(
          device: d,
          personId: testPersonId,
          access: Access(const [
            'user/Patient.rs',
            'user/AllergyIntolerance.rs',
            'user/List.rs',
            'user/Encounter.rs',
            'user/Practitioner.r',
          ]),
          onRefused: refusals.add,
        ),
      );
      expect(state(tester), '3 allergies');
      for (final name in ['Latex', 'Eggs', 'Wool']) {
        expect(find.text(name), findsOneWidget);
      }
      expect(find.textContaining('seen in clinic'), findsOneWidget);
      // Nothing was asked for that this person may not read (the chart
      // around the page asks for records of its own).
      expect(refusals.where((r) => r.interaction == Interaction.read), isEmpty);
    });

    testWidgets('only a record that can hold a name, under an id a record '
        'can have, is read for a name', (tester) async {
      late _ReadLog log;
      await open(
        tester,
        seed: [
          Organization(id: FhirId('o1'), name: FhirString('Lacor')),
          _allergy('a1', 'Latex').copyWith(
            recorder: Reference(reference: FhirString('Organization/o1')),
          ),
          _allergy('a3', 'Wool').copyWith(
            recorder: Reference(reference: FhirString('Practitioner/a b')),
          ),
        ],
        make: (d) => log = _ReadLog(device: d),
      );
      expect(state(tester), '2 allergies');
      expect(log.reads, isNot(contains('Organization/o1')));
      expect(log.reads, isNot(contains('Practitioner/a b')));
    });

    testWidgets('an entry retired and made active again has no question '
        'open, and one a sync retired has none when unfolded', (tester) async {
      await open(
        tester,
        seed: [
          _penicillin,
          _peanut,
          _list(entries: ['a1', 'a2']),
        ],
      );
      expect(find.text(l.allergiesActiveCount(2)), findsOneWidget);
      await press(tester, rowButton(l.allergyInactiveFor('Peanuts')));
      await press(tester, find.text(l.allergyWhyTested));
      await press(tester, button(l.allergyMarkInactive));
      // The heading counts the entries in force only.
      expect(find.text(l.allergiesActiveCount(1)), findsOneWidget);
      await press(tester, find.text(l.allergiesNotActive(1)));
      await press(tester, rowButton(l.allergyActiveAgainFor('Peanuts')));
      expect(find.text(l.allergyWhyInactive('Peanuts')), findsNothing);
      expect(find.byType(TextField), findsNothing);

      await press(tester, rowButton(l.allergyErrorFor('Penicillin')));
      expect(find.byType(TextField), findsOneWidget);
      await tester.runAsync(
        () => device.update(
          _penicillin.copyWith(clinicalStatus: _code(_clinical, 'inactive')),
        ),
      );
      await load(tester);
      // The fold is still open from before.
      expect(find.text('Penicillin'), findsOneWidget);
      expect(find.text(l.allergyWhyError('Penicillin')), findsNothing);
      expect(find.byType(TextField), findsNothing);
    });

    testWidgets('a reason typed for an entry a sync then retired does not '
        'block the other rows', (tester) async {
      await open(
        tester,
        seed: [
          _penicillin,
          _peanut,
          _list(entries: ['a1', 'a2']),
        ],
      );
      await press(tester, rowButton(l.allergyInactiveFor('Peanuts')));
      await tester.enterText(find.byType(TextField), 'grew out of');
      await tester.runAsync(
        () => device.update(
          _peanut.copyWith(clinicalStatus: _code(_clinical, 'inactive')),
        ),
      );
      await load(tester);
      expect(find.byType(TextField), findsNothing);
      await press(tester, rowButton(l.allergyInactiveFor('Penicillin')));
      expect(msg(tester), isNot(l.allergyMsgFinishFirst));
      expect(find.text(l.allergyWhyInactive('Penicillin')), findsOneWidget);
      // What was typed for the entry that is gone is not carried over.
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        isEmpty,
      );
    });

    testWidgets('one reaction: when it began, what caused it, how, and its '
        'note; the kind of substance, and allergy or intolerance', (
      tester,
    ) async {
      await open(
        tester,
        seed: [
          _allergy(
            'a1',
            'Penicillins',
            reactions: [
              AllergyIntoleranceReaction(
                manifestation: [CodeableConcept(text: FhirString('Hives'))],
                substance: CodeableConcept(text: FhirString('Amoxicillin')),
                exposureRoute: CodeableConcept(text: FhirString('Oral')),
                onset: FhirDateTime.fromString('2024-03-05'),
                description: FhirString('after the second dose'),
                note: [Annotation(text: FhirMarkdown('needed adrenaline'))],
              ),
            ],
          ).copyWith(
            category: [
              AllergyIntoleranceCategory('medication'),
              AllergyIntoleranceCategory('food'),
            ],
            type: AllergyIntoleranceType('intolerance'),
          ),
        ],
      );
      final reaction = tester.widget<Text>(find.textContaining('Hives')).data!;
      for (final part in [
        'after the second dose',
        clinicalDay(l).format(DateTime.parse('2024-03-05')),
        l.allergyReactionTo('Amoxicillin'),
        l.allergyReactionRoute('Oral'),
        'needed adrenaline',
      ]) {
        expect(reaction, contains(part), reason: part);
      }
      expect(find.text(l.allergyFactKind), findsOneWidget);
      expect(find.text('Medication, Food'), findsOneWidget);
      expect(find.text(l.allergyFactType), findsOneWidget);
      expect(find.text('Intolerance'), findsOneWidget);
    });

    testWidgets('several reactions: each with what caused it, how, and its '
        'note', (tester) async {
      await open(
        tester,
        seed: [
          _allergy(
            'a1',
            'Penicillins',
            reactions: [
              _reaction(['Hives'], 'mild').copyWith(
                substance: CodeableConcept(text: FhirString('Amoxicillin')),
                note: [Annotation(text: FhirMarkdown('first time'))],
              ),
              _reaction(['Wheeze'], 'severe').copyWith(
                exposureRoute: CodeableConcept(text: FhirString('Injection')),
              ),
            ],
          ),
        ],
      );
      expect(find.text(l.allergyReactionTo('Amoxicillin')), findsOneWidget);
      expect(find.text('first time'), findsOneWidget);
      expect(find.text(l.allergyReactionRoute('Injection')), findsOneWidget);
    });

    testWidgets('who said: the words on the record are shown beside the '
        'kind of person, and a health worker is read by name', (tester) async {
      await open(
        tester,
        seed: [
          staff('pr9', 'Grace', 'Atim'),
          _allergy(
            'a1',
            'Latex',
            asserter: Reference(
              type: FhirUri('RelatedPerson'),
              display: FhirString('Mother, Akello'),
            ),
          ),
          _allergy(
            'a2',
            'Eggs',
            asserter: Reference(reference: FhirString('Practitioner/pr9')),
          ),
          _allergy(
            'a3',
            'Wool',
            asserter: Reference(reference: FhirString('Practitioner/gone')),
          ),
        ],
      );
      expect(find.text('Family or carer · Mother, Akello'), findsOneWidget);
      expect(find.text('Health worker · Grace Atim'), findsOneWidget);
      expect(find.text('Health worker'), findsOneWidget);
    });

    testWidgets('the record that says none is known is shown as recorded, '
        'with who recorded it, and no button of its own', (tester) async {
      final none = _allergy(
        'nka',
        'No known allergy',
        verification: 'confirmed',
        snomed: noKnownAllergyCode,
        recorded: '2026-12-20T09:15:00Z',
        recorder: 'Nurse A. Akello',
        notes: [Annotation(text: FhirMarkdown('asked the mother'))],
      );
      await open(
        tester,
        seed: [
          none,
          _list(entries: ['nka']),
        ],
      );
      expect(state(tester), l.allergiesNoneKnown);
      expect(
        find.text(
          l.allergyByWho(
            dayAndTime(l, DateTime.parse('2026-12-20T09:15:00Z')),
            'Nurse A. Akello',
          ),
        ),
        findsOneWidget,
      );
      expect(find.text('asked the mother'), findsOneWidget);
      expect(
        rowButton(l.allergyInactiveFor(allergyName(l, none))),
        findsNothing,
      );
      expect(rowButton(l.allergyErrorFor(allergyName(l, none))), findsNothing);
    });

    testWidgets('none known in force beside an allergy (a sync) is shown, '
        'not hidden', (tester) async {
      await open(
        tester,
        seed: [
          _penicillin,
          _allergy(
            'nka',
            'No known allergy',
            snomed: noKnownAllergyCode,
            recorder: 'Nurse A. Akello',
          ),
        ],
      );
      expect(state(tester), '1 allergy');
      expect(find.text('No known allergy'), findsOneWidget);
      expect(find.text('Nurse A. Akello'), findsOneWidget);
    });

    testWidgets('two records that say none known: Entered in error marks '
        'both', (tester) async {
      await open(
        tester,
        seed: [
          for (final id in ['n1', 'n2'])
            _allergy(id, 'No known allergy', snomed: noKnownAllergyCode),
          _list(entries: ['n1', 'n2']),
        ],
      );
      await press(tester, button(l.allergyEnteredInError));
      // Two saves, and the page reads the record again after each.
      await load(tester, 30);
      expect(msg(tester), l.allergyMsgNoneError);
      final after = await record(tester);
      expect(after.noneKnown, isEmpty);
      expect(after.notActive, hasLength(2));
      expect(state(tester), l.allergiesNotAskedYet);
    });

    testWidgets('a list from elsewhere that says nil known: None known '
        'records it; Could not ask is not offered over it', (tester) async {
      await open(tester, seed: [_list(reason: 'nilknown')]);
      expect(state(tester), l.allergiesNoneKnown);
      expect(button(l.allergiesCouldNot), findsNothing);
      await press(tester, button(l.allergiesNoneKnown));
      expect(msg(tester), l.allergyMsgNone);
      expect((await record(tester)).noneKnown, hasLength(1));
    });

    testWidgets('leaving the page while a save is under way throws nothing, '
        'and the save lands', (tester) async {
      late _SlowSaves slow;
      await open(tester, make: (d) => slow = _SlowSaves(device: d));
      await tester.tap(button(l.allergiesNoneKnown));
      await load(tester);
      await tester.pumpWidget(const SizedBox());
      slow.go.complete();
      await load(tester);
      expect(tester.takeException(), isNull);
      expect((await record(tester)).noneKnown, hasLength(1));
    });

    testWidgets('a recorder who is a role, a note by a named author and one '
        'by reference, and an onset as an age, a period and a range', (
      tester,
    ) async {
      await open(
        tester,
        seed: [
          staff('pr9', 'Grace', 'Atim'),
          PractitionerRole(
            id: FhirId('role1'),
            practitioner: Reference(reference: FhirString('Practitioner/pr9')),
          ),
          _allergy(
            'a1',
            'Latex',
            recorded: '2026-12-01',
            onset: Age(
              value: FhirDecimal(7),
              unit: FhirString('years'),
              system: FhirUri('http://unitsofmeasure.org'),
              code: FhirCode('a'),
            ),
            notes: [
              Annotation(
                text: FhirMarkdown('told by the school'),
                authorString: FhirString('Sister Apio'),
              ),
              Annotation(
                text: FhirMarkdown('checked again'),
                authorReference: Reference(
                  reference: FhirString('Practitioner/pr9'),
                ),
                time: FhirDateTime.fromString('2026-12-05'),
              ),
            ],
          ).copyWith(
            recorder: Reference(
              reference: FhirString('PractitionerRole/role1'),
            ),
          ),
          _allergy(
            'a2',
            'Eggs',
            onset: Period(
              start: FhirDateTime.fromString('2019'),
              end: FhirDateTime.fromString('2021'),
            ),
          ),
          _allergy(
            'a3',
            'Wool',
            onset: Range(
              low: Quantity(
                value: FhirDecimal(2),
                unit: FhirString('years'),
                system: FhirUri('http://unitsofmeasure.org'),
                code: FhirCode('a'),
              ),
              high: Quantity(
                value: FhirDecimal(4),
                unit: FhirString('years'),
                system: FhirUri('http://unitsofmeasure.org'),
                code: FhirCode('a'),
              ),
            ),
          ),
        ],
      );
      expect(
        find.text(
          l.allergyByWho(
            clinicalDay(l).format(DateTime.parse('2026-12-01')),
            'Grace Atim',
          ),
        ),
        findsOneWidget,
      );
      expect(find.text('told by the school · Sister Apio'), findsOneWidget);
      expect(
        find.text(
          'checked again · ${l.allergyByWho(_dec5(l), 'Grace Atim')}',
        ),
        findsOneWidget,
      );
      expect(find.text(l.atAge('7')), findsOneWidget);
      expect(find.text('2019 – 2021'), findsOneWidget);
      expect(find.text(l.atAge('2–4')), findsOneWidget);
      expect(find.text(l.allergyNotRecorded), findsWidgets);
    });

    testWidgets('who changed it is the person who saved that change, not '
        'who later changed its status', (tester) async {
      await open(
        tester,
        seed: [
          _penicillin,
          staff('00000000-0000-4000-8000-0000000000a2', 'Zawadi', 'Okello'),
        ],
      );
      await tester.runAsync(() async {
        final mine = await memoryStore(device: device);
        final theirs = await memoryStore(device: device, personId: _other);
        final next = _penicillin.copyWith(
          code: CodeableConcept(text: FhirString('Penicillin V')),
        );
        await mine.update(next);
        await theirs.update(
          next.copyWith(clinicalStatus: _code(_clinical, 'resolved')),
        );
      });
      await load(tester);
      await press(tester, find.text(l.allergiesNotActive(1)));
      final words = tester
          .widget<Text>(find.textContaining('Dr. C. Nabirye'))
          .data!;
      expect(words, endsWith(' by Dr. B. Osei'));
      expect(find.textContaining('Zawadi'), findsNothing);
    });

    for (final scale in [1.0, 2.0]) {
      testWidgets('in Arabic at 360 wide and $scale times the text size, '
          'with the could-not-ask question open, nothing runs out of its '
          'box', (tester) async {
        final ar = lookupAppLocalizations(const Locale('ar'));
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await open(
          tester,
          seed: [_allergy('o1', 'Aspirin', clinical: 'inactive')],
          width: 360,
          height: 640,
          locale: const Locale('ar'),
        );
        expect(state(tester), ar.allergiesNotAskedYet);
        await press(tester, button(ar.allergiesCouldNot));
        expect(find.text(ar.allergyWhyCant), findsOneWidget);
        expect(tester.takeException(), isNull);
        for (final e in find.byType(Text).evaluate()) {
          final box = e.renderObject! as RenderBox;
          if (!box.hasSize || !box.attached) continue;
          final left = box.localToGlobal(Offset.zero).dx;
          expect(left, greaterThanOrEqualTo(0));
          expect(left + box.size.width, lessThanOrEqualTo(360.01));
        }
      });
    }
  });

  group('layout', () {
    final long = _allergy(
      'a3',
      'Trimethoprim-sulfamethoxazole (co-trimoxazole) and every other '
          'sulfonamide antibiotic',
      verification: 'unconfirmed',
      reactions: [
        _reaction([
          'Stevens-Johnson syndrome',
          'Toxic epidermal necrolysis',
          'Supercalifragilisticexpialidociousreactionwithnobreaks',
        ], 'severe'),
      ],
      onset: FhirString('some time in the rainy season before the last one'),
      recorded: '2026-12-03T10:00:00Z',
      recorder: 'Clinical Officer Oluwaseun Adebayo-Okonkwo',
    );
    final seed = [
      _penicillin,
      _peanut,
      long,
      _allergy('o1', 'Aspirin', clinical: 'inactive'),
      _list(entries: ['a1', 'a2', 'a3']),
    ];

    for (final width in [360.0, 412.0, 820.0, 1440.0]) {
      for (final scale in [1.0, 2.0]) {
        testWidgets('at $width wide and $scale times the text size nothing '
            'runs out of its box, with a question open', (tester) async {
          tester.platformDispatcher.textScaleFactorTestValue = scale;
          addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
          await open(tester, seed: seed, width: width, height: 640);
          expect(tester.takeException(), isNull);
          await press(tester, rowButton(l.allergyInactiveFor('Penicillin')));
          expect(find.text(l.allergyWhyInactive('Penicillin')), findsOneWidget);
          expect(tester.takeException(), isNull);
          await press(tester, button(l.cancel));
          await press(tester, find.text(l.allergiesNotActive(1)));
          expect(find.text('Aspirin'), findsOneWidget);
          expect(tester.takeException(), isNull);
          // Every piece of text lies inside the screen's width.
          for (final e in find.byType(Text).evaluate()) {
            final box = e.renderObject! as RenderBox;
            if (!box.hasSize || !box.attached) continue;
            final left = box.localToGlobal(Offset.zero).dx;
            expect(left, greaterThanOrEqualTo(0));
            expect(left + box.size.width, lessThanOrEqualTo(width + 0.01));
          }
        });
      }
    }

    testWidgets('a wide card puts five facts across; a narrow one, name '
        'beside value down the card', (tester) async {
      await open(tester, seed: [_penicillin], width: 1440);
      double top(String words) => tester.getTopLeft(find.text(words)).dy;
      expect(top(l.allergyFactReaction), top(l.allergyFactSeverity));
      expect(top(l.allergyFactSeverity), top(l.allergyFactSure));
      // Who recorded it has a line of its own, name beside value.
      final value = find.textContaining('Dr. C. Nabirye');
      expect(top(l.allergyFactRecorded), greaterThan(top('Severe')));
      expect(
        tester.getTopLeft(value).dy,
        closeTo(top(l.allergyFactRecorded), 4),
      );
    });

    testWidgets('on a phone each fact is under the last, name beside value', (
      tester,
    ) async {
      await open(tester, seed: [_penicillin], width: 360);
      double top(String words) => tester.getTopLeft(find.text(words)).dy;
      expect(
        top(l.allergyFactSeverity),
        greaterThan(top(l.allergyFactReaction)),
      );
      expect(top(l.allergyFactWhen), greaterThan(top(l.allergyFactSeverity)));
      expect(top('Severe'), closeTo(top(l.allergyFactSeverity), 4));
      expect(
        tester.getTopLeft(find.text('Severe')).dx,
        greaterThan(tester.getTopLeft(find.text(l.allergyFactSeverity)).dx),
      );
    });
  });

  group('on a phone, the question asked before an entry is retired', () {
    const height = 640.0;
    for (final error in [false, true]) {
      testWidgets('opens on the screen, not below it '
          '(${error ? 'entered in error' : 'no longer active'})', (
        tester,
      ) async {
        await open(
          tester,
          seed: [
            _penicillin,
            _peanut,
            _list(entries: ['a1', 'a2']),
          ],
          width: 360,
          height: height,
        );
        final row = rowButton(
          error
              ? l.allergyErrorFor('Peanuts')
              : l.allergyInactiveFor('Peanuts'),
        );
        // The row's buttons at the bottom edge: the question, under the
        // facts, has no room below them.
        await Scrollable.ensureVisible(tester.element(row), alignment: 1);
        await tester.pump();
        await tester.tap(row);
        await load(tester, 5);
        final asked = find.text(
          error
              ? l.allergyWhyError('Peanuts')
              : l.allergyWhyInactive('Peanuts'),
        );
        expect(tester.getTopLeft(asked).dy, greaterThanOrEqualTo(0));
        final save = button(
          error ? l.allergyMarkError : l.allergyMarkInactive,
        );
        expect(tester.getBottomLeft(save).dy, lessThanOrEqualTo(height));
        expect(asked.hitTestable(), findsOneWidget);
        expect(save.hitTestable(), findsOneWidget);
      });
    }
  });

  group('on a phone, what nobody recorded', () {
    testWidgets('is named on one line, each fact by name, not a row '
        'apiece', (tester) async {
      await open(
        tester,
        seed: [_allergy('a9', 'Latex', clinical: null)],
        width: 360,
      );
      final names = [
        l.allergyFactReaction,
        l.allergyFactSeverity,
        l.allergyFactWhen,
        l.allergyFactWho,
        l.allergyFactSure,
        // Not "Not recorded: Recorded".
        l.allergyFactRecordedBy,
      ];
      expect(
        find.text(l.allergyNotRecordedOf(names.join(', '))),
        findsOneWidget,
      );
      expect(find.text(l.allergyFactRecorded), findsNothing);
      // No row for a fact that has nothing to show.
      expect(find.text(l.allergyNotRecorded), findsNothing);
      for (final name in names) {
        expect(find.text(name), findsNothing, reason: name);
      }
    });

    testWidgets('what was recorded keeps its rows; the line names only the '
        'rest, under them', (tester) async {
      await open(
        tester,
        seed: [
          _allergy(
            'a9',
            'Latex',
            reactions: [
              _reaction(['Rash'], 'mild'),
            ],
          ),
        ],
        width: 360,
      );
      final names = [
        l.allergyFactWhen,
        l.allergyFactWho,
        l.allergyFactSure,
        l.allergyFactRecordedBy,
      ];
      final line = find.text(l.allergyNotRecordedOf(names.join(', ')));
      expect(line, findsOneWidget);
      expect(find.text(l.allergyFactReaction), findsOneWidget);
      expect(find.text('Rash'), findsOneWidget);
      expect(find.text(l.allergyFactSeverity), findsOneWidget);
      expect(find.text('Mild'), findsOneWidget);
      expect(
        tester.getTopLeft(line).dy,
        greaterThan(tester.getTopLeft(find.text('Mild')).dy),
      );
    });

    testWidgets('several reactions keep a line each; the rest is named', (
      tester,
    ) async {
      await open(
        tester,
        seed: [
          _allergy(
            'a1',
            'Penicillin',
            reactions: [
              _reaction(['Urticaria'], 'mild'),
              _reaction(['Anaphylaxis'], 'severe'),
            ],
          ),
        ],
        width: 360,
      );
      expect(find.text(l.allergyFactReaction), findsOneWidget);
      expect(find.text('Urticaria · mild'), findsOneWidget);
      expect(find.text('Anaphylaxis · severe'), findsOneWidget);
      expect(
        find.text(
          l.allergyNotRecordedOf(
            [
              l.allergyFactWhen,
              l.allergyFactWho,
              l.allergyFactSure,
              l.allergyFactRecordedBy,
            ].join(', '),
          ),
        ),
        findsOneWidget,
      );
    });

    for (final width in [360.0, 1440.0]) {
      testWidgets('several reactions with no words in any are a reaction '
          'not recorded, at $width wide', (tester) async {
        await open(
          tester,
          seed: [
            _allergy(
              'a1',
              'Penicillin',
              // Each holds a coding system and no word or code.
              reactions: [
                for (var i = 0; i < 2; i++)
                  AllergyIntoleranceReaction(
                    manifestation: [
                      CodeableConcept(
                        coding: [
                          Coding(system: FhirUri('http://snomed.info/sct')),
                        ],
                      ),
                    ],
                  ),
              ],
              recorded: '2026-12-01T08:30:00Z',
            ),
          ],
          width: width,
        );
        if (width < 560) {
          expect(
            find.text(
              l.allergyNotRecordedOf(
                [
                  l.allergyFactReaction,
                  l.allergyFactWhen,
                  l.allergyFactWho,
                  l.allergyFactSure,
                ].join(', '),
              ),
            ),
            findsOneWidget,
          );
        } else {
          // Reaction, when, who said, how sure.
          expect(find.text(l.allergyNotRecorded), findsNWidgets(4));
          expect(
            tester.getTopLeft(find.text(l.allergyNotRecorded).first).dx,
            tester.getTopLeft(find.text(l.allergyFactReaction)).dx,
          );
        }
      });
    }

    testWidgets('risk, last reaction, kind and type keep their rows', (
      tester,
    ) async {
      await open(
        tester,
        seed: [
          _allergy('a1', 'Penicillin').copyWith(
            criticality: AllergyIntoleranceCriticality('high'),
            lastOccurrence: FhirDateTime.fromString('2024-03'),
            category: [AllergyIntoleranceCategory('medication')],
            type: AllergyIntoleranceType('allergy'),
          ),
        ],
        width: 360,
      );
      for (final (name, words) in [
        (l.allergyFactCriticality, 'High'),
        (l.allergyFactLast, 'Mar 2024'),
        (l.allergyFactKind, l.allergyKindName('medication')),
        (l.allergyFactType, l.allergyTypeName('allergy')),
      ]) {
        expect(find.text(name), findsOneWidget, reason: name);
        expect(
          tester.getTopLeft(find.text(words)).dy,
          closeTo(tester.getTopLeft(find.text(name)).dy, 4),
          reason: name,
        );
      }
      expect(
        find.text(
          l.allergyNotRecordedOf(
            [
              l.allergyFactReaction,
              l.allergyFactSeverity,
              l.allergyFactWhen,
              l.allergyFactWho,
              l.allergyFactSure,
              l.allergyFactRecordedBy,
            ].join(', '),
          ),
        ),
        findsOneWidget,
      );
    });

    testWidgets('a record that none is known names only who recorded it', (
      tester,
    ) async {
      await open(
        tester,
        seed: [
          _allergy('f1', 'No known food allergy', snomed: '429625007'),
        ],
        width: 360,
      );
      expect(
        find.text(l.allergyNotRecordedOf(l.allergyFactRecordedBy)),
        findsOneWidget,
      );
      expect(find.text(l.allergyFactReaction), findsNothing);
      expect(find.textContaining(l.allergyFactSeverity), findsNothing);
    });

    testWidgets('in Arabic the names are joined by the Arabic comma', (
      tester,
    ) async {
      final ar = lookupAppLocalizations(const Locale('ar'));
      await open(
        tester,
        seed: [
          _allergy(
            'a9',
            'Latex',
            reactions: [
              _reaction(['Rash', 'Itch'], 'mild'),
            ],
          ).copyWith(
            category: [
              AllergyIntoleranceCategory('medication'),
              AllergyIntoleranceCategory('food'),
            ],
          ),
          // Several reactions: each line's signs are joined the same way.
          _allergy(
            'a8',
            'Peanuts',
            reactions: [
              _reaction(['Hives', 'Wheeze'], 'mild'),
              _reaction(['Swelling'], 'severe'),
            ],
          ),
        ],
        width: 360,
        locale: const Locale('ar'),
      );
      expect(
        find.text(
          '${ar.allergyKindName('medication')}، '
          '${ar.allergyKindName('food')}',
        ),
        findsOneWidget,
      );
      expect(find.textContaining('Hives، Wheeze'), findsOneWidget);
      expect(
        find.text(
          ar.allergyNotRecordedOf(
            [
              ar.allergyFactWhen,
              ar.allergyFactWho,
              ar.allergyFactSure,
              ar.allergyFactRecordedBy,
            ].join('، '),
          ),
        ),
        findsNWidgets(2),
      );
      expect(find.textContaining('Rash، Itch'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('with every fact recorded there is no such line', (
      tester,
    ) async {
      await open(tester, seed: [_penicillin], width: 360);
      expect(find.textContaining(l.allergyNotRecorded), findsNothing);
    });

    testWidgets('a wide card still says Not recorded under each name', (
      tester,
    ) async {
      await open(
        tester,
        seed: [_allergy('a9', 'Latex', clinical: null)],
        width: 1440,
      );
      expect(find.text(l.allergyNotRecorded), findsNWidgets(6));
      expect(find.textContaining('${l.allergyNotRecorded}:'), findsNothing);
      expect(find.textContaining(l.allergyFactWhen), findsOneWidget);
    });
  });

  testWidgets("every text box is kept from the phone's autofill", (
    tester,
  ) async {
    await open(tester, seed: [_penicillin]);
    await press(tester, rowButton(l.allergyInactiveFor('Penicillin')));
    expect(
      tester.widget<TextField>(find.byType(TextField)).autofillHints,
      isNull,
    );
  });
}
