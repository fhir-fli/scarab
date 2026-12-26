// The Sync page's rows and the sync words' rule (UI-EVIDENCE §16a), with
// a real fhirant main server in this process: "Synced" only when nothing
// on the phone is waiting, whoever saved it; another person's change is
// listed, by who saved it, only to someone who could open that kind of
// record in the chart; the rest are a count with no patient and no kind
// (HIPAA session 2026-12-19); the network coming back runs a sync.

import 'package:fhir_r4/fhir_r4.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scarab/core/security/chart_audit.dart';
import 'package:scarab/core/security/roles.dart';
import 'package:scarab/core/security/session.dart';
import 'package:scarab/core/security/sign_in_audit.dart';
import 'package:scarab/features/sync/screens/sync_screen.dart';

import '../../../helpers/helpers.dart';

SessionController _ctl(ProviderContainer c) => c.read(sessionProvider.notifier);

SessionUnlocked _in(ProviderContainer c) =>
    c.read(sessionProvider) as SessionUnlocked;

Patient _patient(String id) => Patient(
  id: FhirId(id),
  name: [HumanName(family: FhirString('Akello'))],
);

Condition _condition(String id, String patient) => Condition(
  id: FhirId(id),
  subject: Reference(reference: FhirString('Patient/$patient')),
  code: CodeableConcept(text: FhirString('Malaria')),
);

const _thirdPin = '952731';

const _registrationWork = Work(
  roles: {ScarabRole.registration},
  occupation: Occupation.isco('4226', 'Receptionists (General)'),
);

