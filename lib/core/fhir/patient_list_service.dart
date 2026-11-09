import 'package:fhir_r4/fhir_r4.dart';
import 'package:scarab/core/fhir/fhir_store.dart';

/// Service for CRUD operations on FHIR List resources
/// used as patient lists in Scarab.
class PatientListService {
  const PatientListService({required this.store});

  final FhirStore store;

  static const _listTypeSystem = 'http://scarab.dev/list-type';
  static const _listTypeCode = 'patient-list';

  /// Fetch all patient lists owned by the given practitioner.
  Future<List<FhirList>> fetchLists({
    required String practitionerId,
  }) async {
    final found = await store.search(
      resourceType: 'List',
      parameters: {
        'code': ['$_listTypeSystem|$_listTypeCode'],
        'source': ['Practitioner/$practitionerId'],
      },
    );
    return found.whereType<FhirList>().toList();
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

    return await store.create(list) as FhirList;
  }

  /// Rename an existing list.
  Future<FhirList> renameList({
    required String listId,
    required String newName,
  }) async {
    final existing = await _list(listId);

    final updated = existing.copyWith(title: FhirString(newName));

    return await store.update(updated) as FhirList;
  }

  /// Delete a list.
  Future<void> deleteList({required String listId}) async {
    await store.delete(resourceType: 'List', id: listId);
  }

  /// Add a patient to a list. No-op if already present.
  Future<FhirList> addPatientToList({
    required String listId,
    required String patientId,
  }) async {
    final existing = await _list(listId);

    final ref = 'Patient/$patientId';
    final entries = existing.entry ?? [];

    // Check for duplicate.
    final alreadyPresent = entries.any(
      (e) => e.item.reference?.valueString == ref,
    );
    // Already there: nothing changes, so no new version is written.
    if (alreadyPresent) return existing;

    final newEntry = ListEntry(
      item: Reference(reference: FhirString(ref)),
    );
    final updated = existing.copyWith(
      entry: [...entries, newEntry],
    );

    return await store.update(updated) as FhirList;
  }

  /// Remove a patient from a list.
  Future<FhirList> removePatientFromList({
    required String listId,
    required String patientId,
  }) async {
    final existing = await _list(listId);

    final ref = 'Patient/$patientId';
    final entries = (existing.entry ?? [])
        .where((e) => e.item.reference?.valueString != ref)
        .toList();

    final updated = existing.copyWith(entry: entries);

    return await store.update(updated) as FhirList;
  }

  Future<FhirList> _list(String listId) async {
    final found = await store.read(resourceType: 'List', id: listId);
    if (found is! FhirList) {
      throw StateError('No patient list with id $listId');
    }
    return found;
  }
}
