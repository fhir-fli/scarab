import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:fhir_r4/fhir_r4.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scarab/core/fhir/fhir_store.dart';
import 'package:scarab/core/fhir/patient_facts.dart';
import 'package:scarab/core/fhir/patient_list_service.dart';
import 'package:scarab/core/fhir/registration.dart';
import 'package:scarab/core/security/access.dart';
import 'package:scarab/core/security/roles.dart';
import 'package:scarab/core/security/session.dart';
import 'package:scarab/features/patient_list_hub/screens/patient_list_hub_screen.dart';
import 'package:scarab/features/patient_list_hub/screens/register_screen.dart';
import 'package:scarab/l10n/l10n.dart';
import 'package:scarab/shared/providers/patient_list_providers.dart';
import 'package:scarab/shared/providers/store_provider.dart';

import '../../../helpers/helpers.dart';

/// Registering a patient (patients-v15 formPage, save, dup, commit)
/// against the ten fake patients of patients-v15.
final _today = DateTime(2026, 11, 22);
final AppLocalizations _en = lookupAppLocalizations(const Locale('en'));

List<Resource> _demo() {
  final b = Bundle.fromJson(
    jsonDecode(File('assets/demo_patients.json').readAsStringSync())
        as Map<String, dynamic>,
  );
  return [for (final e in b.entry!) e.resource!];
}

/// The store the screen gets, and one that reads everything, for the
/// test's own checks.
typedef _Stores = ({FhirStore screen, FhirStore all});

Future<_Stores> _pump(
  WidgetTester tester, {
  Set<ScarabRole> roles = const {ScarabRole.clinician},
  Access? access,
  Size size = const Size(390, 844),
  List<Resource> more = const [],
  bool idHeldOnce = false,
}) async {
  late FhirStore store;
  late FhirStore all;
  await tester.runAsync(() async {
    final device = await memoryDevice();
    for (final r in [..._demo(), ...more]) {
      await device.create(r);
    }
    store = idHeldOnce
        ? _IdHeldOnce(device: device)
        : await memoryStore(
            device: device,
            access: access ?? Access.of(roles),
          );
    all = await memoryStore(device: device);
  });
  tester.view
    ..physicalSize = size
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        fhirStoreProvider.overrideWithValue(store),
        patientListServiceProvider.overrideWithValue(
          PatientListService(store: store),
        ),
        currentPractitionerIdProvider.overrideWithValue('pr1'),
        chartLogProvider.overrideWithValue(RecordingChartLog()),
        clockProvider.overrideWithValue(() => _today),
        opensChartsProvider.overrideWithValue(
          roles.contains(ScarabRole.clinician),
        ),
        signedInNameProvider.overrideWithValue('Achieng Rose'),
        navigationLogProvider.overrideWithValue(NavigationLog()),
      ],
      child: MaterialApp(
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: const PatientListHubScreen(),
      ),
    ),
  );
  await _settle(tester);
  return (screen: store, all: all);
}

/// Says once that an id is held, as when a new random id is already used.
class _IdHeldOnce extends FhirStore {
  _IdHeldOnce({required super.device})
    : super(
        personId: testPersonId,
        access: clinicianAccess,
        onRefused: (_) {},
      );

  final asked = <String>[];

  /// The first answer waits for this.
  Future<void> until = Future.value();

  @override
  Future<bool> createAll(List<Resource> records) async {
    asked.add(records.first.id!.valueString!);
    if (asked.length == 1) await until;
    return asked.length > 1 && await super.createAll(records);
  }
}

Future<void> _settle(WidgetTester tester) => settleStore(tester);

/// The register form's own list (the Patients list is under it).
final Finder _form = find
    .descendant(
      of: find.byType(RegisterScreen),
      matching: find.byType(Scrollable),
    )
    .first;

Future<void> _tap(WidgetTester tester, Finder f) async {
  await tester.ensureVisible(f);
  await tester.pumpAndSettle();
  await tester.tap(f);
  await _settle(tester);
}

Future<void> _enter(WidgetTester tester, String label, String text) async {
  final f = find.widgetWithText(TextField, label);
  // The form is a lazy list: build what is below first.
  if (f.evaluate().isEmpty) {
    await tester.scrollUntilVisible(
      f,
      200,
      scrollable: _form,
    );
  }
  await tester.ensureVisible(f);
  await tester.enterText(f, text);
  await tester.pump();
}

/// Opens a rarely used field from its "Add ..." button (Google Contacts,
/// Samsung Contacts; UI-EVIDENCE §14).
Future<void> _add(WidgetTester tester, String button) async {
  final f = find.text(button);
  if (f.evaluate().isEmpty) {
    await tester.scrollUntilVisible(f, 200, scrollable: _form);
  }
  await _tap(tester, f);
}

