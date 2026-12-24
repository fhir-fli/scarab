// Screens follow the store (Grey 2026-12-23): a record written to the store
// beneath the screens, as a sync or live updates write it, reaches the
// providers that show it with nothing told; a write that changes nothing a
// provider shows leaves its value as it was, so nothing redraws.
import 'package:fhir_r4/fhir_r4.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;
import 'package:flutter_test/flutter_test.dart';
import 'package:scarab/core/fhir/patient_facts.dart';
import 'package:scarab/features/chart/chart_data.dart';
import 'package:scarab/shared/providers/patient_list_providers.dart';
import 'package:scarab/shared/providers/store_provider.dart';

import '../../../helpers/helpers.dart';

/// Every value [provider] took after the first, as they come.
List<T> _values<T>(
  ProviderContainer c,
  ProviderListenable<AsyncValue<T>> provider,
) {
  final seen = <T>[];
  var first = true;
  c.listen<AsyncValue<T>>(provider, (_, next) {
    if (next case AsyncData(:final value)) {
      if (first) {
        first = false;
      } else {
        seen.add(value);
      }
    }
  });
  return seen;
}

void main() {
  test('a patient written beneath the screens, as sync writes, reaches the '
      'patient list with nothing told', () async {
    final device = await memoryDevice();
    final store = await memoryStore(device: device, seed: [buildPatient()]);
    final c = createContainer(
      overrides: [fhirStoreProvider.overrideWithValue(store)],
    );
    final seen = _values<List<PatientFacts>>(c, allPatientsProvider);
    expect(await c.read(allPatientsProvider.future), hasLength(1));

    await device.create(buildPatient(id: 'from-sync', family: 'Okot'));
    await eventually(() => seen.isNotEmpty && seen.last.length == 2);
    expect(
      [for (final p in seen.last) p.id],
      containsAll(['test-patient-1', 'from-sync']),
    );
  });

  test('an open chart follows the store: an allergy for this patient shows; '
      'one for another patient, and a write of another kind, change nothing '
      'here', () async {
    final device = await memoryDevice();
    final store = await memoryStore(
      device: device,
      seed: [
        buildPatient(id: 'p1'),
        buildPatient(id: 'p2'),
      ],
    );
    final c = createContainer(
      overrides: [fhirStoreProvider.overrideWithValue(store)],
    );
    final allergies = _values<List<AllergyIntolerance>>(
      c,
      allergiesProvider('p1'),
    );
    final patients = _values<List<PatientFacts>>(c, allPatientsProvider);
    expect(await c.read(allergiesProvider('p1').future), isEmpty);
    expect(await c.read(allPatientsProvider.future), hasLength(2));

    // Another patient's allergy: read again, the same, so no new value.
    await device.create(buildAllergy(id: 'a2', patientId: 'p2'));
    // A write of another kind.
    await device.create(buildMedicationRequest(id: 'm1', patientId: 'p1'));
    await pumpEventQueue(times: 50);
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(allergies, isEmpty);
    expect(patients, isEmpty);

    // This patient's allergy: one new value, with it.
    await device.create(buildAllergy(id: 'a1', patientId: 'p1'));
    await eventually(() => allergies.isNotEmpty);
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(allergies, hasLength(1));
    expect([for (final a in allergies.single) a.id?.valueString], ['a1']);
    expect(patients, isEmpty);
  });

  test('a changed patient shows changed: same id, new version', () async {
    final device = await memoryDevice();
    final store = await memoryStore(
      device: device,
      seed: [buildPatient(id: 'p1', family: 'Akello')],
    );
    final c = createContainer(
      overrides: [fhirStoreProvider.overrideWithValue(store)],
    );
    final seen = _values<Patient>(c, chartPatientProvider('p1'));
    await c.read(chartPatientProvider('p1').future);

    await device.update(buildPatient(id: 'p1', family: 'Akello-Okot'));
    await eventually(() => seen.isNotEmpty);
    expect(seen.last.name?.first.family?.valueString, 'Akello-Okot');
  });

  test('a write of a type a provider never read does not make it read '
      'again: its own reads being logged cannot wake it', () async {
    final device = await memoryDevice();
    await device.create(buildPatient(id: 'p1'));
    final store = CountingStore(device: device);
    final c = createContainer(
      overrides: [fhirStoreProvider.overrideWithValue(store)],
    );
    final seen = _values<Patient>(c, chartPatientProvider('p1'));
    await c.read(chartPatientProvider('p1').future);
    expect(store.reads, ['Patient/p1']);

    // A log entry, as a read being logged writes, and another kind.
    await device.create(
      AuditEvent(
        type: Coding(code: FhirCode('rest')),
        recorded: FhirInstant.fromDateTime(DateTime.utc(2026, 12, 23)),
        agent: [AuditEventAgent(requestor: FhirBoolean(true))],
        source: AuditEventSource(
          observer: Reference(reference: FhirString('Device/phone')),
        ),
      ),
    );
    await device.create(buildMedicationRequest(id: 'm1', patientId: 'p1'));
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(store.reads, ['Patient/p1']);

    // Another patient: a Patient changed, so it reads again; p1 reads the
    // same, so no new value.
    await device.create(buildPatient(id: 'p2'));
    await eventually(() => store.reads.length == 2);
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(seen, isEmpty);
  });
}
