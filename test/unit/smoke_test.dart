import 'package:flutter_test/flutter_test.dart';

import '../helpers/helpers.dart';

void main() {
  setUpAll(registerFallbackValues);

  group('test infrastructure', () {
    test('fhir builders create valid resources', () {
      final patient = buildPatient(
        id: 'p1',
        family: 'Smith',
        given: 'John',
        mrn: 'MR-1234',
        birthDate: '1990-01-01',
        gender: 'male',
        phone: '555-0100',
      );

      expect(patient.id?.valueString, 'p1');
      expect(patient.name?.first.family?.valueString, 'Smith');
      expect(patient.name?.first.given?.first.valueString, 'John');
      expect(patient.birthDate?.valueString, '1990-01-01');
      expect(patient.gender?.valueString, 'male');
      expect(patient.telecom?.first.value?.valueString, '555-0100');
    });

    test('buildBundle wraps resources', () {
      final bundle = buildBundle([
        buildPatient(id: 'p1'),
        buildPatient(id: 'p2'),
      ]);

      expect(bundle.entry?.length, 2);
      expect(bundle.total?.valueNum, 2);
    });

    test('buildFhirList creates patient list', () {
      final list = buildFhirList(
        id: 'l1',
        title: 'Monday Clinic',
        patientIds: ['p1', 'p2'],
      );

      expect(list.title?.valueString, 'Monday Clinic');
      expect(list.entry?.length, 2);
      expect(
        list.entry?.first.item.reference?.valueString,
        'Patient/p1',
      );
    });

    test('buildCondition creates condition', () {
      final condition = buildCondition(
        displayText: 'Diabetes',
        patientId: 'p1',
      );

      expect(condition.code?.text?.valueString, 'Diabetes');
      expect(
        condition.subject.reference?.valueString,
        'Patient/p1',
      );
    });

    test('fakeHttpClient routes requests', () async {
      final client = fakeHttpClient({
        '/test': (_) async => jsonResponse({'status': 'ok'}),
      });

      final response = await client.get(
        Uri.parse('http://localhost:8080/test'),
      );
      expect(response.statusCode, 200);

      final notFound = await client.get(
        Uri.parse('http://localhost:8080/missing'),
      );
      expect(notFound.statusCode, 404);
    });

    test('mocks can be instantiated', () {
      // Verify all mock classes compile and can be created.
      expect(MockHttpClient.new, returnsNormally);
      expect(MockAuthService.new, returnsNormally);
      expect(MockFhirClient.new, returnsNormally);
    });
  });
}
