// Screens follow the store (Grey 2026-12-23): a record written to the store
// beneath the screens, as a sync or live updates write it, reaches the
// providers that show it with nothing told; a write that changes nothing a
// provider shows leaves its value as it was, so nothing redraws.
import 'package:drift/native.dart';
import 'package:fhir_r4/fhir_r4.dart';
import 'package:fhirant_db/fhirant_db.dart' show FhirAntDb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;
import 'package:flutter_test/flutter_test.dart';
import 'package:scarab/core/fhir/fhir_store.dart';
import 'package:scarab/core/fhir/patient_facts.dart';
import 'package:scarab/features/chart/allergy_record.dart';
import 'package:scarab/features/chart/chart_data.dart';
import 'package:scarab/shared/providers/patient_list_providers.dart';
import 'package:scarab/shared/providers/store_provider.dart';

import '../../../helpers/helpers.dart';

/// A store that, when [during] is set, runs it once inside the next read:
/// after the record is read and before the read returns, as a sync write
/// landing while a screen reads.
class _MidReadStore extends FhirStore {
  _MidReadStore({required super.device})
    : super(
        personId: testPersonId,
        access: clinicianAccess,
        onRefused: (_) {},
      );

  Future<void> Function()? during;

  /// When set, the next read fails.
  bool failNext = false;

  @override
  Future<Resource?> read({
    required String resourceType,
    required String id,
  }) async {
    if (failNext) {
      failNext = false;
      throw StateError('a read that fails once');
    }
    final found = await super.read(resourceType: resourceType, id: id);
    final then = during;
    during = null;
    if (then != null) await then();
    return found;
  }
}

