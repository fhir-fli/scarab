import 'package:fhir_r4/fhir_r4.dart';
import 'package:fhir_r4_at_rest/fhir_r4_at_rest.dart';
import 'package:scarab/core/fhir/fhir_client.dart';
import 'package:scarab/core/fhir/fhir_extensions.dart';

/// Service for CRUD operations on FHIR List resources
/// used as patient lists in Scarab.
class PatientListService {
  const PatientListService({required this.client});

  final FhirClient client;

  static const _listTypeSystem = 'http://scarab.dev/list-type';
  static const _listTypeCode = 'patient-list';

  /// Fetch all patient lists owned by the given practitioner.
  Future<List<FhirList>> fetchLists({
    required String practitionerId,
  }) async {
    final params = RestfulParameters()
      ..add('code', '$_listTypeSystem|$_listTypeCode')
      ..add('source', 'Practitioner/$practitionerId');

    final bundle = await client.search(
      resourceType: 'List',
      parameters: params,
    );

    return bundle.resources<FhirList>();
  }

  /// Create a new empty patient list.
  Future<FhirList> createList({
    required String name,
    required String practitionerId,
  }) async {
    final list = FhirList(
      status: ListStatus('current'),
      mode: ListMode('working'),
      title: FhirString(name),
      code: CodeableConcept(
        coding: [
          Coding(
            system: FhirUri(_listTypeSystem),
            code: FhirCode(_listTypeCode),
          ),
        ],
      ),
      source: Reference(
        reference: FhirString('Practitioner/$practitionerId'),
      ),
    );

    final result = await client.create(
      resourceType: 'List',
      resource: list,
    );
    return result as FhirList;
  }

  /// Rename an existing list.
  Future<FhirList> renameList({
    required String listId,
    required String newName,
  }) async {
    final existing =
        await client.read(
              resourceType: 'List',
              id: listId,
            )
            as FhirList;

    final updated = existing.copyWith(title: FhirString(newName));

    final result = await client.update(
      resourceType: 'List',
      id: listId,
      resource: updated,
    );
    return result as FhirList;
  }

  /// Delete a list.
  Future<void> deleteList({required String listId}) async {
    await client.delete(resourceType: 'List', id: listId);
  }

  /// Add a patient to a list. No-op if already present.
  Future<FhirList> addPatientToList({
    required String listId,
    required String patientId,
  }) async {
    final existing =
        await client.read(
              resourceType: 'List',
              id: listId,
            )
            as FhirList;

    final ref = 'Patient/$patientId';
    final entries = existing.entry ?? [];

    // Check for duplicate.
    final alreadyPresent = entries.any(
      (e) => e.item.reference?.valueString == ref,
    );
    if (alreadyPresent) {
      // Return as-is — update to keep server in sync.
      final result = await client.update(
        resourceType: 'List',
        id: listId,
        resource: existing,
      );
      return result as FhirList;
    }

    final newEntry = ListEntry(
      item: Reference(reference: FhirString(ref)),
    );
    final updated = existing.copyWith(
      entry: [...entries, newEntry],
    );

    final result = await client.update(
      resourceType: 'List',
      id: listId,
      resource: updated,
    );
    return result as FhirList;
  }

  /// Remove a patient from a list.
  Future<FhirList> removePatientFromList({
    required String listId,
    required String patientId,
  }) async {
    final existing =
        await client.read(
              resourceType: 'List',
              id: listId,
            )
            as FhirList;

    final ref = 'Patient/$patientId';
    final entries = (existing.entry ?? [])
        .where((e) => e.item.reference?.valueString != ref)
        .toList();

    final updated = existing.copyWith(entry: entries);

    final result = await client.update(
      resourceType: 'List',
      id: listId,
      resource: updated,
    );
    return result as FhirList;
  }
}
