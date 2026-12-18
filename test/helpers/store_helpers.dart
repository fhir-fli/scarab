import 'package:drift/native.dart';
import 'package:fhir_r4/fhir_r4.dart';
import 'package:fhirant_db/fhirant_db.dart' show FhirAntDb;
import 'package:flutter_test/flutter_test.dart';
import 'package:scarab/core/fhir/fhir_store.dart';
import 'package:scarab/core/security/access.dart';
import 'package:scarab/core/security/roles.dart';

/// The person signed in to a test store: every write it makes is saved
/// as theirs (`FhirStore.personId`).
const testPersonId = 'urn:uuid:00000000-0000-4000-8000-000000000001';

/// A real store in memory, the same `FhirAntDb` the app opens on the
/// device, with no checks: what the session itself writes through. Closed
/// in tearDown.
Future<DeviceStore> memoryDevice() async {
  final db = FhirAntDb(NativeDatabase.memory());
  await db.initialize();
  final device = DeviceStore(db);
  addTearDown(device.close);
  return device;
}

/// A clinician's access: what most screen tests run as.
final clinicianAccess = Access.of({ScarabRole.clinician});

/// A real store in memory holding [seed], checked as [access] (a clinician
/// unless given). Each refusal is added to [refusals] when given.
///
/// Tests run against the store itself rather than a mock of it, so a search
/// parameter the store does not index, or a reference written in a form it
/// does not match, fails here instead of on a phone.
Future<FhirStore> memoryStore({
  List<Resource> seed = const [],
  Access? access,
  List<AccessRefused>? refusals,
  DeviceStore? device,
  String personId = testPersonId,
}) async {
  final d = device ?? await memoryDevice();
  for (final resource in seed) {
    await d.create(resource);
  }
  return FhirStore(
    device: d,
    personId: personId,
    access: access ?? clinicianAccess,
    onRefused: refusals?.add ?? (_) {},
  );
}

/// A store that counts its reads, for tests of caching.
class CountingStore extends FhirStore {
  CountingStore({required super.device})
    : super(
        personId: testPersonId,
        access: clinicianAccess,
        onRefused: (_) {},
      );

  final List<String> reads = [];

  @override
  Future<Resource?> read({
    required String resourceType,
    required String id,
  }) {
    reads.add('$resourceType/$id');
    return super.read(resourceType: resourceType, id: id);
  }
}

/// A store whose every call fails, as a store that cannot be opened or
/// read does.
class FailingStore extends FhirStore {
  FailingStore({required super.device})
    : super(
        personId: testPersonId,
        access: clinicianAccess,
        onRefused: (_) {},
      );

  @override
  Future<Resource?> read({
    required String resourceType,
    required String id,
  }) => Future.error(StateError('store failed'));

  @override
  Future<List<Resource>> search({
    required String resourceType,
    Map<String, List<String>> parameters = const {},
    List<String>? sort,
    int? count,
  }) => Future.error(StateError('store failed'));
}