void main() {
  late MainServerRig main;

  setUp(() async => main = await MainServerRig.start());
  tearDown(() => main.stop());

  /// Achieng (who can add people), Okello (clinician) and Ruth
  /// (registration only) on a phone joined to [main]; only Achieng is
  /// approved there. Okello saved a patient and a condition, which wait
  /// for him. Ends with Achieng signed in.
  Future<(ProviderContainer, String, String, String)> phone() async {
    final rig = await SessionRig.create();
    final c = rig.container();
    await _ctl(c).start();
    await _ctl(c).createFirstAccount(
      work: clinicianWork,
      name: 'Achieng',
      pin: goodPin,
    );
    await _ctl(c).recoveryCodeRecorded();
    await _ctl(c).joinMainServer(confirmPin: goodPin, await main.invitation());
    await _ctl(c).syncIdle();
    final achieng = _in(c).account;
    await main.approve(achieng.personId, canAddPeople: true);
    final okello =
        await _ctl(
          c,
        ).addAccount(
          confirmPin: goodPin,
          work: clinicianWork,
          name: 'Okello',
          pin: otherPin,
        );
    final ruth =
        await _ctl(
          c,
        ).addAccount(
          confirmPin: goodPin,
          work: _registrationWork,
          name: 'Ruth',
          pin: _thirdPin,
        );
    await _ctl(c).syncNow();
    await _ctl(c).lock();
    await _ctl(c).unlock(accountId: okello.id, pin: otherPin);
    await _in(c).store.create(_patient('p2'));
    await _in(c).store.create(_condition('c1', 'p2'));
    await _ctl(c).syncIdle();
    await _ctl(c).lock();
    await _ctl(c).unlock(accountId: achieng.id, pin: goodPin);
    await _ctl(c).syncIdle();
    return (c, achieng.id, okello.personId, ruth.id);
  }

  test("another's waiting change keeps the words from \"Synced\"; she sees "
      'it by who saved it, with its patient', () async {
    final (c, _, okello, _) = await phone();
    final s = _ctl(c).syncStatus!.value;
    expect(s.problem, isNull, reason: 'her own sync went through');
    expect(s.lastReached, isNotNull);
    expect(s.synced, isFalse);
    final rows = await syncRows(_in(c).store, s);
    expect(rows.hidden, 0);
    final his = [
      for (final r in rows.waiting)
        if (r.savedBy == okello) '${r.key} ${r.patientId} ${r.patientName}',
    ];
    expect(
      his,
      containsAll(['Patient/p2 p2 Akello', 'Condition/c1 p2 Akello']),
    );
  });

  test('to someone who may not open a condition, it is a count: no patient, '
      'no kind', () async {
    final (c, _, okello, ruth) = await phone();
    await _ctl(c).lock();
    await _ctl(c).unlock(accountId: ruth, pin: _thirdPin);
    await _ctl(c).syncIdle();
    final rows = await syncRows(_in(c).store, _ctl(c).syncStatus!.value);
    final keys = [for (final r in rows.waiting) r.key];
    expect(keys, contains('Patient/p2'));
    expect(keys, isNot(contains('Condition/c1')));
    expect(rows.hidden, greaterThanOrEqualTo(1));
    // Reading for patients refused nothing, so nothing was logged as a
    // Use of Restricted Function.
    final alerts = await _in(c).deviceStore.search(
      resourceType: 'AuditEvent',
      parameters: {
        'subtype': ['${SignInAudit.dcm}|110132'],
      },
    );
    expect(alerts, isEmpty);
    expect(okello, isNotEmpty);
  });

  test("another's refused change she may not open is counted as refused, "
      'not as waiting; the rest of his refusals are listed', () async {
    final (c, achieng, okello, ruth) = await phone();
    await main.approve(okello, role: 'readonly');
    await _ctl(c).lock();
    final okelloAccount = (await c.read(accountRegistryProvider).read())
        .singleWhere(
          (a) => a.personId == okello,
        );
    await _ctl(c).unlock(accountId: okelloAccount.id, pin: otherPin);
    await _ctl(c).syncNow();
    final refusedKeys = [
      for (final r in _ctl(c).syncStatus!.value.refused) r.key,
    ];
    expect(refusedKeys, containsAll(['Patient/p2', 'Condition/c1']));
    await _ctl(c).lock();
    await _ctl(c).unlock(accountId: ruth, pin: _thirdPin);
    await _ctl(c).syncIdle();
    final rows = await syncRows(_in(c).store, _ctl(c).syncStatus!.value);
    final shown = [for (final r in rows.refused) r.key];
    expect(shown, contains('Patient/p2'));
    expect(shown, isNot(contains('Condition/c1')));
    expect(rows.hiddenRefused, greaterThanOrEqualTo(1));
    expect(rows.hidden, 0, reason: 'a refused one is not also waiting');
    expect(achieng, isNotEmpty);
  });

  test('her own change of a kind she may not open is still listed, as '
      'her account', () async {
    final rig = await SessionRig.create();
    final c = rig.container();
    await _ctl(c).start();
    await _ctl(c).createFirstAccount(
      work: _registrationWork,
      name: 'Ruth',
      pin: goodPin,
    );
    await _ctl(c).recoveryCodeRecorded();
    await _ctl(c).joinMainServer(confirmPin: goodPin, await main.invitation());
    await _ctl(c).syncIdle();
    final me = _in(c).account.personId;
    final rows = await syncRows(
      _in(c).store,
      _ctl(c).syncStatus!.value,
      accountOf: _ctl(c).accountOf,
    );
    final mine = [
      for (final r in rows.waiting)
        if (r.resourceType == 'Practitioner') r,
    ];
    expect(mine, hasLength(1));
    expect(mine.single.savedBy, me);
    expect(mine.single.accountOf, me);
    expect(rows.hidden, 0);
  });

  test('a Sync page naming two patients is logged once for each '
      '(IHE Basic Audit Log Patterns PatientQuery)', () async {
    final (c, _, _, _) = await phone();
    _ctl(c).syncShown(const [
      ChartPatient(id: 'p1', name: 'Akello'),
      ChartPatient(id: 'p2', name: 'Okot'),
    ]);
    List<String> named(List<Resource> log) => [
      for (final e in log.cast<AuditEvent>())
        if ((e.entity ?? []).any(
          (en) => (en.detail ?? []).any(
            (d) => (d.valueX as FhirString).valueString == ChartAudit.syncPage,
          ),
        ))
          [
            for (final en in e.entity!) en.what?.reference?.valueString,
          ].join(','),
    ];
    await eventually(() async {
      final log = await _in(c).deviceStore.search(resourceType: 'AuditEvent');
      return named(log).length >= 2;
    });
    final log = await _in(c).deviceStore.search(resourceType: 'AuditEvent');
    expect(named(log), unorderedEquals(['Patient/p1', 'Patient/p2']));
  });

  test('with nothing waiting, it is "Synced"', () async {
    final rig = await SessionRig.create();
    final c = rig.container();
    await _ctl(c).start();
    await _ctl(c).createFirstAccount(
      work: clinicianWork,
      name: 'Achieng',
      pin: goodPin,
    );
    await _ctl(c).recoveryCodeRecorded();
    await _ctl(c).joinMainServer(confirmPin: goodPin, await main.invitation());
    await _ctl(c).syncIdle();
    await main.approve(_in(c).account.personId);
    await _ctl(c).syncNow();
    final s = _ctl(c).syncStatus!.value;
    expect(s.toSend, isEmpty);
    expect(s.synced, isTrue);
  });

  test('the network coming back runs a sync', () async {
    final rig = await SessionRig.create();
    final c = rig.container();
    await _ctl(c).start();
    await _ctl(c).createFirstAccount(
      work: clinicianWork,
      name: 'Achieng',
      pin: goodPin,
    );
    await _ctl(c).recoveryCodeRecorded();
    await _ctl(c).joinMainServer(confirmPin: goodPin, await main.invitation());
    await _in(c).store.create(_patient('p1'));
    await _ctl(c).syncIdle();
    // Not approved when it was saved: it waits. Approved since, with no
    // sync run after: it would wait until the next save or sign-in.
    await main.approve(_in(c).account.personId);
    expect(await main.db.getResource(R4ResourceType.Patient, 'p1'), isNull);
    rig.networkBack.add(null);
    await eventually(
      () async =>
          await main.db.getResource(R4ResourceType.Patient, 'p1') != null,
    );
    await _ctl(c).syncIdle();
    expect(_ctl(c).syncStatus!.value.synced, isTrue);
  });
}
