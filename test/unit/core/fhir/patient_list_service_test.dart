import 'dart:convert';

import 'package:fhir_r4/fhir_r4.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scarab/core/fhir/fhir_client.dart';
import 'package:scarab/core/fhir/patient_list_service.dart';

import '../../../helpers/helpers.dart';

void main() {
  final base = Uri.parse('http://localhost:8080');

  late FhirClient fhirClient;

  group('PatientListService', () {
    group('fetchLists', () {
      test('returns all patient lists for the current user', () async {
        final list1 = buildFhirList(
          id: 'l1',
          title: 'Monday Clinic',
          patientIds: ['p1', 'p2'],
        );
        final list2 = buildFhirList(
          id: 'l2',
          title: 'Follow-ups',
          patientIds: ['p3'],
        );
        final bundle = buildBundle([list1, list2]);

        final httpClient = fakeHttpClient({
          '/List': (_) async => jsonResponse(bundle.toJson()),
        });
        fhirClient = FhirClient(base: base, httpClient: httpClient);
        final service = PatientListService(client: fhirClient);

        final lists = await service.fetchLists(practitionerId: 'pr1');

        expect(lists, hasLength(2));
        expect(lists[0].title?.valueString, 'Monday Clinic');
        expect(lists[1].title?.valueString, 'Follow-ups');
      });

      test('returns empty list when user has no lists', () async {
        final bundle = buildBundle([]);

        final httpClient = fakeHttpClient({
          '/List': (_) async => jsonResponse(bundle.toJson()),
        });
        fhirClient = FhirClient(base: base, httpClient: httpClient);
        final service = PatientListService(client: fhirClient);

        final lists = await service.fetchLists(practitionerId: 'pr1');

        expect(lists, isEmpty);
      });
    });

    group('createList', () {
      test('creates a FHIR List and returns it', () async {
        final created = buildFhirList(
          id: 'server-id',
          title: 'New List',
          sourceReference: 'Practitioner/pr1',
        );

        final httpClient = fakeHttpClient({
          '/List': (req) async {
            final body = jsonDecode(req.body) as Map<String, dynamic>;
            expect(body['title'], 'New List');
            expect(body['resourceType'], 'List');
            expect(body['status'], 'current');
            expect(body['mode'], 'working');
            return jsonResponse(created.toJson(), statusCode: 201);
          },
        });
        fhirClient = FhirClient(base: base, httpClient: httpClient);
        final service = PatientListService(client: fhirClient);

        final result = await service.createList(
          name: 'New List',
          practitionerId: 'pr1',
        );

        expect(result, isA<FhirList>());
        expect(result.title?.valueString, 'New List');
        expect(result.id?.valueString, 'server-id');
      });
    });

    group('renameList', () {
      test('updates the list title', () async {
        final existing = buildFhirList(id: 'l1', title: 'Old Name');
        final updated = buildFhirList(id: 'l1', title: 'New Name');

        final httpClient = fakeHttpClient({
          '/List/l1': (req) async {
            if (req.method == 'GET') {
              return jsonResponse(existing.toJson());
            }
            // PUT
            final body = jsonDecode(req.body) as Map<String, dynamic>;
            expect(body['title'], 'New Name');
            return jsonResponse(updated.toJson());
          },
        });
        fhirClient = FhirClient(base: base, httpClient: httpClient);
        final service = PatientListService(client: fhirClient);

        final result = await service.renameList(
          listId: 'l1',
          newName: 'New Name',
        );

        expect(result, isA<FhirList>());
        expect(result.title?.valueString, 'New Name');
      });
    });

    group('deleteList', () {
      test('deletes the list without error', () async {
        final httpClient = fakeHttpClient({
          '/List/l1': (_) async => jsonResponse({}, statusCode: 204),
        });
        fhirClient = FhirClient(base: base, httpClient: httpClient);
        final service = PatientListService(client: fhirClient);

        await expectLater(
          service.deleteList(listId: 'l1'),
          completes,
        );
      });
    });

    group('addPatientToList', () {
      test('adds patient reference to list entries', () async {
        final existing = buildFhirList(
          id: 'l1',
          title: 'My List',
          patientIds: ['p1'],
        );

        final httpClient = fakeHttpClient({
          '/List/l1': (req) async {
            if (req.method == 'GET') {
              return jsonResponse(existing.toJson());
            }
            // PUT — verify p2 was added
            final body = jsonDecode(req.body) as Map<String, dynamic>;
            final entries = body['entry'] as List;
            expect(entries, hasLength(2));
            final refs = entries
                .cast<Map<String, dynamic>>()
                .map((e) => (e['item'] as Map<String, dynamic>)['reference'])
                .toList();
            expect(refs, contains('Patient/p1'));
            expect(refs, contains('Patient/p2'));
            return jsonResponse(body);
          },
        });
        fhirClient = FhirClient(base: base, httpClient: httpClient);
        final service = PatientListService(client: fhirClient);

        final result = await service.addPatientToList(
          listId: 'l1',
          patientId: 'p2',
        );

        expect(result.entry, hasLength(2));
      });

      test('does not add duplicate patient', () async {
        final existing = buildFhirList(
          id: 'l1',
          title: 'My List',
          patientIds: ['p1'],
        );

        final httpClient = fakeHttpClient({
          '/List/l1': (req) async {
            if (req.method == 'GET') {
              return jsonResponse(existing.toJson());
            }
            final body = jsonDecode(req.body) as Map<String, dynamic>;
            final entries = body['entry'] as List;
            // Should still be 1 — no duplicate added.
            expect(entries, hasLength(1));
            return jsonResponse(body);
          },
        });
        fhirClient = FhirClient(base: base, httpClient: httpClient);
        final service = PatientListService(client: fhirClient);

        final result = await service.addPatientToList(
          listId: 'l1',
          patientId: 'p1',
        );

        expect(result.entry, hasLength(1));
      });
    });

    group('removePatientFromList', () {
      test('removes patient reference from list entries', () async {
        final existing = buildFhirList(
          id: 'l1',
          title: 'My List',
          patientIds: ['p1', 'p2', 'p3'],
        );

        final httpClient = fakeHttpClient({
          '/List/l1': (req) async {
            if (req.method == 'GET') {
              return jsonResponse(existing.toJson());
            }
            final body = jsonDecode(req.body) as Map<String, dynamic>;
            final entries = body['entry'] as List;
            expect(entries, hasLength(2));
            final refs = entries
                .cast<Map<String, dynamic>>()
                .map((e) => (e['item'] as Map<String, dynamic>)['reference'])
                .toList();
            expect(refs, contains('Patient/p1'));
            expect(refs, contains('Patient/p3'));
            expect(refs, isNot(contains('Patient/p2')));
            return jsonResponse(body);
          },
        });
        fhirClient = FhirClient(base: base, httpClient: httpClient);
        final service = PatientListService(client: fhirClient);

        final result = await service.removePatientFromList(
          listId: 'l1',
          patientId: 'p2',
        );

        expect(result.entry, hasLength(2));
      });
    });
  });
}
