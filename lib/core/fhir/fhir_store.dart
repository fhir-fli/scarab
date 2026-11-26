import 'package:fhir_r4/fhir_r4.dart';
import 'package:fhirant_db/fhirant_db.dart' show FhirAntDb;

/// The device's FHIR record: every read and write scarab makes.
///
/// The store on the device is the record (bumblebee ARCHITECTURE §1: "the
/// device is a complete system"; §2: the local store is `fhir_r4_db` with
/// SQLCipher, as in fhirant). Scarab reads and writes it in the same
/// process, with no HTTP between the screens and the data, so a visit works
/// with no network at all. A server and other devices are reached later, by
/// sync, never on the path of a screen.
///
/// The store is fhirant's own (`FhirAntDb`), so its schema, search index and
/// history are the ones the fhirant server runs on, and the server can be
/// switched on over the same file.
class FhirStore {
  FhirStore(this.db);

  final FhirAntDb db;

  /// The resource of [resourceType] with [id], or null when there is none.
  Future<Resource?> read({
    required String resourceType,
    required String id,
  }) => db.getResource(_type(resourceType), id);

  /// The resources of [resourceType] matching [parameters].
  ///
  /// [parameters] are FHIR search parameters as a client would send them,
  /// name to values (R4B search.html): repeated names AND, a comma inside a
  /// value ORs. [sort] takes `_sort` keys (`-date`); [count] is `_count`.
  Future<List<Resource>> search({
    required String resourceType,
    Map<String, List<String>> parameters = const {},
    List<String>? sort,
    int? count,
  }) => db.search(
    resourceType: _type(resourceType),
    searchParameters: parameters,
    sort: sort,
    count: count,
  );

  /// Stores [resource] as a new record and returns it as stored.
  ///
  /// The id is made here, on the device, when the resource has none: a
  /// random UUID that never changes, so there is no temporary id to rewrite
  /// at sync (bumblebee ARCHITECTURE §3 item 1, ADR-004). The store assigns the
  /// version and `meta.lastUpdated`.
  Future<Resource> create(Resource resource) => db.saveResource(resource);

  /// Stores [resource] as the next version of the record with its id.
  ///
  /// An AuditEvent is never changed or deleted: HL7 EHR-S FM TI.2.2.1-01,
  /// "manage each Audit Log entry as a persistent, indelible (unalterable)
  /// data object including all metadata" (package read 2026-11-25).
  Future<Resource> update(Resource resource) {
    _refuseAudit(resource.resourceType.toString());
    if (resource.id?.valueString == null) {
      throw ArgumentError.value(resource, 'resource', 'has no id to update');
    }
    return db.saveResource(resource);
  }

  /// Deletes the record; its versions stay in history. False when there was
  /// nothing to delete.
  Future<bool> delete({
    required String resourceType,
    required String id,
  }) {
    _refuseAudit(resourceType);
    return db.deleteResource(_type(resourceType), id);
  }

  static void _refuseAudit(String resourceType) {
    if (resourceType == 'AuditEvent' ||
        resourceType == R4ResourceType.AuditEvent.toString()) {
      throw StateError('An AuditEvent is never changed or deleted');
    }
  }

  static R4ResourceType _type(String name) =>
      R4ResourceType.fromString(name) ??
      (throw ArgumentError.value(name, 'resourceType', 'not an R4 type'));
}
