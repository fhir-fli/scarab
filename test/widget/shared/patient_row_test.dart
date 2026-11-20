import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scarab/l10n/l10n.dart';
import 'package:scarab/shared/widgets/patient_row.dart';

import '../../helpers/helpers.dart';

void main() {
  group('PatientRow', () {
    testWidgets('displays name, age, sex, MRN', (tester) async {
      final patient = buildPatient(
        family: 'Smith',
        given: 'John',
        mrn: 'MR-1234',
        birthDate: '1990-01-15',
        gender: 'male',
      );

      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: PatientRow(
              patient: patient,
              onTap: () {},
            ),
          ),
        ),
      );

      expect(find.textContaining('Smith'), findsOneWidget);
      expect(find.textContaining('MR-1234'), findsOneWidget);
      expect(find.textContaining('Male'), findsOneWidget);
    });

    testWidgets('displays phone when available', (tester) async {
      final patient = buildPatient(
        phone: '555-0100',
      );

      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: PatientRow(
              patient: patient,
              onTap: () {},
            ),
          ),
        ),
      );

      expect(find.textContaining('555-0100'), findsOneWidget);
    });

    testWidgets('handles missing phone gracefully', (tester) async {
      final patient = buildPatient();

      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: PatientRow(
              patient: patient,
              onTap: () {},
            ),
          ),
        ),
      );

      // Should not crash, should render without phone.
      expect(find.textContaining('Doe'), findsOneWidget);
      expect(find.textContaining('555'), findsNothing);
    });

    testWidgets('calls onTap when tapped', (tester) async {
      var tapped = false;
      final patient = buildPatient();

      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: PatientRow(
              patient: patient,
              onTap: () => tapped = true,
            ),
          ),
        ),
      );

      await tester.tap(find.byType(PatientRow));
      expect(tapped, isTrue);
    });

    testWidgets('shows trailing action widget when provided', (tester) async {
      final patient = buildPatient();

      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: PatientRow(
              patient: patient,
              onTap: () {},
              trailing: IconButton(
                icon: const Icon(Icons.add),
                onPressed: () {},
              ),
            ),
          ),
        ),
      );

      expect(find.byIcon(Icons.add), findsOneWidget);
    });
  });
}
