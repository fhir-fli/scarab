// Who saved each version: a phone's sync sends each version up as the
// person who saved it, and holds back one with no person (fhirant
// MainServerSync.startAsPeople: "who saved it is not recorded on this
// phone"). Every write a person makes is recorded as theirs; the sign-in
// log, which sync never sends, and the demo patient are recorded as no
// one's.

import 'package:fhir_r4/fhir_r4.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scarab/core/fhir/demo_patient.dart';
import 'package:scarab/core/fhir/fhir_store.dart';
import 'package:scarab/core/security/session.dart';

import '../../../helpers/helpers.dart';

const _okello = 'urn:uuid:00000000-0000-4000-8000-000000000002';

Patient _patient(String id, [String family = 'Akello']) => Patient(
  id: FhirId(id),
  name: [HumanName(family: FhirString(family))],
);

/// Version id to person, for the record [key] (`Type/id`).
Future<Map<String, String>> _savers(DeviceStore device, String key) async =>
    (await device.saversForTest([key]))[key] ?? const {};

SessionController _ctl(ProviderContainer c) => c.read(sessionProvider.notifier);

SessionUnlocked _in(ProviderContainer c) =>
    c.read(sessionProvider) as SessionUnlocked;

DeviceStore _deviceOf(ProviderContainer c) => switch (c.read(sessionProvider)) {
  SessionUnlocked(:final deviceStore) => deviceStore,
  SessionRecovering(:final deviceStore) => deviceStore,
  final s => throw StateError('no open store: $s'),
};

Future<(ProviderContainer, String)> _phone(SessionRig rig) async {
  final c = rig.container();
  await _ctl(c).start();
  await _ctl(
    c,
  ).createFirstAccount(work: clinicianWork, name: 'Achieng', pin: goodPin);
  final code = _in(c).recoveryCode!;
  await _ctl(c).recoveryCodeRecorded();
  return (c, code);
}

void main() {
  group("a person's store", () {
    test('records them as saving each version they create, update and '
        'delete', () async {
      final device = await memoryDevice();
      final store = await memoryStore(device: device);
      // A problem, not a patient: no person on a phone deletes a patient
      // (fhirant #214); a clinician creates, changes and deletes problems.
      Condition problem(String text) => Condition(
        id: FhirId('c1'),
        subject: Reference(reference: FhirString('Patient/p1')),
        code: CodeableConcept(text: FhirString(text)),
      );
      await store.create(problem('Malaria'));
      await store.update(problem('Malaria, severe'));
      await store.delete(resourceType: 'Condition', id: 'c1');
      expect(await _savers(device, 'Condition/c1'), {
        '1': testPersonId,
        '2': testPersonId,
        '3': testPersonId,
      });
    });

    test('records them as saving each record of a registration', () async {
      final device = await memoryDevice();
      final store = await memoryStore(device: device);
      expect(await store.createAll([_patient('p1'), _patient('p2')]), isTrue);
      expect(await _savers(device, 'Patient/p1'), {'1': testPersonId});
      expect(await _savers(device, 'Patient/p2'), {'1': testPersonId});
    });

    test('two people on one phone: each version is the one who saved '
        'it', () async {
      final device = await memoryDevice();
      final achieng = await memoryStore(device: device);
      final okello = await memoryStore(device: device, personId: _okello);
      await achieng.create(_patient('p1'));
      await okello.update(_patient('p1', 'Okot'));
      expect(await _savers(device, 'Patient/p1'), {
        '1': testPersonId,
        '2': _okello,
      });
    });

    // A List's Dart class is FhirList, its resource type "List". The saver
    // is found by the resource type, as sync looks it up; fhirant before
    // d49615d (#218) recorded it under the class name, so a patient list
    // saved on a phone was never sent up.
    test('records them as saving a patient list, under its resource '
        'type', () async {
      final device = await memoryDevice();
      final store = await memoryStore(device: device);
      FhirList list(String title) => FhirList(
        id: FhirId('l1'),
        status: ListStatus.current,
        mode: ListMode.working,
        title: FhirString(title),
      );
      await store.create(list('Ward 3'));
      await store.update(list('Ward 3, beds 1 to 12'));
      expect(await _savers(device, 'List/l1'), {
        '1': testPersonId,
        '2': testPersonId,
      });
    });

    test("a write outside a person's store is no one's", () async {
      final device = await memoryDevice();
      await device.create(_patient('p1'));
      expect(await _savers(device, 'Patient/p1'), isEmpty);
    });
  });

  group('the session', () {
    test('first setup: the new person saves their own Practitioner; the '
        "sign-in log is no one's", () async {
      final rig = await SessionRig.create();
      final (c, _) = await _phone(rig);
      final me = _in(c).account;
      final device = _deviceOf(c);
      expect(await _savers(device, 'Practitioner/${me.practitionerId}'), {
        '1': me.personId,
      });
      final logged = await device.search(resourceType: 'AuditEvent');
      expect(logged, isNotEmpty);
      final keys = [for (final e in logged) 'AuditEvent/${e.id!.valueString}'];
      expect(await device.saversForTest(keys), isEmpty);
    });

    test('a person added is saved by the one who added them', () async {
      final rig = await SessionRig.create();
      final (c, _) = await _phone(rig);
      final achieng = _in(c).account;
      final okello =
          await _ctl(
            c,
          ).addAccount(
            confirmPin: goodPin,
            work: clinicianWork,
            name: 'Okello',
            pin: otherPin,
          );
      expect(
        await _savers(_deviceOf(c), 'Practitioner/${okello.practitionerId}'),
        {'1': achieng.personId},
      );
    });

    test('a person added with the recovery code saves their own '
        'Practitioner', () async {
      final rig = await SessionRig.create();
      final (c, code) = await _phone(rig);
      await _ctl(c).lock();
      await _ctl(c).recover(code);
      await _ctl(c).recoveryCodeRecorded();
      await _ctl(
        c,
      ).recoveryAddAccount(name: 'Okello', pin: otherPin, work: clinicianWork);
      final okello = (await rig.registry.read()).singleWhere(
        (a) => a.name == 'Okello',
      );
      expect(
        await _savers(_deviceOf(c), 'Practitioner/${okello.practitionerId}'),
        {'1': okello.personId},
      );
    });

    test("a screen's write is saved by whoever is signed in", () async {
      final rig = await SessionRig.create();
      final (c, _) = await _phone(rig);
      final achieng = _in(c).account;
      final okello =
          await _ctl(
            c,
          ).addAccount(
            confirmPin: goodPin,
            work: clinicianWork,
            name: 'Okello',
            pin: otherPin,
          );
      await _in(c).store.create(_patient('p1'));
      await _ctl(c).lock();
      await _ctl(c).unlock(accountId: okello.id, pin: otherPin);
      await _in(c).store.update(_patient('p1', 'Okot'));
      expect(await _savers(_deviceOf(c), 'Patient/p1'), {
        '1': achieng.personId,
        '2': okello.personId,
      });
    });
  });

  test("the demo patient is no one's: it is never sent up", () async {
    final device = await memoryDevice();
    await loadDemoPatient(
      device,
      '{"resourceType":"Bundle","type":"collection","entry":'
      '[{"resource":{"resourceType":"Patient","id":"demo"}}]}',
    );
    expect(await _savers(device, 'Patient/demo'), isEmpty);
  });
}