String? _family(Patient? p) => p?.name?.first.family?.valueString;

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
    final allergies = _values<AllergyRecord>(c, allergyRecordProvider('p1'));
    final patients = _values<List<PatientFacts>>(c, allPatientsProvider);
    expect((await c.read(allergyRecordProvider('p1').future)).active, isEmpty);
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
    expect(
      [for (final a in allergies.single.active) a.id?.valueString],
      ['a1'],
    );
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

  // The patient list is read as stored text and decoded on another isolate
  // (FhirStore.searchText, buildPatientList), which reports each record
  // read as a search does (foundLine): a new version must still reach it.
  test(
    'the patient list, read as text: one patient changed shows changed',
    () async {
      final device = await memoryDevice();
      final store = await memoryStore(
        device: device,
        seed: [
          buildPatient(id: 'p1', family: 'Akello'),
          buildPatient(id: 'p2', family: 'Opio'),
        ],
      );
      final c = createContainer(
        overrides: [fhirStoreProvider.overrideWithValue(store)],
      );
      final seen = _values<List<PatientFacts>>(c, allPatientsProvider);
      await c.read(allPatientsProvider.future);

      await device.update(buildPatient(id: 'p1', family: 'Akello-Okot'));
      await eventually(() => seen.isNotEmpty);
      expect(
        [for (final p in seen.last) p.name],
        containsAll([contains('Akello-Okot'), contains('Opio')]),
      );
    },
  );

  test(
    "the patient list, read as text: a caregiver's new name shows",
    () async {
      final device = await memoryDevice();
      final carer = RelatedPerson(
        id: 'c1'.toFhirId,
        patient: Reference(reference: 'Patient/p1'.toFhirString),
        name: [HumanName(family: 'Lakwo'.toFhirString)],
      );
      final store = await memoryStore(
        device: device,
        seed: [
          buildPatient(id: 'p1', family: 'Akello'),
          carer,
        ],
      );
      final c = createContainer(
        overrides: [fhirStoreProvider.overrideWithValue(store)],
      );
      final seen = _values<List<PatientFacts>>(c, allPatientsProvider);
      expect(
        (await c.read(allPatientsProvider.future)).single.caregivers,
        [contains('Lakwo')],
      );

      await device.update(
        carer.copyWith(name: [HumanName(family: 'Lakwo-Oryema'.toFhirString)]),
      );
      await eventually(() => seen.isNotEmpty);
      expect(seen.last.single.caregivers, [contains('Lakwo-Oryema')]);
    },
  );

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

  // Found by review 2026-12-24: a change told while a build was still
  // reading was dropped, because the build did not yet know which types it
  // read.
  test(
    'a write while the first read is running still reaches the value',
    () async {
      final device = await memoryDevice();
      await device.create(buildPatient(id: 'p1', family: 'Akello'));
      final store = _MidReadStore(device: device)
        ..during = () async {
          await device.update(buildPatient(id: 'p1', family: 'Akello-Okot'));
          await Future<void>.delayed(const Duration(milliseconds: 200));
        };
      final c = createContainer(
        overrides: [fhirStoreProvider.overrideWithValue(store)],
      )..listen(chartPatientProvider('p1'), (_, _) {});
      expect(
        _family(await c.read(chartPatientProvider('p1').future)),
        'Akello',
      );
      await eventually(
        () =>
            _family(c.read(chartPatientProvider('p1')).value) == 'Akello-Okot',
      );
    },
  );

  // Found by review 2026-12-24: on a rebuild, a read again could start
  // beside the build's own read, and the build's older value then
  // overwrote the newer one.
  test('a write while a rebuild reads: the newer record stays', () async {
    final device = await memoryDevice();
    await device.create(buildPatient(id: 'p1', family: 'Akello'));
    final store = _MidReadStore(device: device);
    final c = createContainer(
      overrides: [fhirStoreProvider.overrideWithValue(store)],
    )..listen(chartPatientProvider('p1'), (_, _) {});
    await c.read(chartPatientProvider('p1').future);

    store.during = () async {
      await device.update(buildPatient(id: 'p1', family: 'Akello-Okot'));
      await Future<void>.delayed(const Duration(milliseconds: 200));
    };
    c.invalidate(chartPatientProvider('p1'));
    await c.read(chartPatientProvider('p1').future);
    await eventually(
      () => _family(c.read(chartPatientProvider('p1')).value) == 'Akello-Okot',
    );
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(_family(c.read(chartPatientProvider('p1')).value), 'Akello-Okot');
  });

  // Found by review 2026-12-24: after a failed read again, a read that
  // worked but read the same as before the failure was not shown.
  test('after a read again fails, the next one that works is shown', () async {
    final device = await memoryDevice();
    await device.create(buildPatient(id: 'p1', family: 'Akello'));
    final store = _MidReadStore(device: device);
    final c = createContainer(
      overrides: [fhirStoreProvider.overrideWithValue(store)],
    )..listen(chartPatientProvider('p1'), (_, _) {});
    await c.read(chartPatientProvider('p1').future);

    store.failNext = true;
    await device.create(buildPatient(id: 'p2'));
    await eventually(() => c.read(chartPatientProvider('p1')).hasError);

    await device.create(buildPatient(id: 'p3'));
    await eventually(() => !c.read(chartPatientProvider('p1')).hasError);
    expect(_family(c.read(chartPatientProvider('p1')).value), 'Akello');
  });

  test('a patient a sync takes off the phone leaves the patient list with '
      'nothing told', () async {
    // fhirant takes off what nobody on the phone may read any more
    // (FhirAntDb.removeLocally, #219), and from #222 tells the store's
    // tables it emptied; before, it told nothing and the list kept them.
    final db = FhirAntDb(NativeDatabase.memory());
    await db.initialize();
    final device = DeviceStore(db);
    addTearDown(device.close);
    final store = await memoryStore(
      device: device,
      seed: [
        buildPatient(),
        buildPatient(id: 'taken-off', family: 'Okot'),
      ],
    );
    final c = createContainer(
      overrides: [fhirStoreProvider.overrideWithValue(store)],
    );
    final seen = _values<List<PatientFacts>>(c, allPatientsProvider);
    expect(await c.read(allPatientsProvider.future), hasLength(2));

    await db.removeLocally(['Patient/taken-off']);
    await eventually(() => seen.isNotEmpty && seen.last.length == 1);
    expect([for (final p in seen.last) p.id], ['test-patient-1']);
  });
}
