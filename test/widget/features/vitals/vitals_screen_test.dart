import 'package:fhir_r4/fhir_r4.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scarab/features/patient_summary/providers/patient_summary_provider.dart';
import 'package:scarab/features/vitals/screens/vitals_screen.dart';
import 'package:scarab/l10n/l10n.dart';

void main() {
  group('VitalsScreen', () {
    Widget buildScreen({List<Observation> vitals = const []}) {
      return ProviderScope(
        overrides: [
          recentVitalsProvider.overrideWith((_) async => vitals),
        ],
        child: const MaterialApp(
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: VitalsScreen(),
        ),
      );
    }

    testWidgets('shows empty message when no vitals', (tester) async {
      await tester.pumpWidget(buildScreen());
      await tester.pumpAndSettle();

      expect(find.text('No vitals recorded.'), findsOneWidget);
    });

    testWidgets('shows vital tiles with name and value', (tester) async {
      await tester.pumpWidget(
        buildScreen(
          vitals: [
            Observation(
              status: ObservationStatus('final'),
              code: CodeableConcept(
                text: FhirString('Blood Pressure'),
              ),
              valueQuantity: Quantity(
                value: FhirDecimal(120),
                unit: FhirString('mmHg'),
              ),
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Blood Pressure'), findsOneWidget);
      expect(find.textContaining('120'), findsOneWidget);
    });
  });
}
