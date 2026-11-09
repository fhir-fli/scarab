import 'package:fhir_r4/fhir_r4.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scarab/shared/providers/patient_provider.dart';
import 'package:scarab/shared/providers/store_provider.dart';

import '../../../helpers/helpers.dart';

void main() {
  Future<ProviderContainer> containerOver(List<Resource> seed) async {
    final store = await memoryStore(seed: seed);
    return createContainer(
      overrides: [fhirStoreProvider.overrideWithValue(store)],
    );
  }

  group('CurrentPatientNotifier', () {
    test('build() starts with null', () async {
      final container = await containerOver([]);

      final state = await container.read(currentPatientProvider.future);
      expect(state, isNull);
    });

    test('select() loads the patient from the store', () async {
      final container = await containerOver([buildPatient(id: 'p1')]);

      await container.read(currentPatientProvider.future);
      await container.read(currentPatientProvider.notifier).select('p1');

      final state = container.read(currentPatientProvider);
      expect(state.value, isA<Patient>());
      expect(state.value!.name?.first.family?.valueString, 'Doe');
    });

    test('select() is an error when the store holds no such patient', () async {
      final container = await containerOver([buildPatient(id: 'p1')]);

      await container.read(currentPatientProvider.future);
      await container.read(currentPatientProvider.notifier).select('bad-id');

      final state = container.read(currentPatientProvider);
      expect(state, isA<AsyncError<Patient?>>());
    });

    test('clear() resets to null', () async {
      final container = await containerOver([buildPatient(id: 'p1')]);

      await container.read(currentPatientProvider.future);
      final notifier = container.read(currentPatientProvider.notifier);
      await notifier.select('p1');
      expect(container.read(currentPatientProvider).value, isNotNull);

      notifier.clear();
      expect(container.read(currentPatientProvider).value, isNull);
    });
  });
}
