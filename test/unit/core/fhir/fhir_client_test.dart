import 'dart:convert';

import 'package:fhir_r4/fhir_r4.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scarab/core/fhir/fhir_client.dart';

import '../../../helpers/helpers.dart';

void main() {
  final base = Uri.parse('http://localhost:8080');

  group('FhirClient.search', () {
    test('returns Bundle with matching resources', () async {
      final patient = buildPatient(id: 'p1');
      final bundle = buildBundle([patient]);

      final httpClient = fakeHttpClient({
        '/Patient': (_) async => jsonResponse(bundle.toJson()),
      });

      final client = FhirClient(base: base, httpClient: httpClient);
      final result = await client.search(resourceType: 'Patient');

      expect(result.entry?.length, 1);
      final p = result.entry!.first.resource! as Patient;
      expect(p.name?.first.family?.valueString, 'Doe');
    });

    test('returns empty Bundle when no results', () async {
      final bundle = buildBundle([]);

      final httpClient = fakeHttpClient({
        '/Patient': (_) async => jsonResponse(bundle.toJson()),
      });

      final client = FhirClient(base: base, httpClient: httpClient);
      final result = await client.search(resourceType: 'Patient');

      expect(result.entry ?? [], isEmpty);
    });
  });

  group('FhirClient.read', () {
    test('returns a single resource', () async {
      final patient = buildPatient(id: 'p1', family: 'Smith');

      final httpClient = fakeHttpClient({
        '/Patient/p1': (_) async => jsonResponse(patient.toJson()),
      });

      final client = FhirClient(base: base, httpClient: httpClient);
      final result = await client.read(resourceType: 'Patient', id: 'p1');

      expect(result, isA<Patient>());
      expect((result as Patient).name?.first.family?.valueString, 'Smith');
    });

    test('throws FhirClientException on OperationOutcome', () async {
      final outcome = {
        'resourceType': 'OperationOutcome',
        'issue': [
          {
            'severity': 'error',
            'code': 'not-found',
            'diagnostics': 'Patient/p999 not found',
          },
        ],
      };

      final httpClient = fakeHttpClient({
        '/Patient/p999': (_) async => jsonResponse(outcome),
      });

      final client = FhirClient(base: base, httpClient: httpClient);

      expect(
        () => client.read(resourceType: 'Patient', id: 'p999'),
        throwsA(
          isA<FhirClientException>().having(
            (e) => e.message,
            'message',
            'Patient/p999 not found',
          ),
        ),
      );
    });

    test(
      'throws FhirClientException with fallback message '
      'when no diagnostics',
      () async {
        final outcome = {
          'resourceType': 'OperationOutcome',
          'issue': [
            {'severity': 'error', 'code': 'not-found'},
          ],
        };

        final httpClient = fakeHttpClient({
          '/Patient/p999': (_) async => jsonResponse(outcome),
        });

        final client = FhirClient(base: base, httpClient: httpClient);

        expect(
          () => client.read(resourceType: 'Patient', id: 'p999'),
          throwsA(
            isA<FhirClientException>().having(
              (e) => e.message,
              'message',
              'Server returned OperationOutcome',
            ),
          ),
        );
      },
    );
  });

  group('FhirClient.create', () {
    test('sends resource and returns created resource', () async {
      final patient = buildPatient(family: 'New');
      final created = buildPatient(id: 'server-id', family: 'New');

      final httpClient = fakeHttpClient({
        '/Patient': (req) async {
          // Verify the request body contains the resource.
          final body = jsonDecode(req.body) as Map<String, dynamic>;
          expect(body['resourceType'], 'Patient');
          return jsonResponse(created.toJson(), statusCode: 201);
        },
      });

      final client = FhirClient(base: base, httpClient: httpClient);
      final result = await client.create(
        resourceType: 'Patient',
        resource: patient,
      );

      expect(result, isA<Patient>());
      expect(result.id?.valueString, 'server-id');
    });
  });

  group('FhirClient.update', () {
    test('sends updated resource', () async {
      final updated = buildPatient(id: 'p1', family: 'Updated');

      final httpClient = fakeHttpClient({
        '/Patient/p1': (req) async {
          return jsonResponse(updated.toJson());
        },
      });

      final client = FhirClient(base: base, httpClient: httpClient);
      final result = await client.update(
        resourceType: 'Patient',
        id: 'p1',
        resource: updated,
      );

      expect(result, isA<Patient>());
      expect(
        (result as Patient).name?.first.family?.valueString,
        'Updated',
      );
    });
  });

  group('FhirClient.delete', () {
    test('completes without error on success', () async {
      final httpClient = fakeHttpClient({
        '/Patient/p1': (_) async => jsonResponse({}, statusCode: 204),
      });

      final client = FhirClient(base: base, httpClient: httpClient);

      // Should not throw.
      await expectLater(
        client.delete(resourceType: 'Patient', id: 'p1'),
        completes,
      );
    });
  });

  group('FhirClientException', () {
    test('toString includes message', () {
      const exception = FhirClientException('test error');
      expect(exception.toString(), 'FhirClientException: test error');
    });

    test('stores operationOutcome', () {
      final outcome = OperationOutcome(
        issue: [
          OperationOutcomeIssue(
            severity: IssueSeverity('error'),
            code: IssueType('not-found'),
          ),
        ],
      );

      final exception = FhirClientException(
        'not found',
        operationOutcome: outcome,
      );

      expect(exception.operationOutcome, isNotNull);
      expect(
        exception.operationOutcome!.issue.first.code.valueString,
        'not-found',
      );
    });
  });
}
