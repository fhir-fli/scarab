import 'package:fhir_r4/fhir_r4.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scarab/features/medications/screens/medication_list_screen.dart';
import 'package:scarab/features/patient_summary/providers/patient_summary_provider.dart';
import 'package:scarab/l10n/l10n.dart';

void main() {
  group('MedicationListScreen', () {
    Widget buildScreen({
      List<MedicationRequest> meds = const [],
    }) {
      return ProviderScope(
        overrides: [
          currentMedicationsProvider.overrideWith((_) async => meds),
        ],
        child: MaterialApp(
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const MedicationListScreen(),
        ),
      );
    }

    testWidgets('shows empty message when no medications', (tester) async {
      await tester.pumpWidget(buildScreen());
      await tester.pumpAndSettle();

      expect(find.text('No medications recorded.'), findsOneWidget);
    });

    testWidgets('shows medication tiles with name', (tester) async {
      await tester.pumpWidget(
        buildScreen(
          meds: [
            MedicationRequest(
              status: MedicationRequestStatus('active'),
              intent: MedicationRequestIntent('order'),
              medicationX: CodeableConcept(
                text: FhirString('Metformin 500mg'),
              ),
              subject: Reference(
                reference: FhirString('Patient/p1'),
              ),
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Metformin 500mg'), findsOneWidget);
    });

    testWidgets('shows status chip', (tester) async {
      await tester.pumpWidget(
        buildScreen(
          meds: [
            MedicationRequest(
              status: MedicationRequestStatus('active'),
              intent: MedicationRequestIntent('order'),
              medicationX: CodeableConcept(
                text: FhirString('Aspirin'),
              ),
              subject: Reference(
                reference: FhirString('Patient/p1'),
              ),
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();

      // The status's display in CodeSystem medicationrequest-status.
      expect(find.text('Active'), findsOneWidget);
    });
  });
}
