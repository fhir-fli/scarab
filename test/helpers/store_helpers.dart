import 'package:drift/native.dart';
import 'package:fhir_r4/fhir_r4.dart';
import 'package:fhirant_db/fhirant_db.dart' show FhirAntDb;
import 'package:flutter_test/flutter_test.dart';
import 'package:scarab/core/fhir/fhir_store.dart';

/// A real store in memory, the same `FhirAntDb` the app opens on the device,
/// holding [seed]. Closed in tearDown.
///
/// Tests run against the store itself rather than a mock of it, so a search
/// parameter the store does not index, or a reference written in a form it
/// does not match, fails here instead of on a phone.
Future<FhirStore> memoryStore({List<Resource> seed = const []}) async {
  final db = FhirAntDb(NativeDatabase.memory());
  await db.initialize();
  addTearDown(db.close);
  final store = FhirStore(db);
  for (final resource in seed) {
    await store.create(resource);
  }
  return store;
}

/// A store that counts its reads, for tests of caching.
class CountingStore extends FhirStore {
  CountingStore(super.db);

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
  FailingStore(super.db);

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
