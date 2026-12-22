import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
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
    expect(tester.widget<TextField>(_field).controller!.text, 'No specialty');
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
    final entries = find.byType(MenuItemButton);
    final shown = [
      for (final e in entries.evaluate())
        for (final t
            in find
                .descendant(
                  of: find.byWidget(e.widget),
                  matching: find.byType(Text),
                )
                .evaluate())
          (t.widget as Text).data,
    ];
    expect(shown, contains('Cardiology'));
    expect(shown, isNot(contains('Dermatology')));
    await tester.tap(find.widgetWithText(MenuItemButton, 'Cardiology').last);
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
    List<String> shownFor() => [
      for (final e in find.byType(MenuItemButton).evaluate())
        for (final t
            in find
                .descendant(
                  of: find.byWidget(e.widget),
                  matching: find.byType(Text),
                )
                .evaluate())
          (t.widget as Text).data!,
    ];
    // The built-in filter found none of these (review 2026-12-21).
    await tester.enterText(_field, 'pediatria');
    await tester.pumpAndSettle();
    expect(shownFor(), contains('Especialidad de pediatría general'));
    // Pediatría and pediátrica: 32 names, where exact accents found 2.
    await tester.enterText(_field, 'pediatr');
    await tester.pumpAndSettle();
    expect(shownFor(), contains('Neurología pediátrica'));
    expect(shownFor().length, greaterThanOrEqualTo(32));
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
