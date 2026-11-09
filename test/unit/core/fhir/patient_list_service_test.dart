import 'package:fhir_r4/fhir_r4.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scarab/core/fhir/patient_list_service.dart';

import '../../../helpers/helpers.dart';

void main() {
  List<String?> refs(FhirList list) =>
      (list.entry ?? []).map((e) => e.item.reference?.valueString).toList();

  group('PatientListService', () {
    group('fetchLists', () {
      test("returns the practitioner's patient lists only", () async {
        final store = await memoryStore(
          seed: [
            buildFhirList(
              id: 'l1',
              title: 'Monday Clinic',
              sourceReference: 'Practitioner/pr1',
              patientIds: ['p1', 'p2'],
            ),
            buildFhirList(
              id: 'l2',
              title: 'Follow-ups',
              sourceReference: 'Practitioner/pr1',
              patientIds: ['p3'],
            ),
            buildFhirList(
              id: 'l3',
              title: "Someone else's",
              sourceReference: 'Practitioner/pr2',
            ),
            // A List from pr1 that is not a scarab patient list.
            FhirList(
              id: FhirString('l4'),
              status: ListStatus('current'),
              mode: ListMode('working'),
              title: FhirString('Not a patient list'),
              source: Reference(reference: FhirString('Practitioner/pr1')),
            ),
          ],
        );
        final service = PatientListService(store: store);

        final lists = await service.fetchLists(practitionerId: 'pr1');

        expect(
          lists.map((l) => l.title?.valueString).toList()..sort(),
          ['Follow-ups', 'Monday Clinic'],
        );
      });

      test('returns empty list when user has no lists', () async {
        final service = PatientListService(store: await memoryStore());

        final lists = await service.fetchLists(practitionerId: 'pr1');

        expect(lists, isEmpty);
      });
    });

    group('createList', () {
      test('stores a current, working patient list with a new id', () async {
        final store = await memoryStore();
        final service = PatientListService(store: store);

        final result = await service.createList(
          name: 'New List',
          practitionerId: 'pr1',
        );

        expect(result.title?.valueString, 'New List');
        final id = result.id?.valueString;
        expect(id, isNotNull);
        final stored =
            await store.read(resourceType: 'List', id: id!) as FhirList?;
        expect(stored?.status.valueString, 'current');
        expect(stored?.mode.valueString, 'working');
        expect(stored?.source?.reference?.valueString, 'Practitioner/pr1');
      });

      test('the new list is found by fetchLists', () async {
        final service = PatientListService(store: await memoryStore());

        await service.createList(name: 'New List', practitionerId: 'pr1');

        final lists = await service.fetchLists(practitionerId: 'pr1');
        expect(lists.single.title?.valueString, 'New List');
      });
    });

    group('renameList', () {
      test('updates the list title as a new version', () async {
        final store = await memoryStore(
          seed: [buildFhirList(id: 'l1', title: 'Old Name')],
        );
        final service = PatientListService(store: store);

        final result = await service.renameList(
          listId: 'l1',
          newName: 'New Name',
        );

        expect(result.title?.valueString, 'New Name');
        expect(result.meta?.versionId?.valueString, '2');
      });

      test('fails when there is no such list', () async {
        final service = PatientListService(store: await memoryStore());

        await expectLater(
          service.renameList(listId: 'missing', newName: 'x'),
          throwsA(isA<StateError>()),
        );
      });
    });

    group('deleteList', () {
      test('removes the list', () async {
        final store = await memoryStore(seed: [buildFhirList(id: 'l1')]);
        final service = PatientListService(store: store);

        await service.deleteList(listId: 'l1');

        expect(await store.read(resourceType: 'List', id: 'l1'), isNull);
      });
    });

    group('addPatientToList', () {
      test('adds patient reference to list entries', () async {
        final store = await memoryStore(
          seed: [
            buildFhirList(id: 'l1', patientIds: ['p1']),
          ],
        );
        final service = PatientListService(store: store);

        final result = await service.addPatientToList(
          listId: 'l1',
          patientId: 'p2',
        );

        expect(refs(result), ['Patient/p1', 'Patient/p2']);
        final stored =
            await store.read(resourceType: 'List', id: 'l1') as FhirList?;
        expect(refs(stored!), ['Patient/p1', 'Patient/p2']);
      });

      test('does not add a duplicate or write a new version', () async {
        final store = await memoryStore(
          seed: [
            buildFhirList(id: 'l1', patientIds: ['p1']),
          ],
        );
        final service = PatientListService(store: store);

        final result = await service.addPatientToList(
          listId: 'l1',
          patientId: 'p1',
        );

        expect(refs(result), ['Patient/p1']);
        final stored =
            await store.read(resourceType: 'List', id: 'l1') as FhirList?;
        expect(stored?.meta?.versionId?.valueString, '1');
      });
    });

    group('removePatientFromList', () {
      test('removes patient reference from list entries', () async {
        final store = await memoryStore(
          seed: [
            buildFhirList(id: 'l1', patientIds: ['p1', 'p2', 'p3']),
          ],
        );
        final service = PatientListService(store: store);

        final result = await service.removePatientFromList(
          listId: 'l1',
          patientId: 'p2',
        );

        expect(refs(result), ['Patient/p1', 'Patient/p3']);
      });
    });
  });
}
