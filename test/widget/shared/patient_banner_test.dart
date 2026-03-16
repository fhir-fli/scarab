import 'package:fhir_r4/fhir_r4.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scarab/shared/widgets/patient_banner.dart';

import '../../helpers/helpers.dart';

void main() {
  group('PatientBanner', () {
    testWidgets('displays patient name', (tester) async {
      final patient = buildPatient(
        given: 'Jane',
        family: 'Doe',
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: PatientBanner(patient: patient)),
        ),
      );

      expect(find.textContaining('Doe'), findsOneWidget);
      expect(find.textContaining('Jane'), findsOneWidget);
    });

    testWidgets('displays DOB, gender, MRN', (tester) async {
      final patient = buildPatient(
        given: 'John',
        family: 'Smith',
        birthDate: '1990-05-15',
        gender: 'male',
        mrn: 'MR-9999',
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: PatientBanner(patient: patient)),
        ),
      );

      expect(find.textContaining('1990'), findsOneWidget);
      expect(find.textContaining('Male'), findsOneWidget);
      expect(find.textContaining('MR-9999'), findsOneWidget);
    });

    testWidgets('shows avatar with first letter of name', (tester) async {
      final patient = buildPatient(given: 'Jane', family: 'Doe');

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: PatientBanner(patient: patient)),
        ),
      );

      expect(find.byType(CircleAvatar), findsOneWidget);
    });

    testWidgets('handles patient with no details gracefully', (tester) async {
      const patient = Patient();

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: PatientBanner(patient: patient)),
        ),
      );

      expect(find.text('Unknown'), findsOneWidget);
    });
  });
}
