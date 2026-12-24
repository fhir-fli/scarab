import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scarab/core/fhir/specialties.dart';
import 'package:scarab/core/fhir/specialty.dart';
import 'package:scarab/core/security/account_registry.dart';
import 'package:scarab/core/security/roles.dart';
import 'package:scarab/features/auth/screens/sign_in_screens.dart';
import 'package:scarab/features/auth/widgets/specialty_field.dart';
import 'package:scarab/features/auth/widgets/work_form.dart';
import 'package:scarab/l10n/l10n.dart';

import '../../../helpers/helpers.dart';

// The optional specialty under the occupation (Grey 2026-12-18: staff rows
// "occupation · specialty"; 2026-12-21: SNOMED CT names, Spanish from its
// Spanish edition, English otherwise).

Future<Work?> _pumpForm(
  WidgetTester tester, {
  Locale locale = const Locale('en'),
  Work? initial,
}) async {
  Work? done;
  await tester.pumpWidget(
    MaterialApp(
      locale: locale,
      localizationsDelegates: appLocalizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: WorkForm(
            forSelf: false,
            offerAddsPeople: false,
            alwaysAddsPeople: false,
            initial: initial,
            onDone: (w) => done = w,
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return done;
}

Finder get _field => find.descendant(
  of: find.byKey(const ValueKey('work-specialty')),
  matching: find.byType(TextField),
);

/// How many specialties the open list holds (built or not).
int _listed(WidgetTester tester) =>
    (tester.widget<ListView>(find.byType(ListView)).childrenDelegate
            as SliverChildBuilderDelegate)
        .childCount!;

/// The names the open list shows, in order (only the rows built: the list
/// builds the rows in view).
List<String> _shown() => [
  for (final t
      in find
          .descendant(of: find.byType(ListView), matching: find.byType(Text))
          .evaluate())
    (t.widget as Text).data!,
];

const _nurse = Work(
  roles: {ScarabRole.clinician},
  occupation: Occupation.isco('2221', 'Nursing Professionals'),
);

void main() {
  testWidgets('no specialty until one is chosen; typing narrows the list, '
      'and the one picked goes with the work', (tester) async {
    Work? done;
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: SingleChildScrollView(
            child: WorkForm(
              forSelf: false,
              offerAddsPeople: false,
              alwaysAddsPeople: false,
              initial: _nurse,
              onDone: (w) => done = w,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    // Empty, with "No specialty" as the hint.
    expect(tester.widget<TextField>(_field).controller!.text, '');
    expect(
      tester.widget<TextField>(_field).decoration!.hintText,
      'No specialty',
    );
    expect(find.text('Specialty (optional)'), findsOneWidget);

    // Nothing chosen: the work has no specialty.
    await tester.ensureVisible(find.byKey(const ValueKey('work-next')));
    await tester.tap(find.byKey(const ValueKey('work-next')));
    await tester.pump();
    expect(done?.specialty, isNull);

    await tester.ensureVisible(_field);
    await tester.tap(_field);
    await tester.pumpAndSettle();
    await tester.enterText(_field, 'cardio');
    await tester.pumpAndSettle();
    expect(_shown(), contains('Cardiology'));
    expect(_shown(), isNot(contains('Dermatology')));
    await tester.tap(
      find.descendant(
        of: find.byType(ListView),
        matching: find.text('Cardiology'),
      ),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const ValueKey('work-next')));
    await tester.tap(find.byKey(const ValueKey('work-next')));
    await tester.pump();
    expect(done?.specialty?.code, '394579002');
    expect(done?.occupation.code, '2221');
  });

  testWidgets("in Spanish the names are the Spanish edition's, capitalised; "
      'in French they are English', (tester) async {
    final cardiology = Specialty.byCode('394579002');
    await _pumpForm(
      tester,
      locale: const Locale('es'),
      initial: Work(
        roles: _nurse.roles,
        occupation: _nurse.occupation,
        specialty: cardiology,
      ),
    );
    expect(tester.widget<TextField>(_field).controller!.text, 'Cardiología');
    await tester.pumpWidget(const SizedBox());
    await _pumpForm(
      tester,
      locale: const Locale('fr'),
      initial: Work(
        roles: _nurse.roles,
        occupation: _nurse.occupation,
        specialty: cardiology,
      ),
    );
    expect(tester.widget<TextField>(_field).controller!.text, 'Cardiology');
  });

  test("a person's row: roles, occupation, then specialty when they have "
      'one', () {
    final a = DeviceAccount(
      id: 'a',
      name: 'Okello',
      practitionerId: 'p',
      personId: 'x',
      salt: const [1],
      kdf: fastKdf,
      roles: const {ScarabRole.clinician},
      occupation: _nurse.occupation,
      specialty: Specialty.byCode('394579002'),
    );
    final en = lookupAppLocalizations(const Locale('en'));
    final es = lookupAppLocalizations(const Locale('es'));
    expect(
      personLine(en, a, people: 2),
      'Clinician · ${occupationName(en, a.occupation)} · Cardiology',
    );
    expect(personLine(es, a, people: 2), endsWith(' · Cardiología'));
    expect(
      personLine(en, a.copyWith(specialty: () => null), people: 2),
      'Clinician · ${occupationName(en, a.occupation)}',
    );
  });

  testWidgets('in Spanish, typed without accents still finds the name, and '
      'the list sorts as a Spanish reader expects', (tester) async {
    await _pumpForm(tester, locale: const Locale('es'), initial: _nurse);
    await tester.ensureVisible(_field);
    await tester.tap(_field);
    await tester.pumpAndSettle();
    List<String> shownFor() => _shown();
    // The built-in filter found none of these (review 2026-12-21).
    await tester.enterText(_field, 'pediatria');
    await tester.pumpAndSettle();
    expect(shownFor(), contains('Especialidad de pediatría general'));
    await tester.enterText(_field, 'pediatr');
    await tester.pumpAndSettle();
    // Pediatría and pediátrica: 32 names, where exact accents found 2.
    // Only the rows in view are built, so count what the search returns.
    expect(_listed(tester), greaterThanOrEqualTo(32));
    await tester.enterText(_field, 'neurologia pedi');
    await tester.pumpAndSettle();
    expect(shownFor(), contains('Neurología pediátrica'));
  });

  testWidgets('an empty box lists every specialty, building only the rows '
      'in view', (tester) async {
    await _pumpForm(tester, initial: _nurse);
    await tester.ensureVisible(_field);
    await tester.tap(_field);
    await tester.pumpAndSettle();
    final shown = _shown();
    final sorted = [
      for (final x in specialties) x.english,
    ]..sort((a, b) => foldForSearch(a).compareTo(foldForSearch(b)));
    expect(_listed(tester), 267);
    expect(shown, sorted.take(shown.length).toList());
    // Lazily built: a few rows, not 267 (the drop-down built all 267 and
    // took seconds to open, Grey 2026-12-23).
    expect(shown.length, lessThan(30));
  });

  testWidgets('the clear button takes the specialty away; leaving the box '
      'without picking puts the name back', (tester) async {
    var picked = Specialty.byCode('394579002');
    var calls = 0;
    late StateSetter set;
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) {
              set = setState;
              return Column(
                children: [
                  // Above the box: the open list sits under it.
                  const TextField(key: ValueKey('other')),
                  SpecialtyField(
                    value: picked,
                    onSelected: (s) => setState(() {
                      calls++;
                      picked = s;
                    }),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final box = find.byType(TextField).last;
    expect(tester.widget<TextField>(box).controller!.text, 'Cardiology');

    await tester.tap(box);
    await tester.pumpAndSettle();
    await tester.enterText(box, 'derm');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('other')));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(box).controller!.text, 'Cardiology');
    expect(calls, 0);

    await tester.tap(find.byKey(const ValueKey('specialty-clear')));
    await tester.pumpAndSettle();
    expect(picked, isNull);
    expect(calls, 1);
    expect(tester.widget<TextField>(box).controller!.text, '');
    expect(find.byKey(const ValueKey('specialty-clear')), findsNothing);
    set(() {});
  });

  Future<void> pumpAlone(
    WidgetTester tester, {
    required Specialty? value,
    required ValueChanged<Specialty?> onSelected,
    bool enabled = true,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: Column(
            children: [
              const TextField(key: ValueKey('other')),
              SpecialtyField(
                value: value,
                enabled: enabled,
                onSelected: onSelected,
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('picking the specialty already held closes the list each '
      'time', (tester) async {
    // The first name in the list, so its row is in view untyped: the box
    // still showing the held name lists everything.
    final first =
        ([...specialties]..sort(
              (a, b) =>
                  foldForSearch(a.english).compareTo(foldForSearch(b.english)),
            ))
            .first;
    var held = first;
    var calls = 0;
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => Column(
              children: [
                const TextField(key: ValueKey('other')),
                SpecialtyField(
                  value: held,
                  onSelected: (s) => setState(() {
                    calls++;
                    held = s!;
                  }),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final box = find.byType(TextField).last;
    for (var round = 1; round <= 3; round++) {
      await tester.tap(box);
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(ListView),
          matching: find.text(first.english),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(ListView), findsNothing, reason: 'round $round');
      expect(calls, round, reason: 'round $round');
    }
  });

  testWidgets('switched off: no list, no clear button', (tester) async {
    await pumpAlone(
      tester,
      value: Specialty.byCode('394579002'),
      enabled: false,
      onSelected: (_) => fail('changed while switched off'),
    );
    await tester.tap(find.byType(TextField).last, warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(find.byType(ListView), findsNothing);
    expect(find.byKey(const ValueKey('specialty-clear')), findsNothing);
  });

  testWidgets('a code not in the list still shows its English name; the '
      'empty box shows "No specialty"', (tester) async {
    await pumpAlone(
      tester,
      value: const Specialty('999999999', 'Made-up specialty'),
      onSelected: (_) {},
    );
    expect(
      tester.widget<TextField>(find.byType(TextField).last).controller!.text,
      'Made-up specialty',
    );
    await pumpAlone(tester, value: null, onSelected: (_) {});
    final empty = tester.widget<TextField>(find.byType(TextField).last);
    expect(empty.controller!.text, '');
    // A resting label hides the hint; this one stays up so the hint shows.
    expect(
      empty.decoration!.floatingLabelBehavior,
      FloatingLabelBehavior.always,
    );
    expect(find.text('No specialty'), findsOneWidget);
  });

  test('folding: accents off, case off, other scripts kept', () {
    expect(foldForSearch('Pediatría'), 'pediatria');
    expect(foldForSearch('Práctica'), 'practica');
    expect(foldForSearch('Gynécologie'), 'gynecologie');
    expect(foldForSearch('التخصص'), 'التخصص');
    final names = [
      'Prostodoncia',
      'Práctica odontológica general',
      'Foniatría',
      'Física médica',
    ]..sort((a, b) => foldForSearch(a).compareTo(foldForSearch(b)));
    expect(names, [
      'Física médica',
      'Foniatría',
      'Práctica odontológica general',
      'Prostodoncia',
    ]);
  });
}
