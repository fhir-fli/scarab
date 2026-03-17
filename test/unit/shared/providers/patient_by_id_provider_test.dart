import 'package:fhir_r4/fhir_r4.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:scarab/shared/providers/auth_provider.dart';
import 'package:scarab/shared/providers/patient_list_providers.dart';

import '../../../helpers/helpers.dart';

void main() {
  late MockFhirClient fhirClient;

  setUp(() {
    fhirClient = MockFhirClient();
  });

  group('patientByIdProvider', () {
    test('fetches and returns patient', () async {
      final patient = buildPatient(id: 'p1', family: 'Smith', given: 'John');
      when(
        () => fhirClient.read(resourceType: 'Patient', id: 'p1'),
      ).thenAnswer((_) async => patient);

      final container = createContainer(
        overrides: [
          fhirClientProvider.overrideWithValue(fhirClient),
        ],
      );

      final result = await container.read(patientByIdProvider('p1').future);
      expect(result, isA<Patient>());
      expect(result.name?.first.family?.valueString, 'Smith');
    });

    test('handles fetch error', () async {
      when(
        () => fhirClient.read(resourceType: 'Patient', id: 'bad-id'),
      ).thenAnswer((_) async => throw Exception('not found'));

      final container = ProviderContainer(
        overrides: [
          fhirClientProvider.overrideWithValue(fhirClient),
        ],
      );
      addTearDown(container.dispose);

      // Wait for the provider to settle by using when() on the AsyncValue.
      AsyncValue<Patient>? settled;
      container.listen(
        patientByIdProvider('bad-id'),
        (_, next) => settled = next,
        fireImmediately: true,
      );

      // Pump the event loop so the async provider resolves.
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);

      expect(settled, isNotNull);
      expect(settled!.error, isA<Exception>());
    });

    test('caches results for same ID', () async {
      final patient = buildPatient(id: 'p1', family: 'Smith');
      when(
        () => fhirClient.read(resourceType: 'Patient', id: 'p1'),
      ).thenAnswer((_) async => patient);

      final container = createContainer(
        overrides: [
          fhirClientProvider.overrideWithValue(fhirClient),
        ],
      );

      await container.read(patientByIdProvider('p1').future);
      await container.read(patientByIdProvider('p1').future);

      // Should only fetch once due to Riverpod caching.
      verify(
        () => fhirClient.read(resourceType: 'Patient', id: 'p1'),
      ).called(1);
    });
  });
}
