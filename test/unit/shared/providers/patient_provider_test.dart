import 'package:fhir_r4/fhir_r4.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:scarab/shared/providers/auth_provider.dart';
import 'package:scarab/shared/providers/patient_provider.dart';

import '../../../helpers/helpers.dart';

void main() {
  late MockFhirClient fhirClient;

  setUp(() {
    fhirClient = MockFhirClient();
  });

  group('CurrentPatientNotifier', () {
    test('build() starts with null', () async {
      final container = createContainer(
        overrides: [
          fhirClientProvider.overrideWithValue(fhirClient),
        ],
      );

      final state = await container.read(currentPatientProvider.future);
      expect(state, isNull);
    });

    test('select() loads patient by ID', () async {
      final patient = buildPatient(id: 'p1', family: 'Doe');
      when(
        () => fhirClient.read(
          resourceType: any(named: 'resourceType'),
          id: any(named: 'id'),
        ),
      ).thenAnswer((_) async => patient);

      final container = createContainer(
        overrides: [
          fhirClientProvider.overrideWithValue(fhirClient),
        ],
      );

      await container.read(currentPatientProvider.future);
      await container.read(currentPatientProvider.notifier).select('p1');

      final state = container.read(currentPatientProvider);
      expect(state.value, isA<Patient>());
      expect(
        state.value!.name?.first.family?.valueString,
        'Doe',
      );
    });

    test('select() sets error on failure', () async {
      when(
        () => fhirClient.read(
          resourceType: any(named: 'resourceType'),
          id: any(named: 'id'),
        ),
      ).thenThrow(Exception('not found'));

      final container = createContainer(
        overrides: [
          fhirClientProvider.overrideWithValue(fhirClient),
        ],
      );

      await container.read(currentPatientProvider.future);
      await container.read(currentPatientProvider.notifier).select('bad-id');

      final state = container.read(currentPatientProvider);
      expect(state, isA<AsyncError<Patient?>>());
    });

    test('clear() resets to null', () async {
      final patient = buildPatient(id: 'p1');
      when(
        () => fhirClient.read(
          resourceType: any(named: 'resourceType'),
          id: any(named: 'id'),
        ),
      ).thenAnswer((_) async => patient);

      final container = createContainer(
        overrides: [
          fhirClientProvider.overrideWithValue(fhirClient),
        ],
      );

      await container.read(currentPatientProvider.future);
      final notifier = container.read(currentPatientProvider.notifier);
      await notifier.select('p1');
      expect(container.read(currentPatientProvider).value, isNotNull);

      notifier.clear();
      expect(container.read(currentPatientProvider).value, isNull);
    });
  });
}
