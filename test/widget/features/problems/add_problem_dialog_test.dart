import 'package:fhir_r4/fhir_r4.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scarab/features/problems/widgets/add_problem_dialog.dart';
import 'package:scarab/l10n/l10n.dart';

void main() {
  group('AddProblemDialog', () {
    testWidgets('shows title and input field', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(body: AddProblemDialog()),
        ),
      );

      expect(find.text('Add Problem'), findsOneWidget);
      expect(
        find.widgetWithText(TextField, 'Problem description'),
        findsOneWidget,
      );
    });

    testWidgets('has cancel and add buttons', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(body: AddProblemDialog()),
        ),
      );

      expect(find.text('Cancel'), findsOneWidget);
      expect(find.text('Add'), findsOneWidget);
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
                    builder: (_) => const AddProblemDialog(),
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

      // Dialog should still be open — empty text not submitted.
      expect(find.text('Add Problem'), findsOneWidget);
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
                    builder: (_) => const AddProblemDialog(),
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
        find.widgetWithText(TextField, 'Problem description'),
        'Type 2 Diabetes',
      );
      await tester.tap(find.text('Add'));
      await tester.pumpAndSettle();

      expect(result, isNotNull);
      expect(result!.text?.valueString, 'Type 2 Diabetes');
    });
  });
}
