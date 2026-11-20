import 'package:fhir_r4/fhir_r4.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scarab/features/allergies/widgets/add_allergy_dialog.dart';
import 'package:scarab/l10n/l10n.dart';

void main() {
  group('AddAllergyDialog', () {
    testWidgets('shows title and input field', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(body: AddAllergyDialog()),
        ),
      );

      expect(find.text('Add Allergy'), findsOneWidget);
      expect(
        find.widgetWithText(TextField, 'Allergen'),
        findsOneWidget,
      );
    });

    testWidgets('does not submit on empty input', (tester) async {
      CodeableConcept? result;

      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () async {
                  result = await showDialog<CodeableConcept>(
                    context: context,
                    builder: (_) => const AddAllergyDialog(),
                  );
                },
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Add'));
      await tester.pumpAndSettle();

      expect(find.text('Add Allergy'), findsOneWidget);
      expect(result, isNull);
    });

    testWidgets('submits CodeableConcept with text', (tester) async {
      CodeableConcept? result;

      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () async {
                  result = await showDialog<CodeableConcept>(
                    context: context,
                    builder: (_) => const AddAllergyDialog(),
                  );
                },
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.widgetWithText(TextField, 'Allergen'),
        'Penicillin',
      );
      await tester.tap(find.text('Add'));
      await tester.pumpAndSettle();

      expect(result, isNotNull);
      expect(result!.text?.valueString, 'Penicillin');
    });
  });
}
