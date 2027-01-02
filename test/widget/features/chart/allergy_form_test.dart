import 'dart:async';

import 'package:auto_route/auto_route.dart';
import 'package:fhir_r4/fhir_r4.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scarab/core/fhir/fhir_store.dart';
import 'package:scarab/core/routing/router.dart';
import 'package:scarab/core/security/access.dart';
import 'package:scarab/core/security/roles.dart';
import 'package:scarab/core/security/session.dart';
import 'package:scarab/core/security/sign_in_audit.dart';
import 'package:scarab/features/chart/allergy_record.dart';
import 'package:scarab/features/chart/note_writer.dart';
import 'package:scarab/features/chart/screens/allergies_screen.dart';
import 'package:scarab/features/chart/screens/chart_screen.dart';
import 'package:scarab/features/chart/widgets/allergy_form.dart';
import 'package:scarab/features/chart/widgets/chart_card.dart';
import 'package:scarab/features/chart/widgets/write_pane.dart';
import 'package:scarab/l10n/l10n.dart';
import 'package:scarab/shared/providers/store_provider.dart';

import '../../../helpers/chart_log_helpers.dart';
import '../../../helpers/fhir_builders.dart';
import '../../../helpers/store_helpers.dart';

const _pid = 'p1';
const _me = AuditPerson(
  practitionerId: 'pr-osei',
  personId: testPersonId,
  name: 'Dr. B. Osei',
);

CodeableConcept _status(String system, String code) => CodeableConcept(
  coding: [
    Coding(
      system: FhirUri('http://terminology.hl7.org/CodeSystem/$system'),
      code: FhirCode(code),
    ),
  ],
);

AllergyIntolerance _allergy(
  String id,
  String text, {
  List<AllergyIntoleranceReaction>? reactions,
  String? sure = 'unconfirmed',
}) => AllergyIntolerance(
  id: FhirId(id),
  clinicalStatus: _status('allergyintolerance-clinical', 'active'),
  verificationStatus: sure == null
      ? null
      : _status('allergyintolerance-verification', sure),
  code: CodeableConcept(text: FhirString(text)),
  patient: Reference(reference: FhirString('Patient/$_pid')),
  onsetX: FhirDateTime.fromString('2010'),
  reaction: reactions,
);

AllergyIntoleranceReaction _reaction(String sign, String severity) =>
    AllergyIntoleranceReaction(
      manifestation: [CodeableConcept(text: FhirString(sign))],
      severity: AllergyIntoleranceSeverity(severity),
    );

final AllergyIntolerance _penicillin = _allergy(
  'a1',
  'Penicillin',
  reactions: [_reaction('Rash', 'mild')],
);

/// A store that takes no call to forget a form, as one closed just after
/// the allergy was saved.
class _ClosedAfter extends FhirStore {
  _ClosedAfter({required super.device})
    : super(
        personId: testPersonId,
        access: clinicianAccess,
        onRefused: (_) {},
      );

  @override
  Future<void> deleteUnsaved({
    required String patientId,
    required String kind,
  }) => Future.error(StateError('The store is closed'));
}

/// Keeps the form in memory, as the store will on the device.
class _Keep implements AllergyKeep {
  String? json;
  DateTime typedAt = DateTime(2026, 12, 30, 14, 5);
  int writes = 0;
  bool fails = false;
  bool failsRead = false;
  bool hangs = false;

  @override
  Future<void> write(String json) async {
    writes++;
    if (fails) throw StateError('not written');
    if (hangs) await Completer<void>().future;
    this.json = json;
  }

  @override
  Future<({String json, DateTime typedAt})?> read() async {
    if (failsRead) throw StateError('not read');
    return json == null ? null : (json: json!, typedAt: typedAt);
  }

  @override
  Future<void> delete() async => json = null;
}