Future<void> _search(WidgetTester tester, String q) async {
  await tester.enterText(find.byType(TextField).first, q);
  await _settle(tester);
}

Future<List<T>> _all<T extends Resource>(
  WidgetTester tester,
  FhirStore store,
  String type,
) async {
  late List<T> out;
  await tester.runAsync(() async {
    out = (await store.search(resourceType: type)).whereType<T>().toList();
  });
  return out;
}

Future<void> _fillAdult(WidgetTester tester) async {
  await _enter(tester, _en.rgDay, '4');
  await _enter(tester, _en.rgMonth, '5');
  await _enter(tester, _en.rgYear, '1990');
  await _tap(tester, find.text(_en.rgFemale));
}

void main() {
  testWidgets('New patient: Save with nothing says what to do, in the '
      'order of the form', (tester) async {
    await _pump(tester);
    await _tap(tester, find.text(_en.ptNewPatient));
    expect(find.byType(RegisterScreen), findsOneWidget);
    await _tap(tester, find.text(_en.rgSave));
    expect(find.text(_en.rgErrName), findsOneWidget);
    expect(find.text(_en.rgErrDobMissing), findsOneWidget);
    expect(find.text(_en.rgErrSex), findsOneWidget);
    // The first wrong answer has the cursor.
    final given = tester.widget<TextField>(
      find.widgetWithText(TextField, _en.rgGiven),
    );
    expect(given.focusNode!.hasFocus, isTrue);
    // A choice answers its own error.
    await _tap(tester, find.text(_en.rgNotKnown));
    expect(find.text(_en.rgErrSex), findsNothing);
    expect(find.text(_en.rgErrName, skipOffstage: false), findsOneWidget);
  });

  testWidgets('Save when the new id is already held saves under another, '
      'once', (tester) async {
    final stores = await _pump(tester, idHeldOnce: true);
    await _search(tester, 'rose dorvil');
    await _tap(tester, find.text(_en.ptRegisterQuery('rose dorvil')));
    await _fillAdult(tester);
    await _tap(tester, find.text(_en.rgNo));
    await _tap(tester, find.text(_en.rgSave));
    expect(find.byType(RegisterScreen), findsNothing);
    final asked = (stores.screen as _IdHeldOnce).asked;
    expect(asked, hasLength(2));
    expect(asked.first, isNot(asked.last));
    final roses = [
      for (final p in await _all<Patient>(tester, stores.all, 'Patient'))
        if (PatientFacts.of(p).name == 'Rose Dorvil') p.id?.valueString,
    ];
    expect(roses, [asked.last]);
  });

  testWidgets('the form gone before the store says the id is held: no '
      'second try, no error', (tester) async {
    final stores = await _pump(tester, idHeldOnce: true);
    final screen = stores.screen as _IdHeldOnce;
    final held = Completer<void>();
    screen.until = held.future;
    await _search(tester, 'rose dorvil');
    await _tap(tester, find.text(_en.ptRegisterQuery('rose dorvil')));
    await _fillAdult(tester);
    await _tap(tester, find.text(_en.rgNo));
    await _tap(tester, find.text(_en.rgSave));
    await tester.pumpWidget(const SizedBox());
    held.complete();
    await _settle(tester);
    expect(tester.takeException(), isNull);
    expect(screen.asked, hasLength(1));
  });

  testWidgets('a search that finds no one offers to register what was '
      'typed; saving opens the new patient with their number', (
    tester,
  ) async {
    final store = (await _pump(tester)).all;
    await _search(tester, 'rose dorvil');
    await _tap(tester, find.text(_en.ptRegisterQuery('rose dorvil')));
    expect(
      tester
          .widget<TextField>(find.widgetWithText(TextField, _en.rgGiven))
          .controller!
          .text,
      'Rose',
    );
    expect(
      tester
          .widget<TextField>(
            find.widgetWithText(TextField, _en.rgOptionalLabel(_en.rgFamily)),
          )
          .controller!
          .text,
      'Dorvil',
    );
    await _fillAdult(tester);
    expect(find.text(_en.rgAgeIs('36 years')), findsOneWidget);
    // A clinician registering is asked; a woman of 36 is asked.
    await _tap(tester, find.text(_en.rgYes));
    await _add(tester, _en.rgAddLives);
    await _enter(tester, _en.rgOptionalLabel(_en.rgLives), 'Petion-Ville');
    await _tap(tester, find.text(_en.rgSave));

    expect(find.byType(RegisterScreen), findsNothing);
    final rose = (await _all<Patient>(
      tester,
      store,
      'Patient',
    )).singleWhere((p) => PatientFacts.of(p).name == 'Rose Dorvil');
    final facts = PatientFacts.of(rose);
    expect(facts.number, matches(RegExp(r'^00-\d{3}-\d{4}-[0-9A-HJ-NP-Z]$')));
    expect(facts.lives, 'Petion-Ville');
    expect(
      find.text(_en.rgRegistered('Rose Dorvil', facts.number!)),
      findsOneWidget,
    );
    // Her row says to tell her the number.
    expect(
      find.textContaining(
        'Tell the patient their number, ${facts.number}',
        findRichText: true,
      ),
      findsOneWidget,
    );
    // The search is cleared and her row is open.
    expect(find.text(_en.ptOnPhone(11), skipOffstage: false), findsOneWidget);
    expect(find.text(_en.ptAddToList), findsOneWidget);
    final pregnancy = (await _all<Observation>(
      tester,
      store,
      'Observation',
    )).single;
    expect(pregnancy.subject!.reference!.valueString, 'Patient/${rose.id}');
    expect(pregnancy.code.coding!.single.code!.valueString, '82810-3');
  });

  for (final (label, size) in [
    ('phone', const Size(390, 844)),
    ('laptop', const Size(1280, 800)),
  ]) {
    testWidgets('$label: saved among 2,000 patients, the new '
        'patient is scrolled to and open', (tester) async {
      // Rows of one line and of two (a similar name is said under it).
      final more = [
        for (var i = 0; i < 2000; i++)
          Patient(
            id: 'many-$i'.toFhirId,
            name: [
              HumanName(
                family: [
                  'Pierre',
                  'Fortt',
                  'Akello',
                  'Joseph',
                ][i % 4].toFhirString,
                given: [
                  [
                    'Ana',
                    'Marie',
                    'Jean',
                    'Rose',
                    'Wisline',
                  ][(i ~/ 4) % 5].toFhirString,
                  if (i % 7 == 0) 'Esther'.toFhirString,
                ],
              ),
            ],
            gender: AdministrativeGender.female,
            birthDate: FhirDate.fromString('19${10 + i % 90}-03-04'),
          ),
      ];
      await _pump(tester, size: size, more: more);
      await _search(tester, 'kaya zamor');
      await _tap(tester, find.text(_en.ptRegisterQuery('kaya zamor')));
      await _fillAdult(tester);
      await _tap(tester, find.text(_en.rgYes));
      await _tap(tester, find.text(_en.rgSave));
      expect(find.byType(RegisterScreen), findsNothing);
      final add = find.text(_en.ptAddToList);
      expect(add, findsOneWidget);
      final screen = Offset.zero & size;
      expect(screen.contains(tester.getCenter(add)), isTrue);
      // Her row, drawn with her name, is on the screen too.
      final named = find.textContaining('Kaya Zamor', findRichText: true);
      expect(
        named.evaluate().any(
          (e) => screen.contains(tester.getCenter(find.byWidget(e.widget))),
        ),
        isTrue,
      );
    });
  }

  testWidgets('registration: a woman of 30 is not asked about pregnancy', (
    tester,
  ) async {
    final store = (await _pump(tester, roles: {ScarabRole.registration})).all;
    await _tap(tester, find.text(_en.ptNewPatient));
    await _enter(tester, _en.rgGiven, 'Ana');
    await _fillAdult(tester);
    expect(find.text(_en.rgPregnant), findsNothing);
    await _tap(tester, find.text(_en.rgSave));
    expect(await _all<Patient>(tester, store, 'Patient'), hasLength(11));
    expect(await _all<Observation>(tester, store, 'Observation'), isEmpty);
  });

  testWidgets('a save refused part way stores nothing, so Save again '
      'makes no second patient', (tester) async {
    // May register patients but not caregivers.
    final store = (await _pump(
      tester,
      access: Access(['user/Patient.crus', 'user/List.cruds']),
    )).all;
    await _tap(tester, find.text(_en.ptNewPatient));
    await _enter(tester, _en.rgGiven, 'Mia');
    await _enter(tester, _en.rgDay, '1');
    await _enter(tester, _en.rgMonth, '2');
    await _enter(tester, _en.rgYear, '2020');
    await _tap(tester, find.text(_en.rgFemale));
    await _enter(tester, _en.rgCaregiver, 'Lucie Toussaint');
    await _tap(tester, find.text(_en.rgSave));
    expect(find.byType(RegisterScreen), findsOneWidget);
    expect(await _all<Patient>(tester, store, 'Patient'), hasLength(10));
    await _tap(tester, find.text(_en.rgSave));
    expect(await _all<Patient>(tester, store, 'Patient'), hasLength(10));
  });

  testWidgets('Save brings the first wrong answer into view', (
    tester,
  ) async {
    await _pump(tester, size: const Size(360, 640));
    await _tap(tester, find.text(_en.ptNewPatient));
    await _add(tester, _en.rgAddPhone);
    await _enter(tester, _en.rgOptionalLabel(_en.rgPhone), '3712');
    await _tap(tester, find.text(_en.rgSave));
    expect(
      find.widgetWithText(TextField, _en.rgGiven).hitTestable(),
      findsOneWidget,
    );
  });

  testWidgets('Save brings a missing Sex into view', (tester) async {
    // Sex is a set of buttons, not a text field: focusing it alone does
    // not scroll. A child, so the caregiver and twin questions make the
    // form longer than the screen; a small phone (360 × 480).
    await _pump(tester, size: const Size(360, 480));
    await _tap(tester, find.text(_en.ptNewPatient));
    await _enter(tester, _en.rgGiven, 'Ana');
    await _enter(tester, _en.rgDay, '1');
    await _enter(tester, _en.rgMonth, '2');
    await _enter(tester, _en.rgYear, '2020');
    // Typing the year alone brings the caregiver question.
    await _enter(tester, _en.rgCaregiver, 'Lucie Toussaint');
    await _add(tester, _en.rgAddPhone);
    await _enter(tester, _en.rgOptionalLabel(_en.rgPhone), '3712');
    await _add(tester, _en.rgAddLives);
    await _enter(tester, _en.rgOptionalLabel(_en.rgLives), 'Camp 4');
    await tester.drag(_form, const Offset(0, -3000));
    await tester.pumpAndSettle();
    expect(find.text(_en.rgFemale).hitTestable(), findsNothing);
    await _tap(tester, find.text(_en.rgSave));
    expect(find.text(_en.rgErrSex).hitTestable(), findsOneWidget);
  });

  testWidgets('a wrong date marks Day, Month and Year and puts the cursor '
      'in Day', (tester) async {
    await _pump(tester);
    await _tap(tester, find.text(_en.ptNewPatient));
    await _enter(tester, _en.rgGiven, 'Ana');
    await _enter(tester, _en.rgDay, '30');
    await _enter(tester, _en.rgMonth, '2');
    await _enter(tester, _en.rgYear, '2001');
    await _tap(tester, find.text(_en.rgFemale));
    await _tap(tester, find.text(_en.rgSave));
    expect(find.text(_en.rgErrDobWrong), findsOneWidget);
    for (final label in [_en.rgDay, _en.rgMonth, _en.rgYear]) {
      final f = tester.widget<TextField>(find.widgetWithText(TextField, label));
      expect(f.decoration!.errorText, isNotNull, reason: label);
    }
    final day = tester.widget<TextField>(
      find.widgetWithText(TextField, _en.rgDay),
    );
    expect(day.focusNode!.hasFocus, isTrue);
  });

  testWidgets("registration: no pregnancy question; a child's caregiver "
      'is saved', (tester) async {
    final store = (await _pump(tester, roles: {ScarabRole.registration})).all;
    await _tap(tester, find.text(_en.ptNewPatient));
    await _enter(tester, _en.rgGiven, 'Mia');
    await _enter(tester, _en.rgDay, '1');
    await _enter(tester, _en.rgMonth, '2');
    await _enter(tester, _en.rgYear, '2020');
    await _tap(tester, find.text(_en.rgFemale));
    // Grey 2026-12-14: asked only when a clinician registers.
    expect(find.text(_en.rgPregnant), findsNothing);
    expect(find.text(_en.rgRecordPregnancy), findsNothing);
    await _enter(tester, _en.rgCaregiver, 'Lucie Toussaint');
    await _tap(tester, find.text(_en.rgTwinTwin));
    await _tap(tester, find.text(_en.rgSave));

    expect(find.byType(RegisterScreen), findsNothing);
    final mia = (await _all<Patient>(
      tester,
      store,
      'Patient',
    )).singleWhere((p) => PatientFacts.of(p).name == 'Mia');
    expect(PatientFacts.of(mia).twin, isTrue);
    final carers = await _all<RelatedPerson>(tester, store, 'RelatedPerson');
    expect(
      carers
          .where((c) => c.patient.reference?.valueString == 'Patient/${mia.id}')
          .single
          .name!
          .single
          .text!
          .valueString,
      'Lucie Toussaint',
    );
    expect(await _all<Observation>(tester, store, 'Observation'), isEmpty);
  });

  testWidgets('cannot give a name: two spelling-alphabet words; an age '
      'instead of a date', (tester) async {
    final store = (await _pump(tester)).all;
    await _tap(tester, find.text(_en.ptNewPatient));
    await _tap(tester, find.text(_en.rgNoName));
    expect(find.widgetWithText(TextField, _en.rgGiven), findsNothing);
    final note = tester
        .widgetList<Text>(find.byType(Text))
        .map((t) => t.data ?? '')
        .singleWhere((t) => t.startsWith('They will be registered as '));
    final temp = RegExp('as (.+), a temporary').firstMatch(note)!.group(1)!;
    expect(phoneticWords, containsAll(temp.split(' ')));
    await _enter(tester, _en.rgAge, '30');
    expect(find.text(_en.rgAgeIs('about 30 years')), findsOneWidget);
    await _tap(tester, find.text(_en.rgMale));
    await _tap(tester, find.text(_en.rgSave));

    final p = (await _all<Patient>(
      tester,
      store,
      'Patient',
    )).singleWhere((p) => PatientFacts.of(p).name == temp);
    final facts = PatientFacts.of(p);
    expect(facts.temporary, isTrue);
    expect(facts.ageOn(_today).toString(), 'about 30 years');
    expect(
      p.identifier!.any((i) => i.system?.valueString == aliasSystem),
      isTrue,
    );
  });

  testWidgets('a similar name: "Same person, open" saves nothing and '
      'opens them', (tester) async {
    final store = (await _pump(tester)).all;
    await _tap(tester, find.text(_en.ptNewPatient));
    await _enter(tester, _en.rgGiven, 'Marie');
    await _enter(tester, _en.rgOptionalLabel(_en.rgFamily), 'Jean Baptiste');
    await _enter(tester, _en.rgAge, '40');
    await _tap(tester, find.text(_en.rgFemale));
    await _tap(tester, find.text(_en.rgSave));

    expect(find.text(_en.rgDupTitle), findsOneWidget);
    expect(
      find.text(
        _en.rgRegistering('Marie Jean Baptiste', 'about 40 years · Female'),
      ),
      findsOneWidget,
    );
    await _tap(tester, find.text(_en.rgDupSame));
    expect(find.byType(RegisterScreen), findsNothing);
    expect(await _all<Patient>(tester, store, 'Patient'), hasLength(10));
    expect(find.text(_en.ptAddToList), findsOneWidget);
  });

  testWidgets('a similar name: "Different person, save" saves them', (
    tester,
  ) async {
    final store = (await _pump(tester)).all;
    await _tap(tester, find.text(_en.ptNewPatient));
    await _enter(tester, _en.rgGiven, 'Marie');
    await _enter(tester, _en.rgOptionalLabel(_en.rgFamily), 'Jean Baptiste');
    await _fillAdult(tester);
    await _tap(tester, find.text(_en.rgSave));
    await _tap(tester, find.text(_en.rgDupNew));
    expect(await _all<Patient>(tester, store, 'Patient'), hasLength(11));
  });

  testWidgets('a person whose roles cannot register is not offered it', (
    tester,
  ) async {
    // Protection: nothing on charts (access.dart).
    await _pump(tester, roles: {ScarabRole.protection});
    expect(find.text(_en.ptNewPatient), findsNothing);
    expect(find.byIcon(Icons.person_add_alt_1), findsNothing);
  });

  for (final (label, size) in [
    ('phone', const Size(390, 844)),
    ('laptop', const Size(1440, 900)),
  ]) {
    testWidgets('$label: the form fits, Save pinned under it, no wider '
        'than $formMaxWidth', (tester) async {
      await _pump(tester, size: size);
      await _tap(tester, find.byIcon(Icons.person_add_alt_1).first);
      await _tap(tester, find.text(_en.rgSave));
      expect(tester.takeException(), isNull);
      expect(
        tester.getSize(find.byType(SingleChildScrollView).last).width,
        lessThanOrEqualTo(formMaxWidth),
      );
      // Save is outside the scrolling form, so always on screen.
      expect(
        find.descendant(
          of: find.byType(SingleChildScrollView).last,
          matching: find.text(_en.rgSave),
        ),
        findsNothing,
      );
      expect(
        tester.getRect(find.text(_en.rgSave)).bottom,
        lessThanOrEqualTo(size.height),
      );
      expect(
        tester.getRect(find.text(_en.rgSave)).top,
        greaterThan(
          tester.getRect(find.byType(SingleChildScrollView).last).bottom - 1,
        ),
      );
    });
  }

  testWidgets('age or date of birth: both boxes until one is typed in, '
      'which hides the other (Simple)', (tester) async {
    // The test font draws every letter a full em wide, so "Month" needs
    // 80 here against about 48 in Roboto: 600 holds what a Pixel 7 holds.
    await _pump(tester, size: const Size(600, 914));
    await _tap(tester, find.byIcon(Icons.person_add_alt_1).first);
    Finder box(String label) => find.widgetWithText(TextField, label);
    // Wide enough here for the two name boxes side by side.
    final edge = tester.getRect(box(_en.rgOptionalLabel(_en.rgFamily))).right;
    final row = [
      box(_en.rgAge),
      find.text(_en.rgOr),
      box(_en.rgDay),
      box(_en.rgMonth),
      box(_en.rgYear),
    ];
    final mid = tester.getCenter(row.first).dy;
    for (final f in row) {
      expect(tester.getCenter(f).dy, closeTo(mid, 1), reason: '$f');
    }
    // One width each, and the row ends where the family name box ends.
    final wide = tester.getSize(box(_en.rgAge)).width;
    for (final l in [_en.rgDay, _en.rgMonth, _en.rgYear]) {
      expect(tester.getSize(box(l)).width, closeTo(wide, 1), reason: l);
    }
    expect(tester.getRect(box(_en.rgYear)).right, closeTo(edge, 1));
    expect(find.text(_en.rgYears), findsNothing);

    await _enter(tester, _en.rgAge, '30');
    expect(box(_en.rgDay), findsNothing);
    expect(box(_en.rgYear), findsNothing);
    expect(find.text(_en.rgOr), findsNothing);
    expect(find.text(_en.rgYears), findsOneWidget);
    expect(find.text(_en.rgAgeIs('about 30 years')), findsOneWidget);

    await _enter(tester, _en.rgAge, '');
    expect(box(_en.rgDay), findsOneWidget);
    await _enter(tester, _en.rgYear, '1990');
    expect(box(_en.rgAge), findsNothing);
    expect(find.text(_en.rgOr), findsNothing);
    await _enter(tester, _en.rgYear, '');
    expect(box(_en.rgAge), findsOneWidget);
  });

  testWidgets('age above the date when a row cannot show every label, '
      "both rows ending at the name boxes' edge", (tester) async {
    await _pump(tester, size: const Size(411, 914));
    await _tap(tester, find.text(_en.ptNewPatient));
    Finder box(String label) => find.widgetWithText(TextField, label);
    final edge = tester.getRect(box(_en.rgGiven)).right;
    final age = tester.getRect(box(_en.rgAge));
    final day = tester.getRect(box(_en.rgDay));
    expect(day.top, greaterThan(age.bottom));
    expect(tester.getCenter(find.text(_en.rgOr)).dy, closeTo(age.center.dy, 1));
    expect(
      tester.getRect(find.text(_en.rgOr)).right,
      lessThanOrEqualTo(edge + 1),
    );
    expect(tester.getRect(box(_en.rgYear)).right, closeTo(edge, 1));
    for (final l in [_en.rgMonth, _en.rgYear]) {
      expect(tester.getRect(box(l)).top, closeTo(day.top, 1), reason: l);
      expect(tester.getSize(box(l)).width, closeTo(day.width, 1), reason: l);
    }
  });

  // Typing in Day hides Age and "Or"; on a narrow row it also joins the
  // date to Age's row. A rebuilt text field drops the keyboard and the
  // next digit. Under the test font 411 gives two rows, 600 one.
  for (final width in [411.0, 600.0]) {
    testWidgets('$width wide: Day keeps its text field, and with it the '
        'keyboard, as Age comes and goes', (tester) async {
      await _pump(tester, size: Size(width, 914));
      await _tap(tester, find.byIcon(Icons.person_add_alt_1).first);
      EditableTextState day() => tester.state(
        find.descendant(
          of: find.widgetWithText(TextField, _en.rgDay),
          matching: find.byType(EditableText),
        ),
      );
      final before = day();
      await tester.enterText(find.widgetWithText(TextField, _en.rgDay), '1');
      await tester.pumpAndSettle();
      expect(find.widgetWithText(TextField, _en.rgAge), findsNothing);
      expect(identical(day(), before), isTrue);
      await tester.enterText(find.widgetWithText(TextField, _en.rgDay), '');
      await tester.pumpAndSettle();
      expect(find.widgetWithText(TextField, _en.rgAge), findsOneWidget);
      expect(identical(day(), before), isTrue);
    });
  }

  testWidgets('every box and button on a phone spans the form', (
    tester,
  ) async {
    await _pump(tester, size: const Size(411, 914));
    await _tap(tester, find.text(_en.ptNewPatient));
    final edge = tester.getRect(find.widgetWithText(TextField, _en.rgGiven));
    for (final f in [
      find.widgetWithText(TextField, _en.rgOptionalLabel(_en.rgFamily)),
      find.widgetWithText(FilledButton, _en.rgAddAka),
      find.widgetWithText(FilledButton, _en.rgAddLives),
      find.widgetWithText(FilledButton, _en.rgAddPhone),
    ]) {
      await tester.ensureVisible(f);
      await tester.pumpAndSettle();
      final r = tester.getRect(f);
      expect(r.left, closeTo(edge.left, 1), reason: '$f');
      expect(r.right, closeTo(edge.right, 1), reason: '$f');
    }
    await _add(tester, _en.rgAddLives);
    await _add(tester, _en.rgAddPhone);
    for (final l in [_en.rgLives, _en.rgPhone]) {
      final r = tester.getRect(
        find.widgetWithText(TextField, _en.rgOptionalLabel(l)),
      );
      expect(r.left, closeTo(edge.left, 1), reason: l);
      expect(r.right, closeTo(edge.right, 1), reason: l);
    }
  });

  testWidgets('sex: four choices stacked, one under the other', (
    tester,
  ) async {
    await _pump(tester, size: const Size(411, 914));
    await _tap(tester, find.text(_en.ptNewPatient));
    final labels = [_en.rgFemale, _en.rgMale, _en.rgOther, _en.rgNotKnown];
    await tester.scrollUntilVisible(
      find.text(_en.rgNotKnown),
      200,
      scrollable: _form,
    );
    final rects = [for (final t in labels) tester.getRect(find.text(t))];
    for (var i = 1; i < rects.length; i++) {
      expect(rects[i].left, rects[0].left);
      expect(rects[i].top, greaterThan(rects[i - 1].bottom));
    }
    await _tap(tester, find.text(_en.rgMale));
    final group = tester.widget<RadioGroup<SexAnswer>>(
      find.byType(RadioGroup<SexAnswer>),
    );
    expect(group.groupValue, SexAnswer.male);
  });

  testWidgets('an age of 0: its own error; switching to a date clears '
      'it, and the red marks with it', (tester) async {
    await _pump(tester, size: const Size(411, 914));
    await _tap(tester, find.text(_en.ptNewPatient));
    InputDecoration deco(String label) => tester
        .widget<TextField>(find.widgetWithText(TextField, label))
        .decoration!;
    await _enter(tester, _en.rgAge, '0');
    await _tap(tester, find.text(_en.rgSave));
    expect(find.text(_en.rgErrAge), findsOneWidget);
    expect(deco(_en.rgAge).errorText, isNotNull);

    await _enter(tester, _en.rgAge, '');
    expect(find.text(_en.rgErrAge), findsNothing);
    expect(deco(_en.rgAge).errorText, isNull);
    expect(deco(_en.rgDay).errorText, isNull);

    // Save with neither: both kinds marked; typing an age unmarks it.
    await _tap(tester, find.text(_en.rgSave));
    expect(find.text(_en.rgErrDobMissing), findsOneWidget);
    expect(deco(_en.rgAge).errorText, isNotNull);
    await _enter(tester, _en.rgAge, '30');
    expect(find.text(_en.rgErrDobMissing), findsNothing);
    expect(deco(_en.rgAge).errorText, isNull);
  });

  testWidgets('an age in months', (tester) async {
    await _pump(tester, size: const Size(411, 914));
    await _tap(tester, find.text(_en.ptNewPatient));
    await _enter(tester, _en.rgAge, '6');
    await _tap(tester, find.text(_en.rgMonths));
    expect(find.textContaining('6 months'), findsOneWidget);
  });

  testWidgets('rarely used fields wait behind "Add ..." buttons; a button '
      'opens its field with the cursor in it', (tester) async {
    await _pump(tester, size: const Size(411, 914));
    await _tap(tester, find.text(_en.ptNewPatient));
    for (final (button, label) in [
      (_en.rgAddAka, _en.rgAka),
      (_en.rgAddLives, _en.rgLives),
      (_en.rgAddPhone, _en.rgPhone),
    ]) {
      expect(
        find.widgetWithText(TextField, _en.rgOptionalLabel(label)),
        findsNothing,
        reason: label,
      );
      await _add(tester, button);
      expect(find.text(button), findsNothing, reason: button);
      final box = tester.widget<TextField>(
        find.widgetWithText(TextField, _en.rgOptionalLabel(label)),
      );
      expect(box.focusNode!.hasFocus, isTrue, reason: label);
    }
  });

  testWidgets('a wrong date says so on leaving the date, not while moving '
      'between its boxes', (tester) async {
    await _pump(tester, size: const Size(411, 914));
    await _tap(tester, find.text(_en.ptNewPatient));
    await _enter(tester, _en.rgDay, '30');
    await _enter(tester, _en.rgMonth, '2');
    await _enter(tester, _en.rgYear, '2001');
    expect(find.text(_en.rgErrDobWrong), findsNothing);
    await _tap(tester, find.widgetWithText(TextField, _en.rgGiven));
    expect(find.text(_en.rgErrDobWrong), findsOneWidget);
    // Put right and left again: the error goes.
    await _enter(tester, _en.rgDay, '28');
    await _tap(tester, find.widgetWithText(TextField, _en.rgGiven));
    expect(find.text(_en.rgErrDobWrong), findsNothing);
  });

  testWidgets('an age of 0 says so on leaving the box', (tester) async {
    await _pump(tester, size: const Size(411, 914));
    await _tap(tester, find.text(_en.ptNewPatient));
    await _enter(tester, _en.rgAge, '0');
    expect(find.text(_en.rgErrAge), findsNothing);
    await _tap(tester, find.widgetWithText(TextField, _en.rgGiven));
    expect(find.text(_en.rgErrAge), findsOneWidget);
  });

  testWidgets('closing after typing asks first; closing untouched does not', (
    tester,
  ) async {
    await _pump(tester, size: const Size(411, 914));
    await _tap(tester, find.text(_en.ptNewPatient));
    await _tap(tester, find.byTooltip(_en.rgClose));
    expect(find.byType(RegisterScreen), findsNothing);

    await _tap(tester, find.text(_en.ptNewPatient));
    await _enter(tester, _en.rgGiven, 'Ana');
    await _tap(tester, find.byTooltip(_en.rgClose));
    expect(find.text(_en.rgDiscardTitle), findsOneWidget);
    await _tap(tester, find.text(_en.rgKeepEditing));
    expect(find.byType(RegisterScreen), findsOneWidget);
    expect(find.widgetWithText(TextField, 'Ana'), findsOneWidget);

    // The phone's own Back asks the same.
    await tester.binding.handlePopRoute();
    await _settle(tester);
    expect(find.text(_en.rgDiscardTitle), findsOneWidget);
    await _tap(tester, find.text(_en.rgDiscard));
    expect(find.byType(RegisterScreen), findsNothing);
  });

  testWidgets('after an empty Save, a wrong date typed and left says it '
      'is wrong, not missing; put right, both go', (tester) async {
    await _pump(tester, size: const Size(411, 914));
    await _tap(tester, find.text(_en.ptNewPatient));
    await _tap(tester, find.text(_en.rgSave));
    expect(find.text(_en.rgErrDobMissing), findsOneWidget);
    await _enter(tester, _en.rgDay, '30');
    await _enter(tester, _en.rgMonth, '2');
    await _enter(tester, _en.rgYear, '2001');
    await _tap(tester, find.widgetWithText(TextField, _en.rgGiven));
    expect(find.text(_en.rgErrDobMissing), findsNothing);
    expect(find.text(_en.rgErrDobWrong), findsOneWidget);
    await _enter(tester, _en.rgDay, '28');
    await _tap(tester, find.widgetWithText(TextField, _en.rgGiven));
    expect(find.text(_en.rgErrDobWrong), findsNothing);
    expect(find.text(_en.rgErrDobMissing), findsNothing);
  });

  testWidgets('an age put right and left clears its error', (tester) async {
    await _pump(tester, size: const Size(411, 914));
    await _tap(tester, find.text(_en.ptNewPatient));
    await _enter(tester, _en.rgAge, '0');
    await _tap(tester, find.widgetWithText(TextField, _en.rgGiven));
    expect(find.text(_en.rgErrAge), findsOneWidget);
    await _enter(tester, _en.rgAge, '30');
    await _tap(tester, find.widgetWithText(TextField, _en.rgGiven));
    expect(find.text(_en.rgErrAge), findsNothing);
  });

  testWidgets('closing after only a choice was picked asks too', (
    tester,
  ) async {
    await _pump(tester, size: const Size(411, 914));
    await _tap(tester, find.text(_en.ptNewPatient));
    await _tap(tester, find.text(_en.rgMale));
    await _tap(tester, find.byTooltip(_en.rgClose));
    expect(find.text(_en.rgDiscardTitle), findsOneWidget);
  });
}
