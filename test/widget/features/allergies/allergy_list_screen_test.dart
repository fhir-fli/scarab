import 'package:fhir_r4/fhir_r4.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scarab/features/allergies/screens/allergy_list_screen.dart';
import 'package:scarab/features/patient_summary/providers/patient_summary_provider.dart';
import 'package:scarab/l10n/l10n.dart';

void main() {
  group('AllergyListScreen', () {
    Widget buildScreen({
      List<AllergyIntolerance> allergies = const [],
    }) {
      return ProviderScope(
        overrides: [
          allergiesProvider.overrideWith((_) async => allergies),
        ],
        child: const MaterialApp(
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: AllergyListScreen(),
        ),
      );
    }

    testWidgets('shows empty message when no allergies', (tester) async {
      await tester.pumpWidget(buildScreen());
      await tester.pumpAndSettle();

      expect(find.text('No allergies recorded.'), findsOneWidget);
    });

    testWidgets('shows allergy tiles', (tester) async {
      await tester.pumpWidget(
        buildScreen(
          allergies: [
            AllergyIntolerance(
              patient: Reference(
                reference: FhirString('Patient/p1'),
              ),
              code: CodeableConcept(
                text: FhirString('Penicillin'),
              ),
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Penicillin'), findsOneWidget);
    });

    testWidgets('has FAB to add allergy', (tester) async {
      await tester.pumpWidget(buildScreen());
      await tester.pumpAndSettle();

      expect(find.byType(FloatingActionButton), findsOneWidget);
    });

    testWidgets('tapping FAB opens add dialog', (tester) async {
      await tester.pumpWidget(buildScreen());
      await tester.pumpAndSettle();

      await tester.tap(find.byType(FloatingActionButton));
      await tester.pumpAndSettle();

      expect(find.text('Add Allergy'), findsOneWidget);
    });
  });
}