void main() {
  final l = lookupAppLocalizations(const Locale('en'));
  late FhirStore store;
  // Null: the store itself keeps the form.
  _Keep? held;
  _Keep keep() => held!;
  setUp(() => held = _Keep());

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
    Locale? locale,
    FhirStore? on,
  }) async {
    tester.view.physicalSize = Size(width, height) * 2;
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    store =
        on ??
        (await tester.runAsync(
          () => memoryStore(
            seed: [
              buildPatient(id: _pid),
              ...seed,
            ],
          ),
        ))!;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          fhirStoreProvider.overrideWithValue(store),
          chartLogProvider.overrideWithValue(RecordingChartLog()),
          noteAuthorProvider.overrideWithValue(_me),
          if (held != null) allergyKeepProvider.overrideWith((ref, _) => held),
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
  }

  Future<AllergyRecord> record(WidgetTester tester) async {
    await load(tester, 20);
    return (await tester.runAsync(() => readAllergyRecord(store, _pid)))!;
  }

  Finder button(String words) => find
      .ancestor(
        of: find.text(words),
        matching: find.bySubtype<ButtonStyleButton>(),
      )
      .last;

  Finder inForm(Finder f) =>
      find.descendant(of: find.byType(AllergyForm), matching: f);

  Future<void> tap(WidgetTester tester, Finder f) async {
    await tester.ensureVisible(f);
    await tester.pump();
    await tester.tap(f);
    await load(tester);
  }

  Future<void> add(WidgetTester tester) => tap(tester, button(l.allergyAdd));
  Future<void> change(WidgetTester tester, String name) =>
      tap(tester, find.bySemanticsLabel(l.allergyChangeFor(name)));
  final substance = find.byKey(const ValueKey('allergy-substance'));
  final reaction = find.byKey(const ValueKey('allergy-reaction'));
  final when = find.byKey(const ValueKey('allergy-when'));
  final form = find.byType(AllergyForm);

  Future<void> type(WidgetTester tester, Finder f, String words) async {
    await tester.ensureVisible(f);
    await tester.enterText(f, words);
    await tester.pump();
  }

  Finder chip(String words) => inForm(find.widgetWithText(ChoiceChip, words));
  bool picked(WidgetTester tester, String words) =>
      tester.widget<ChoiceChip>(chip(words)).selected;
  bool offered(WidgetTester tester, String words) =>
      tester.widget<ChoiceChip>(chip(words)).onSelected != null;
  String status(WidgetTester tester) {
    final f = find.byKey(const ValueKey('allergy-form-status'));
    return f.evaluate().isEmpty ? '' : tester.widget<Text>(f).data!;
  }

  group('adding', () {
    testWidgets('every field is saved as given', (tester) async {
      await open(tester);
      await add(tester);
      expect(form, findsOneWidget);
      await type(tester, substance, ' Latex ');
      await type(tester, reaction, 'urticaria, swollen lips');
      await tap(tester, chip(l.allergySeverityName('severe')));
      await type(tester, when, '2019');
      await tap(tester, chip(l.allergyWhoName('family')));
      await tap(tester, chip(l.allergySureName('confirmed')));
      await tap(tester, button(l.allergySave));
      final r = await record(tester);
      final a = r.active.single.toJson();
      expect(form, findsNothing);
      expect((a['code'] as Map)['text'], 'Latex');
      final saved = (a['reaction'] as List).single as Map;
      expect(saved['severity'], 'severe');
      expect(saved['manifestation'], [
        {
          'coding': [
            {
              'system': 'http://snomed.info/sct',
              'code': '126485001',
              'display': 'Urticaria',
            },
          ],
          'text': 'Urticaria',
        },
        {'text': 'swollen lips'},
      ]);
      expect(a['onsetDateTime'], '2019');
      expect((a['asserter'] as Map)['type'], 'RelatedPerson');
      expect(
        a['verificationStatus'],
        _status('allergyintolerance-verification', 'confirmed').toJson(),
      );
      expect(find.text(l.allergyMsgSaved('Latex')), findsOneWidget);
    });

    testWidgets('only the substance is needed, and it is', (tester) async {
      await open(tester);
      await add(tester);
      await tap(tester, button(l.allergySave));
      expect(find.text(l.allergyNeedSubstance), findsOneWidget);
      expect((await record(tester)).active, isEmpty);
      await type(tester, substance, 'Egg');
      expect(find.text(l.allergyNeedSubstance), findsNothing);
      await tap(tester, button(l.allergySave));
      final a = (await record(tester)).active.single;
      expect(a.reaction, isNull);
      expect(a.onsetX, isNull);
      expect(a.asserter, isNull);
      expect(
        a.verificationStatus?.coding?.single.code?.valueString,
        'unconfirmed',
      );
    });

    testWidgets('one already on the list is not added again', (tester) async {
      await open(tester, seed: [_penicillin]);
      await add(tester);
      await type(tester, substance, 'penicillin');
      await tap(tester, button(l.allergySave));
      expect(find.text(l.allergyAlreadyForm('penicillin')), findsOneWidget);
      expect((await record(tester)).active, hasLength(1));
      expect(form, findsOneWidget);
    });

    testWidgets('a severity waits for a reaction, and goes with it', (
      tester,
    ) async {
      await open(tester);
      await add(tester);
      final mild = l.allergySeverityName('mild');
      expect(offered(tester, mild), isFalse);
      expect(find.text(l.allergySeverityNeeds), findsOneWidget);
      await type(tester, reaction, 'Cough');
      expect(offered(tester, mild), isTrue);
      await tap(tester, button(l.allergyReactionAdd));
      await tap(tester, chip(mild));
      expect(picked(tester, mild), isTrue);
      await tap(tester, find.byTooltip(l.allergyReactionRemove('Cough')));
      expect(offered(tester, mild), isFalse);
      expect(picked(tester, mild), isFalse);
      // It was that reaction's, not the next one's.
      await type(tester, reaction, 'Wheal');
      await tap(tester, button(l.allergyReactionAdd));
      expect(offered(tester, mild), isTrue);
      expect(picked(tester, mild), isFalse);
    });

    testWidgets('a suggestion is added when picked; Enter adds the words '
        'typed', (tester) async {
      await open(tester);
      await add(tester);
      await type(tester, reaction, 'erupt');
      await load(tester, 3);
      expect(find.text('Bullous eruption'), findsOneWidget);
      await tester.tap(find.text('Bullous eruption'));
      await load(tester, 3);
      expect(
        inForm(find.widgetWithText(InputChip, 'Bullous eruption')),
        findsOneWidget,
      );
      expect(tester.widget<TextField>(reaction).controller!.text, isEmpty);
      await type(tester, reaction, 'erupt');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await load(tester, 3);
      expect(inForm(find.widgetWithText(InputChip, 'erupt')), findsOneWidget);
      expect(inForm(find.byType(InputChip)), findsNWidgets(2));
    });

    testWidgets('names that start with what is typed come first', (
      tester,
    ) async {
      await open(tester);
      await add(tester);
      await type(tester, reaction, 'erupt');
      await load(tester, 3);
      // By itself in the list order it is the last of the three.
      final first = tester.getTopLeft(find.text('Eruption')).dy;
      for (final other in ['Papular eruption', 'Bullous eruption']) {
        expect(tester.getTopLeft(find.text(other)).dy, greaterThan(first));
      }
    });

    testWidgets('words with no year in them get the day they were written', (
      tester,
    ) async {
      await open(tester);
      await add(tester);
      await type(tester, substance, 'Egg');
      await type(tester, when, '8 years ago');
      await tap(tester, button(l.allergySave));
      final a = (await record(tester)).active.single;
      expect(
        allergyWhen(a),
        l.allergyWhenEntered(
          '8 years ago',
          clinicalDay(l).format(DateTime.now()),
        ),
      );
    });

    testWidgets('Today is saved as a date, and never over words typed', (
      tester,
    ) async {
      await open(tester);
      await add(tester);
      await type(tester, substance, 'Egg');
      await type(tester, when, 'as a child');
      await tap(tester, button(l.allergyToday));
      expect(tester.widget<TextField>(when).controller!.text, 'as a child');
      await type(tester, when, '');
      await tap(tester, button(l.allergyToday));
      await tap(tester, button(l.allergySave));
      final a = (await record(tester)).active.single;
      expect(a.onsetX, isA<FhirDateTime>());
      expect(allergyWhen(a), DateTime.now().toIso8601String().substring(0, 10));
    });

    testWidgets('Save and add another saves, says so, and opens an empty '
        'form', (tester) async {
      await open(tester);
      await add(tester);
      await type(tester, substance, 'Egg');
      await tap(tester, button(l.allergySaveAgain));
      expect(form, findsOneWidget);
      expect(status(tester), l.allergyMsgSaved('Egg'));
      expect(tester.widget<TextField>(substance).controller!.text, isEmpty);
      expect((await record(tester)).active, hasLength(1));
    });
  });

  group('changing', () {
    testWidgets('the form opens with the entry, and saves what changed', (
      tester,
    ) async {
      await open(tester, seed: [_penicillin]);
      await change(tester, 'Penicillin');
      expect(tester.widget<TextField>(substance).readOnly, isTrue);
      expect(
        tester.widget<TextField>(substance).controller!.text,
        'Penicillin',
      );
      expect(inForm(find.widgetWithText(InputChip, 'Rash')), findsOneWidget);
      expect(picked(tester, l.allergySeverityName('mild')), isTrue);
      expect(tester.widget<TextField>(when).controller!.text, '2010');
      expect(picked(tester, l.allergySureName('unconfirmed')), isTrue);
      expect(find.text(l.allergySaveAgain), findsNothing);
      await tap(tester, chip(l.allergySeverityName('severe')));
      await tap(tester, button(l.allergySave));
      final a = (await record(tester)).active.single;
      expect(a.id?.valueString, 'a1');
      expect(a.reaction?.single.severity?.valueString, 'severe');
      expect(reactionWords(a.reaction!.single.manifestation.single), 'Rash');
      expect(find.text(l.allergyMsgEdited('Penicillin')), findsOneWidget);
    });

    testWidgets('one changed by somebody else meanwhile is not written over', (
      tester,
    ) async {
      await open(tester, seed: [_penicillin]);
      await change(tester, 'Penicillin');
      await tester.runAsync(() async {
        final now = await readAllergyRecord(store, _pid);
        await store.writeTogether(
          update: [
            now.active.single.copyWith(
              onsetX: FhirDateTime.fromString('1999'),
            ),
          ],
          create: [],
        );
      });
      await load(tester, 20);
      await tap(tester, chip(l.allergySeverityName('severe')));
      await tap(tester, button(l.allergySave));
      expect(status(tester), l.allergyFormChanged);
      expect(form, findsOneWidget);
      final a = (await record(tester)).active.single;
      expect(allergyWhen(a), '1999');
      expect(a.reaction?.single.severity?.valueString, 'mild');
    });

    testWidgets('an entry the form cannot show has no Change, and says why', (
      tester,
    ) async {
      await open(
        tester,
        seed: [
          _allergy(
            'a1',
            'Penicillin',
            reactions: [
              _reaction('Rash', 'mild'),
              _reaction('Wheal', 'severe'),
            ],
          ),
        ],
      );
      expect(
        find.bySemanticsLabel(l.allergyChangeFor('Penicillin')),
        findsNothing,
      );
      expect(find.text(l.allergyCannotChange), findsOneWidget);
    });

    testWidgets('a status that is neither of the two stays unless one is '
        'picked', (tester) async {
      await open(
        tester,
        seed: [_allergy('a1', 'Penicillin', sure: 'presumed')],
      );
      await change(tester, 'Penicillin');
      expect(picked(tester, l.allergySureName('unconfirmed')), isFalse);
      expect(picked(tester, l.allergySureName('confirmed')), isFalse);
      await type(tester, when, '2011');
      await tap(tester, button(l.allergySave));
      expect(
        (await record(tester))
            .active
            .single
            .verificationStatus
            ?.coding
            ?.single
            .code
            ?.valueString,
        'presumed',
      );
    });

    testWidgets('the entry in the form is not retired under it', (
      tester,
    ) async {
      await open(tester, seed: [_penicillin]);
      await change(tester, 'Penicillin');
      await type(tester, when, '2011');
      await tap(
        tester,
        find.bySemanticsLabel(l.allergyInactiveFor('Penicillin')),
      );
      expect(find.text(l.allergyWhyInactive('Penicillin')), findsNothing);
      expect(status(tester), l.allergyFormFirst);
    });
  });

  group('what was typed is not lost', () {
    testWidgets('Cancel asks first; Keep editing keeps, Discard drops', (
      tester,
    ) async {
      await open(tester);
      await add(tester);
      await type(tester, substance, 'Egg');
      await tap(tester, button(l.cancel));
      expect(status(tester), l.allergyDiscardAsk);
      await tap(tester, button(l.allergyKeepEditing));
      expect(tester.widget<TextField>(substance).controller!.text, 'Egg');
      await tap(tester, button(l.cancel));
      await tap(tester, button(l.allergyDiscard));
      expect(form, findsNothing);
      expect((await record(tester)).active, isEmpty);
    });

    testWidgets('Cancel with nothing typed closes at once', (tester) async {
      await open(tester);
      await add(tester);
      await tap(tester, button(l.cancel));
      expect(form, findsNothing);
    });

    testWidgets('the note takes the dock, the chart says an allergy waits, '
        'and Continue brings it back', (tester) async {
      await open(tester);
      await add(tester);
      expect(find.byType(WritePane), findsNothing);
      await type(tester, substance, 'Egg');
      await tap(tester, inForm(button(l.writeNote)));
      expect(form, findsNothing);
      expect(find.byType(WritePane), findsOneWidget);
      expect(find.text(l.allergyHeld), findsOneWidget);
      await tap(tester, button(l.allergyContinue));
      expect(tester.widget<TextField>(substance).controller!.text, 'Egg');
      expect(find.text(l.allergyHeld), findsNothing);
    });

    testWidgets('Change on another entry asks before dropping it', (
      tester,
    ) async {
      await open(tester, seed: [_penicillin]);
      await add(tester);
      await type(tester, substance, 'Egg');
      await change(tester, 'Penicillin');
      expect(status(tester), l.allergyDiscardAsk);
      expect(tester.widget<TextField>(substance).controller!.text, 'Egg');
    });

    testWidgets('leaving the chart asks first', (tester) async {
      await open(tester);
      await add(tester);
      await type(tester, substance, 'Egg');
      await tester.binding.handlePopRoute();
      await load(tester);
      expect(find.byType(ChartScreen), findsOneWidget);
      expect(status(tester), l.allergyDiscardAsk);
    });

    testWidgets('a save from another page of the chart is said there', (
      tester,
    ) async {
      await open(tester);
      await add(tester);
      await type(tester, substance, 'Egg');
      await tap(tester, find.text(l.menuOrders).first);
      // The page left is gone once the change of page has run.
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      expect(find.byType(AllergiesScreen), findsNothing);
      expect(form, findsOneWidget);
      await tap(tester, button(l.allergySave));
      expect(find.text(l.allergyMsgSaved('Egg')), findsOneWidget);
    });
  });

  group('kept as typed, and brought back', () {
    /// The chart closes, as at a lock, and is opened again.
    Future<void> lockAndReturn(
      WidgetTester tester, {
      List<Resource> seed = const [],
    }) async {
      await tester.pumpWidget(const SizedBox());
      await load(tester);
      await open(tester, seed: seed);
    }

    String words(WidgetTester tester, Finder f) =>
        tester.widget<TextField>(f).controller!.text;
    String marked() => l.allergyRestored(
      dayAndTime(l, DateTime(2026, 12, 30, 14, 5)),
    );

    testWidgets('every field comes back after a lock at once, marked with '
        'when it was typed', (tester) async {
      await open(tester);
      await add(tester);
      await type(tester, substance, 'Egg');
      await type(tester, reaction, 'Urticaria,');
      await tap(tester, inForm(button(l.allergyReactionAdd)));
      await type(tester, reaction, 'itchy ey');
      await tap(tester, chip(l.allergySeverityName('moderate')));
      await type(tester, when, 'as a child');
      await tap(tester, chip(l.allergyWhoName('patient')));
      await tap(tester, chip(l.allergySureName('confirmed')));
      await lockAndReturn(tester);

      expect(form, findsNothing);
      expect(
        find.text(
          l.allergyHeldSince(dayAndTime(l, DateTime(2026, 12, 30, 14, 5))),
        ),
        findsOneWidget,
      );
      await tap(tester, button(l.allergyContinue));
      expect(status(tester), marked());
      expect(words(tester, substance), 'Egg');
      expect(inForm(find.widgetWithText(InputChip, 'Urticaria')), findsOne);
      expect(words(tester, reaction), 'itchy ey');
      expect(words(tester, when), 'as a child');
      expect(picked(tester, l.allergySeverityName('moderate')), isTrue);
      expect(picked(tester, l.allergyWhoName('patient')), isTrue);
      expect(picked(tester, l.allergySureName('confirmed')), isTrue);
      expect((await record(tester)).active, isEmpty);

      await type(tester, substance, 'Eggs');
      expect(status(tester), '');
    });

    testWidgets('typing is kept once it pauses, with no lock', (tester) async {
      await open(tester);
      await add(tester);
      await type(tester, substance, 'Egg');
      expect(keep().json, isNull);
      await tester.pump(const Duration(milliseconds: 800));
      expect(keep().json, contains('"Egg"'));
      // Put back as it was: nothing to keep.
      await type(tester, substance, '');
      await tester.pump(const Duration(milliseconds: 800));
      expect(keep().json, isNull);
    });

    testWidgets('one that could not be kept is tried again as the chart '
        'closes', (tester) async {
      await open(tester);
      await add(tester);
      keep().fails = true;
      await type(tester, substance, 'Egg');
      await tester.pump(const Duration(milliseconds: 800));
      await tester.pump();
      expect(keep().writes, 1);
      keep().fails = false;
      await tester.pumpWidget(const SizedBox());
      await load(tester);
      expect(keep().json, contains('"Egg"'));
    });

    testWidgets('a save, and Discard, leave nothing kept', (tester) async {
      await open(tester);
      await add(tester);
      await type(tester, substance, 'Egg');
      await tester.pump(const Duration(milliseconds: 800));
      expect(keep().json, isNotNull);
      await tap(tester, button(l.allergySave));
      await load(tester, 20);
      expect((await record(tester)).active, hasLength(1));
      expect(keep().json, isNull);

      await add(tester);
      await type(tester, substance, 'Milk');
      await tester.pump(const Duration(milliseconds: 800));
      expect(keep().json, isNotNull);
      await tap(tester, button(l.cancel));
      await tap(tester, button(l.allergyDiscard));
      expect(keep().json, isNull);
      await tester.pumpWidget(const SizedBox());
      await load(tester);
      expect(keep().json, isNull);
    });

    testWidgets('a change brought back is still refused when somebody else '
        'changed the allergy since', (tester) async {
      await open(tester, seed: [_penicillin]);
      await change(tester, 'Penicillin');
      await type(tester, when, '2012');
      await lockAndReturn(
        tester,
        seed: [
          _penicillin,
        ],
      );
      await tester.runAsync(
        () => store.update(
          _allergy('a1', 'Penicillin', reactions: [_reaction('Hives', 'mild')]),
        ),
      );
      await load(tester);
      await tap(tester, button(l.allergyContinue));
      expect(words(tester, when), '2012');
      await tap(tester, button(l.allergySave));
      await load(tester, 20);
      expect(status(tester), l.allergyFormChanged);
    });

    testWidgets('words for when are counted from the day they were typed', (
      tester,
    ) async {
      var now = DateTime(2026, 12, 30, 23);
      final d = AllergyDraft(clock: () => now)..substance.text = 'Egg';
      d.when.text = 'yesterday';
      final json = d.toJson();
      d.dispose();
      now = DateTime(2027, 1, 4);
      final back = AllergyDraft.restored(json, now, l, clock: () => now)!;
      addTearDown(back.dispose);
      final counted = l.allergyWhenEntered(
        'yesterday',
        clinicalDay(l).format(DateTime(2026, 12, 30)),
      );
      // Seen in the box, so words added to it are not a guess.
      expect(back.when.text, counted);
      expect(back.entry(l, now).when, counted);
      back.when.text = '$counted ';
      expect(back.entry(l, now).when, counted);

      // The same day: nothing beside it, and a space changes nothing.
      now = DateTime(2026, 12, 30, 23, 30);
      final soon = AllergyDraft.restored(json, now, l, clock: () => now)!;
      addTearDown(soon.dispose);
      expect(soon.when.text, 'yesterday');
      now = DateTime(2026, 12, 31, 0, 30);
      soon.when.text = 'yesterday ';
      expect(soon.entry(l, now).when, counted);
    });

    testWidgets('a recorded when left alone comes back as recorded', (
      tester,
    ) async {
      final d = AllergyDraft(held: _penicillin)..severity = 'severe';
      final json = d.toJson();
      d.dispose();
      final now = DateTime(2027, 2);
      final back = AllergyDraft.restored(json, now, l, clock: () => now)!;
      addTearDown(back.dispose);
      expect(back.when.text, '2010');
      expect(back.dirty, isTrue);
    });

    testWidgets('one brought back and not touched lets the chart be left, '
        'and stays kept', (tester) async {
      await open(tester);
      await add(tester);
      await type(tester, substance, 'Egg');
      await lockAndReturn(tester);
      PopScope<dynamic> scope() => tester.widget(
        find
            .descendant(
              of: find.byType(ChartScreen),
              matching: find.bySubtype<PopScope<dynamic>>(),
            )
            .first,
      );
      expect(scope().canPop, isTrue);
      await tap(tester, button(l.allergyContinue));
      expect(scope().canPop, isTrue);
      await type(tester, substance, 'Eggs');
      expect(scope().canPop, isFalse);
      expect(keep().json, contains('"Egg"'));
    });

    testWidgets('leaving the screen keeps it at once, before the lock', (
      tester,
    ) async {
      addTearDown(
        () => tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        ),
      );
      await open(tester);
      await add(tester);
      await type(tester, substance, 'Egg');
      expect(keep().json, isNull);
      tester.binding.handleAppLifecycleStateChanged(
        AppLifecycleState.inactive,
      );
      await tester.pump();
      expect(keep().json, contains('"Egg"'));
    });

    testWidgets('the store keeps it, and lets it go once saved', (
      tester,
    ) async {
      held = null;
      await open(tester);
      await add(tester);
      await type(tester, substance, 'Egg');
      await tester.pump(const Duration(milliseconds: 800));
      await load(tester);
      Future<({Map<String, dynamic> json, DateTime typedAt})?> kept() async =>
          (await tester.runAsync(
            () async => [
              await store.readUnsaved(
                patientId: _pid,
                kind: 'allergy',
                resourceType: 'AllergyIntolerance',
              ),
            ],
          ))!.single;
      expect((await kept())?.json['substance'], 'Egg');
      expect((await record(tester)).active, isEmpty);

      // The chart closes and opens on the same store.
      await tester.pumpWidget(const SizedBox());
      await load(tester);
      await open(tester, on: store);
      await tap(tester, button(l.allergyContinue));
      expect(words(tester, substance), 'Egg');
      await tap(tester, button(l.allergySave));
      await load(tester, 20);
      expect((await record(tester)).active, hasLength(1));
      expect(await kept(), isNull);
    });

    testWidgets('a form asked for before the kept one is read waits for it, '
        'and asks before dropping it', (tester) async {
      final old = AllergyDraft()..substance.text = 'Egg';
      keep().json = old.toJson();
      old.dispose();
      final desk = AllergyDesk(keep: keep());
      addTearDown(desk.dispose);
      final back = desk.restore(() => l);
      desk.open(_penicillin);
      expect(desk.draft, isNull);
      await back;
      expect(desk.draft!.substance.text, 'Egg');
      expect(desk.shown, isTrue);
      expect(desk.draft!.asking, isTrue);
      expect(keep().json, contains('"Egg"'));
    });

    testWidgets('a form asked for meanwhile opens when none is kept, or none '
        'can be read', (tester) async {
      for (final fails in [false, true]) {
        final desk = AllergyDesk(keep: keep()..failsRead = fails);
        addTearDown(desk.dispose);
        final back = desk.restore(() => l);
        desk.open(_penicillin);
        await back;
        expect(desk.draft!.heldId, 'a1');
        expect(desk.shown, isTrue);
      }
    });

    testWidgets('a saved allergy forgets its form with the save, even when '
        'the store closes right after', (tester) async {
      held = null;
      final s = (await tester.runAsync(() async {
        final device = await memoryDevice();
        await device.create(buildPatient(id: _pid));
        return _ClosedAfter(device: device);
      }))!;
      await open(tester, on: s);
      await add(tester);
      // Saved before typing has paused.
      await type(tester, substance, 'Egg');
      await tap(tester, button(l.allergySave));
      await load(tester, 20);
      await tester.pump(const Duration(seconds: 1));
      await load(tester);
      expect((await record(tester)).active, hasLength(1));
      final kept = await tester.runAsync(
        () async => [
          await s.readUnsaved(
            patientId: _pid,
            kind: allergyFormKind,
            resourceType: 'AllergyIntolerance',
          ),
        ],
      );
      expect(kept!.single, isNull);
    });

    testWidgets('a refused save keeps the form', (tester) async {
      held = null;
      await open(tester, seed: [_penicillin]);
      await add(tester);
      await type(tester, substance, 'Penicillin');
      await tap(tester, button(l.allergySave));
      await load(tester, 20);
      await tester.pumpWidget(const SizedBox());
      await load(tester);
      await open(tester, on: store);
      await tap(tester, button(l.allergyContinue));
      expect(words(tester, substance), 'Penicillin');
    });

    testWidgets('one emptied just before the chart closes is not kept', (
      tester,
    ) async {
      final desk = AllergyDesk(keep: keep())..open();
      desk.draft!.substance.text = 'Egg';
      desk.keepNow();
      await tester.pump();
      expect(keep().json, isNotNull);
      desk.draft!.substance.text = '';
      desk.dispose();
      await tester.pump();
      expect(keep().json, isNull);
    });

    testWidgets('a write is handed to the store at once, not behind the one '
        'before it', (tester) async {
      final desk = AllergyDesk(keep: keep()..hangs = true)..open();
      addTearDown(desk.dispose);
      desk.draft!.substance.text = 'Peni';
      desk.keepNow();
      desk.draft!.substance.text = 'Penicillin';
      desk.keepNow();
      expect(keep().writes, 2);
    });

    testWidgets('a person who may not record allergies has nothing kept, and '
        'no refusal logged', (tester) async {
      held = null;
      final refusals = <AccessRefused>[];
      final s = (await tester.runAsync(
        () => memoryStore(
          seed: [buildPatient(id: _pid)],
          access: Access.of({ScarabRole.registration}),
          refusals: refusals,
        ),
      ))!;
      final box = ProviderContainer(
        overrides: [fhirStoreProvider.overrideWithValue(s)],
      );
      addTearDown(box.dispose);
      expect(box.read(allergyKeepProvider(_pid)), isNull);
      expect(refusals, isEmpty);
    });

    testWidgets('a change brought back is saved when nobody else changed it', (
      tester,
    ) async {
      await open(tester, seed: [_penicillin]);
      await change(tester, 'Penicillin');
      await type(tester, when, '2012');
      await tester.pumpWidget(const SizedBox());
      await load(tester);
      await open(tester, on: store);
      await tap(tester, button(l.allergyContinue));
      await tap(tester, button(l.allergySave));
      await load(tester, 20);
      final now = (await record(tester)).active.single;
      expect(allergyWhen(now), '2012');
      expect(keep().json, isNull);
    });

    testWidgets('a save keeps the form first, and nothing while it runs', (
      tester,
    ) async {
      await open(tester);
      await add(tester);
      await type(tester, substance, 'Egg');
      await tester.ensureVisible(button(l.allergySave));
      await tester.pump();
      expect(keep().writes, 0);
      await tester.tap(button(l.allergySave));
      await tester.pump();
      expect(keep().writes, 1);
      await load(tester, 20);
      expect((await record(tester)).active, hasLength(1));

      final desk = AllergyDesk(keep: keep())..open();
      addTearDown(desk.dispose);
      desk.draft!
        ..set(() => desk.draft!.busy = true)
        ..substance.text = 'Milk';
      await tester.pump(const Duration(seconds: 1));
      expect(keep().writes, 1);
    });

    testWidgets('the store lets a discarded form go', (tester) async {
      held = null;
      await open(tester);
      await add(tester);
      await type(tester, substance, 'Egg');
      await tester.pump(const Duration(milliseconds: 800));
      await load(tester);
      Future<Object?> kept() async => (await tester.runAsync(
        () async => [
          await store.readUnsaved(
            patientId: _pid,
            kind: allergyFormKind,
            resourceType: 'AllergyIntolerance',
          ),
        ],
      ))!.single;
      expect(await kept(), isNotNull);
      await tap(tester, button(l.cancel));
      await tap(tester, button(l.allergyDiscard));
      expect(await kept(), isNull);
    });

    testWidgets('one recorded as the chart closed is not kept', (
      tester,
    ) async {
      final desk = AllergyDesk(keep: keep())..open();
      final d = desk.draft!..substance.text = 'Egg';
      desk.dispose();
      await tester.pump();
      expect(keep().json, contains('"Egg"'));
      desk.recorded(d);
      await tester.pump();
      expect(keep().json, isNull);
    });

    testWidgets('what cannot be read is passed over', (tester) async {
      keep().json = '{"held": 3';
      await open(tester);
      expect(find.text(l.allergyHeld), findsNothing);
      await add(tester);
      expect(form, findsOneWidget);
      expect(status(tester), '');
    });
  });

  group('found by the review of 2026-12-31', () {
    // The first three closed the keyboard as it opened: the form's height
    // crossed the line between its two layouts.
    for (final (width, height, keys, scale) in [
      (360.0, 700.0, 280.0, 1.0),
      (390.0, 700.0, 300.0, 1.0),
      (360.0, 915.0, 320.0, 1.3),
      (360.0, 640.0, 280.0, 1.0),
      (412.0, 915.0, 320.0, 1.0),
    ]) {
      testWidgets('the keyboard stays up at $width by $height, $scale times '
          'the text', (tester) async {
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await open(tester, width: width, height: height);
        await add(tester);
        await tester.pump(const Duration(seconds: 1));
        await tester.showKeyboard(substance);
        // It slides up, a step at a time.
        for (var up = 0.0; up <= keys; up += keys / 10) {
          tester.view.viewInsets = FakeViewPadding(bottom: up * 2);
          await tester.pump(const Duration(milliseconds: 16));
        }
        addTearDown(tester.view.resetViewInsets);
        await tester.pump();
        expect(tester.testTextInput.isVisible, isTrue);
        tester.testTextInput.enterText('Egg');
        await tester.pump();
        expect(tester.widget<TextField>(substance).controller!.text, 'Egg');
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('picking a suggestion keeps the reactions typed before it', (
      tester,
    ) async {
      await open(tester);
      await add(tester);
      await type(tester, reaction, 'swollen lips, erupt');
      await load(tester, 3);
      await tester.tap(find.text('Bullous eruption'));
      await load(tester, 3);
      for (final r in ['swollen lips', 'Bullous eruption']) {
        expect(inForm(find.widgetWithText(InputChip, r)), findsOneWidget);
      }
      expect(inForm(find.byType(InputChip)), findsNWidgets(2));
    });

    testWidgets('a suggestion moved to with the arrows is picked by Enter', (
      tester,
    ) async {
      await open(tester);
      await add(tester);
      await type(tester, reaction, 'erupt');
      await load(tester, 3);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await load(tester, 3);
      expect(inForm(find.widgetWithText(InputChip, 'erupt')), findsNothing);
      final name = tester
          .widget<Text>(
            find.descendant(
              of: inForm(find.byType(InputChip)),
              matching: find.byType(Text),
            ),
          )
          .data;
      expect(allergyReactionCodes, contains(name));
    });

    testWidgets('an entry with no substance recorded can be given one', (
      tester,
    ) async {
      await open(
        tester,
        seed: [_allergy('a1', 'x').copyWith(code: null)],
      );
      await tap(
        tester,
        find.bySemanticsLabel(l.allergyChangeFor(l.allergySubstanceNone)),
      );
      expect(tester.widget<TextField>(substance).readOnly, isFalse);
      await type(tester, substance, 'Egg');
      await tap(tester, button(l.allergySave));
      expect(allergySubstance((await record(tester)).active.single), 'Egg');
    });

    testWidgets('two signs worded alike with different codes: no Change', (
      tester,
    ) async {
      CodeableConcept rash(String code) => CodeableConcept(
        text: FhirString('Rash'),
        coding: [
          Coding(
            system: FhirUri('http://snomed.info/sct'),
            code: FhirCode(code),
          ),
        ],
      );
      await open(
        tester,
        seed: [
          _allergy(
            'a1',
            'Penicillin',
            reactions: [
              AllergyIntoleranceReaction(
                manifestation: [rash('271807003'), rash('271759003')],
              ),
            ],
          ),
        ],
      );
      expect(
        find.bySemanticsLabel(l.allergyChangeFor('Penicillin')),
        findsNothing,
      );
    });

    testWidgets('years in Arabic digits are years', (tester) async {
      final draft = AllergyDraft();
      addTearDown(draft.dispose);
      final now = DateTime(2026, 12, 31);
      draft.when.text = '٢٠١٩';
      expect(draft.entry(l, now).when, '2019');
      draft.when.text = 'صيف ٢٠١٩';
      expect(draft.entry(l, now).when, 'صيف ٢٠١٩');
    });

    testWidgets('Back with the menu open closes the menu only', (
      tester,
    ) async {
      await open(tester, width: 360, height: 740);
      await add(tester);
      await type(tester, substance, 'Egg');
      await tap(tester, find.text(l.chartMenu));
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(Drawer), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      expect(find.byType(Drawer), findsNothing);
      expect(form, findsOneWidget);
      expect(status(tester), '');
    });

    testWidgets('a change leaves who said it, and the words for when, as '
        'recorded', (tester) async {
      await open(
        tester,
        seed: [
          _penicillin.copyWith(
            onsetX: FhirString('as a child'),
            asserter: Reference(
              reference: FhirString('Patient/$_pid'),
              display: FhirString('the patient, by phone'),
            ),
          ),
        ],
      );
      await change(tester, 'Penicillin');
      expect(picked(tester, l.allergyWhoName('patient')), isTrue);
      await tap(tester, chip(l.allergySeverityName('severe')));
      await tap(tester, button(l.allergySave));
      final a = (await record(tester)).active.single;
      expect(a.reaction?.single.severity?.valueString, 'severe');
      expect(allergyWhen(a), 'as a child');
      expect(a.asserter?.display?.valueString, 'the patient, by phone');
    });
  });

  group('found by the second review of 2026-12-31', () {
    String text(WidgetTester tester, Finder f) =>
        tester.widget<TextField>(f).controller!.text;

    Future<void> pick(WidgetTester tester, String typed, String name) async {
      await type(tester, reaction, typed);
      await load(tester, 3);
      await tester.tap(find.text(name));
      await load(tester, 3);
    }

    testWidgets('after a pick the old suggestions do not come back over the '
        'empty box', (tester) async {
      await open(tester, width: 360, height: 740);
      await add(tester);
      await pick(tester, 'swollen lips, erupt', 'Bullous eruption');
      await tap(
        tester,
        find.byTooltip(l.allergyReactionRemove('swollen lips')),
      );
      await tap(tester, when);
      await tap(tester, reaction);
      expect(text(tester, reaction), isEmpty);
      expect(find.text('Papular eruption'), findsNothing);
      expect(inForm(find.byType(InputChip)), findsOneWidget);
      // And the same one can be picked again once removed.
      await tap(
        tester,
        find.byTooltip(l.allergyReactionRemove('Bullous eruption')),
      );
      await pick(tester, 'erupt', 'Bullous eruption');
      expect(inForm(find.byType(InputChip)), findsOneWidget);
    });

    testWidgets('signs whose reaction says more than the form shows stay; '
        'others can be added', (tester) async {
      await open(
        tester,
        seed: [
          _allergy(
            'a1',
            'Penicillin',
            reactions: [
              _reaction('Rash', 'mild').copyWith(
                description: FhirString('red rash on both arms'),
              ),
            ],
          ),
        ],
      );
      await change(tester, 'Penicillin');
      expect(find.byTooltip(l.allergyReactionRemove('Rash')), findsNothing);
      expect(find.text(l.allergyReactionsStay), findsOneWidget);
      await type(tester, reaction, 'Vomiting');
      await tap(tester, button(l.allergySave));
      final r = (await record(tester)).active.single.reaction!.single;
      expect(r.manifestation.map(reactionWords), ['Rash', 'Vomiting']);
      expect(r.description?.valueString, 'red rash on both arms');
    });

    testWidgets('one of two entries with the same name can be changed', (
      tester,
    ) async {
      await open(
        tester,
        seed: [_penicillin, _allergy('a2', 'penicillin')],
      );
      await change(tester, 'Penicillin');
      await tap(tester, chip(l.allergySureName('confirmed')));
      await tap(tester, button(l.allergySave));
      expect(form, findsNothing);
      final a = (await record(tester)).active.singleWhere(
        (a) => a.id?.valueString == 'a1',
      );
      expect(
        a.verificationStatus?.coding?.single.code?.valueString,
        'confirmed',
      );
    });

    testWidgets('turning the phone keeps the box being typed in', (
      tester,
    ) async {
      await open(tester, width: 400, height: 800);
      await add(tester);
      await type(tester, substance, 'Egg');
      await tester.showKeyboard(reaction);
      tester.testTextInput.enterText('swollen');
      await tester.pump();
      tester.view.physicalSize = const Size(800, 400) * 2;
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(tester.testTextInput.isVisible, isTrue);
      tester.testTextInput.enterText('swollen lips');
      await tester.pump();
      expect(text(tester, reaction), 'swollen lips');
      expect(text(tester, substance), 'Egg');
    });

    testWidgets('words for when in Arabic digits stay as recorded', (
      tester,
    ) async {
      await open(
        tester,
        seed: [_penicillin.copyWith(onsetX: FhirString('٢٠١٩'))],
      );
      await change(tester, 'Penicillin');
      await tap(tester, chip(l.allergySeverityName('severe')));
      await tap(tester, button(l.allergySave));
      final a = (await record(tester)).active.single;
      expect(a.reaction?.single.severity?.valueString, 'severe');
      expect(a.onsetX, isA<FhirString>());
      expect(allergyWhen(a), '٢٠١٩');
    });

    testWidgets('Change pressed again on a form with nothing typed shows the '
        'entry as it is now', (tester) async {
      await open(tester, seed: [_penicillin]);
      await change(tester, 'Penicillin');
      await tester.runAsync(() async {
        final now = await readAllergyRecord(store, _pid);
        await store.writeTogether(
          update: [
            now.active.single.copyWith(
              onsetX: FhirDateTime.fromString('1999'),
            ),
          ],
          create: [],
        );
      });
      await load(tester, 20);
      await change(tester, 'Penicillin');
      expect(text(tester, when), '1999');
      await tap(tester, chip(l.allergySeverityName('severe')));
      await tap(tester, button(l.allergySave));
      expect(form, findsNothing);
      // With something typed, it is kept.
      await change(tester, 'Penicillin');
      await type(tester, when, '2001');
      await change(tester, 'Penicillin');
      expect(text(tester, when), '2001');
      expect(status(tester), isEmpty);
    });

    testWidgets('a suggestion moved to with Page Down is picked by Enter', (
      tester,
    ) async {
      await open(tester);
      await add(tester);
      await type(tester, reaction, 'erupt');
      await load(tester, 3);
      await tester.sendKeyEvent(LogicalKeyboardKey.pageDown);
      await tester.pump();
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await load(tester, 3);
      expect(inForm(find.widgetWithText(InputChip, 'erupt')), findsNothing);
      expect(inForm(find.byType(InputChip)), findsOneWidget);
    });

    testWidgets('what was saved is not said while the next is typed', (
      tester,
    ) async {
      await open(tester);
      await add(tester);
      await type(tester, substance, 'Egg');
      await tap(tester, button(l.allergySaveAgain));
      expect(status(tester), l.allergyMsgSaved('Egg'));
      await tap(tester, button(l.allergySave));
      expect(status(tester), isEmpty);
      await type(tester, substance, 'Fish');
      await tap(tester, button(l.allergySaveAgain));
      expect(status(tester), l.allergyMsgSaved('Fish'));
      await type(tester, substance, 'Milk');
      expect(status(tester), isEmpty);
    });

    testWidgets('each box tells a screen reader its name, empty or filled', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await open(tester, seed: [_penicillin]);
      await change(tester, 'Penicillin');
      Finder box(Finder f) =>
          find.descendant(of: f, matching: find.byType(EditableText));
      expect(
        tester.getSemantics(box(when)),
        isSemantics(label: l.allergyFactWhen, value: '2010'),
      );
      expect(
        tester.getSemantics(box(reaction)).label,
        startsWith(l.allergyReactionsLabel),
      );
      handle.dispose();
    });

    testWidgets('a reaction typed again keeps the severity; none is saved '
        'without a reaction', (tester) async {
      await open(tester);
      await add(tester);
      final severe = l.allergySeverityName('severe');
      await type(tester, substance, 'Egg');
      await type(tester, reaction, 'cogh');
      await tap(tester, chip(severe));
      await type(tester, reaction, '');
      expect(picked(tester, severe), isFalse);
      await type(tester, reaction, 'cough');
      expect(picked(tester, severe), isTrue);
      await type(tester, reaction, '');
      await tap(tester, button(l.allergySave));
      expect((await record(tester)).active.single.reaction, isNull);
    });
  });

  for (final (width, height, scale, locale) in [
    (360.0, 640.0, 1.0, 'en'),
    (360.0, 640.0, 2.0, 'en'),
    (360.0, 640.0, 2.0, 'fr'),
    (360.0, 640.0, 2.0, 'ar'),
    (820.0, 1180.0, 2.0, 'fr'),
    (1100.0, 700.0, 2.0, 'es'),
  ]) {
    testWidgets('at $width by $height, $scale times the text, in $locale, '
        'nothing runs out of its box and Save can be reached', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final w = lookupAppLocalizations(Locale(locale));
      await open(
        tester,
        seed: [_penicillin],
        width: width,
        height: height,
        locale: Locale(locale),
      );
      await tap(tester, button(w.allergyAdd));
      // The chart's own Write note button shrinks away as the form opens.
      await tester.pump(const Duration(seconds: 1));
      expect(tester.takeException(), isNull);
      await type(tester, substance, 'Egg');
      await type(tester, reaction, 'cough,');
      await tester.ensureVisible(button(w.allergySave));
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(button(w.allergySave).hitTestable(), findsOneWidget);
      await tap(tester, button(w.cancel));
      expect(tester.takeException(), isNull);
      await tester.ensureVisible(button(w.allergyKeepEditing));
      expect(button(w.allergyKeepEditing).hitTestable(), findsOneWidget);
    });
  }

  // The page inside the chart is a route with a barrier, which hides from
  // a screen reader what was painted before it (BlockSemantics): it must
  // hide nothing of the chart around it.
  for (final (name, width, height) in [
    ('phone', 390.0, 844.0),
    ('tablet', 820.0, 1180.0),
    ('laptop', 1440.0, 900.0),
  ]) {
    testWidgets('a screen reader reaches the banner, the menu and the strip '
        'on a $name', (tester) async {
      final handle = tester.ensureSemantics();
      await open(tester, seed: [_penicillin], width: width, height: height);
      void reaches(Pattern words) => expect(
        find.semantics.byLabel(words),
        findsAtLeast(1),
        reason: '$words',
      );
      void around() {
        reaches(RegExp('Doe, Jane'));
        reaches(RegExp(r'Allergies \(1\)'));
        expect(
          find.semantics.byPredicate(
            (node) => node.tooltip == l.chartBack || node.label == l.chartBack,
          ),
          findsAtLeast(1),
        );
        reaches(name == 'phone' ? l.chartMenu : l.menuOverview);
      }

      around();
      await add(tester);
      around();
      await type(tester, substance, 'Egg');
      await tap(tester, inForm(find.text(l.writeNote)));
      around();
      reaches(l.allergyHeld);
      reaches(l.allergyContinue);
      handle.dispose();
    });
  }
}
