import 'package:drift/native.dart';
import 'package:fhir_r4/fhir_r4.dart';
import 'package:fhirant_db/fhirant_db.dart' show FhirAntDb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scarab/shared/providers/patient_list_providers.dart';
import 'package:scarab/shared/providers/store_provider.dart';

import '../../../helpers/helpers.dart';

void main() {
  group('patientByIdProvider', () {
    test('reads the patient from the store', () async {
      final store = await memoryStore(
        seed: [buildPatient(id: 'p1', family: 'Smith', given: 'John')],
      );
      final container = createContainer(
        overrides: [fhirStoreProvider.overrideWithValue(store)],
      );

      final result = await container.read(patientByIdProvider('p1').future);
      expect(result, isA<Patient>());
      expect(result.name?.first.family?.valueString, 'Smith');
    });

    test('is an error when the store holds no such patient', () async {
      final store = await memoryStore();
      final container = ProviderContainer(
        overrides: [fhirStoreProvider.overrideWithValue(store)],
      );
      addTearDown(container.dispose);

      await expectLater(
        container.read(patientByIdProvider('bad-id').future),
        throwsA(isA<StateError>()),
      );
    });

    test('reads the store once for the same id', () async {
      final db = FhirAntDb(NativeDatabase.memory());
      await db.initialize();
      addTearDown(db.close);
      final store = CountingStore(db);
      await store.create(buildPatient(id: 'p1', family: 'Smith'));

      final container = createContainer(
        overrides: [fhirStoreProvider.overrideWithValue(store)],
      );

      await container.read(patientByIdProvider('p1').future);
      await container.read(patientByIdProvider('p1').future);

      expect(store.reads, ['Patient/p1']);
    });
  });
}
