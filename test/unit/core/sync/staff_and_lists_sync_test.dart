// What a real fhirant main server in this process does with three things a
// phone sends up (hipaa-program REQUEST-scarab items 11 and 16):
// - a patient list (List), which a clinician and a registration clerk
//   both write (access.dart);
// - a draft naming two writers, changed by the second while they are not
//   yet approved, then signed by the first with its copied-from record;
// - a copied-from record whose agent is a Practitioner the main server
//   holds an older version of without the person's id, which the phone
//   never took down.

import 'package:fhir_r4/fhir_r4.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scarab/core/fhir/copied_from_rule.dart';
import 'package:scarab/core/security/person_id.dart';
import 'package:scarab/core/security/roles.dart';
import 'package:scarab/core/security/session.dart';
import 'package:scarab/core/sync/records_sync.dart' show SyncStatus;

import '../../../helpers/helpers.dart';

SessionController _ctl(ProviderContainer c) => c.read(sessionProvider.notifier);

SessionUnlocked _in(ProviderContainer c) =>
    c.read(sessionProvider) as SessionUnlocked;

DocumentReference _note(String id, List<String> authors, String docStatus) =>
    DocumentReference(
      id: FhirId(id),
      status: DocumentReferenceStatus.current,
      docStatus: CompositionStatus(docStatus),
      subject: Reference(reference: 'Patient/p1'.toFhirString),
      author: [for (final a in authors) Reference(reference: a.toFhirString)],
      content: [
        DocumentReferenceContent(
          attachment: Attachment(
            contentType: 'text/plain'.toFhirCode,
            data: FhirBase64Binary('aGVsbG8='),
          ),
        ),
      ],
    );

/// The record of what was copied from the note `source` into the signed
/// note [target], made by [agent].
Provenance _record(String agent, {String target = 'mine'}) => Provenance(
  id: FhirId('prov-$target'),
  target: [Reference(reference: 'DocumentReference/$target'.toFhirString)],
  recorded: FhirInstant.fromDateTime(DateTime.now().toUtc()),
  agent: [
    ProvenanceAgent(
      type: CodeableConcept(
        coding: [
          Coding(
            system: participantTypeSystem.toFhirUri,
            code: 'author'.toFhirCode,
          ),
        ],
      ),
      who: Reference(reference: agent.toFhirString),
    ),
  ],
  entity: [
    ProvenanceEntity(
      role: ProvenanceEntityRole.quotation,
      what: Reference(reference: 'DocumentReference/source'.toFhirString),
    ),
  ],
);

Patient _patient() => Patient(
  id: FhirId('p1'),
  name: [HumanName(family: FhirString('Akello'))],
);

FhirList _list(String id) => FhirList(
  id: FhirId(id),
  status: ListStatus.current,
  mode: ListMode.working,
  title: 'Ward 4'.toFhirString,
  entry: [
    ListEntry(item: Reference(reference: 'Patient/p1'.toFhirString)),
  ],
);

const _registrationWork = Work(
  roles: {ScarabRole.registration},
  occupation: Occupation.isco('4226', 'Receptionists (General)'),
);

Future<void> _first(ProviderContainer c, Work work) async {
  await _ctl(c).start();
  await _ctl(c).createFirstAccount(work: work, name: 'Achieng', pin: goodPin);
  await _ctl(c).recoveryCodeRecorded();
}

void main() {
  group('a patient list goes up to the main server', () {
    late MainServerRig main;

    setUp(() async => main = await MainServerRig.start());
    tearDown(() => main.stop());

    Future<void> sent(Work work, String role) async {
      final rig = await SessionRig.create();
      final c = rig.container();
      await _first(c, work);
      await _ctl(c)
          .joinMainServer(confirmPin: goodPin, await main.invitation());
      await _ctl(c).syncIdle();
      await main.approve(_in(c).account.personId, role: role);
      final store = _in(c).store;
      await store.createAll([_patient(), _list('ward-4')]);
      await _ctl(c).syncIdle();
      var status = _ctl(c).syncStatus!.value;
      expect(status.refused, isEmpty);
      expect(status.toSend, isEmpty);
      expect(status.problem, isNull);
      final above = await main.db.getResource(
        R4ResourceType.FhirList,
        'ward-4',
      );
      expect((above! as FhirList).entry, hasLength(1));

      // And a change to it, and its removal.
      await store.update(_list('ward-4').copyWith(entry: const []));
      await _ctl(c).syncIdle();
      expect(
        ((await main.db.getResource(R4ResourceType.FhirList, 'ward-4'))!
                as FhirList)
            .entry,
        anyOf(isNull, isEmpty),
      );
      await store.delete(resourceType: 'List', id: 'ward-4');
      await _ctl(c).syncIdle();
      status = _ctl(c).syncStatus!.value;
      expect(status.refused, isEmpty);
      expect(status.toSend, isEmpty);
      expect(
        await main.db.getResource(R4ResourceType.FhirList, 'ward-4'),
        isNull,
      );
    }

    test('from a clinician', () => sent(clinicianWork, 'clinician'));

    test(
      'from a registration clerk',
      () => sent(_registrationWork, 'registration'),
    );
  });

  test('a draft naming two writers: the second changes it before they are '
      'approved, the first signs it with its record; the record is refused '
      'until the note is up, and nothing is lost', () async {
    // People sign in here more often than a main server's 10 a minute.
    final main = await MainServerRig.start(authMaxRequests: 1000);
    addTearDown(main.stop);
    final rig = await SessionRig.create();
    final c = rig.container();
    await _first(c, clinicianWork);
    await _ctl(c).joinMainServer(confirmPin: goodPin, await main.invitation());
    await _ctl(c).syncIdle();
    final achieng = _in(c).account;
    final okello = await _ctl(c).addAccount(
      confirmPin: goodPin,
      work: clinicianWork,
      name: 'Okello',
      pin: otherPin,
    );
    await main.approve(achieng.personId, canAddPeople: true);
    final me = 'Practitioner/${achieng.practitionerId}';
    final him = 'Practitioner/${okello.practitionerId}';
    // No screen makes a draft naming two writers; one reaches a phone from
    // the main server. Put in the store as a sync would, saved by Achieng.
    await _in(c).store.deviceForTesting.savedBy(
      achieng.personId,
      () => _in(c).store.deviceForTesting.addAllUnlessHeld([
        _patient(),
        _note('source', [me], 'final'),
        _note('mine', [me, him], 'preliminary'),
      ]),
    );
    await _ctl(c).syncNow();
    await _ctl(c).syncIdle();
    expect(_ctl(c).syncStatus!.value.toSend, isEmpty);
    await _ctl(c).lock();

    // Okello, not approved yet, changes the draft: his version waits.
    await _ctl(c).unlock(accountId: okello.id, pin: otherPin);
    await _ctl(c).changeOwnPin(confirmPin: otherPin, '630174');
    var store = _in(c).store;
    final held =
        (await store.read(resourceType: 'DocumentReference', id: 'mine'))!
            as DocumentReference;
    await store.update(
      held.copyWith(description: 'Okello added this'.toFhirString),
    );
    await _ctl(c).syncIdle();
    expect(_ctl(c).syncStatus!.value.toSend.map((w) => w.key), [
      'DocumentReference/mine',
    ]);
    expect(await main.savers('DocumentReference/mine'), {
      '1': achieng.personId,
    });
    await _ctl(c).lock();

    // Achieng signs it with the record. Her signed version waits behind
    // his, so the record goes up first and the main server refuses it.
    await _ctl(c).unlock(accountId: achieng.id, pin: goodPin);
    store = _in(c).store;
    final draft =
        (await store.read(resourceType: 'DocumentReference', id: 'mine'))!
            as DocumentReference;
    expect(draft.description?.valueString, 'Okello added this');
    expect(
      await store.writeTogether(
        update: [draft.copyWith(docStatus: CompositionStatus.final_)],
        create: [_record(me)],
      ),
      isTrue,
    );
    await _ctl(c).syncIdle();
    var status = _ctl(c).syncStatus!.value;
    expect(status.refused.map((r) => r.key), ['Provenance/prov-mine']);
    expect(status.refused.single.status, 403);
    expect(await main.savers('DocumentReference/mine'), {
      '1': achieng.personId,
    });
    expect(
      await main.db.getResource(R4ResourceType.Provenance, 'prov-mine'),
      isNull,
    );
    await _ctl(c).lock();

    // Okello is approved and syncs: his version goes up.
    await _ctl(c).unlock(accountId: okello.id, pin: '630174');
    await _ctl(c).syncIdle();
    await main.approve(okello.personId);
    await _ctl(c).syncNow();
    await _ctl(c).syncIdle();
    expect(await main.savers('DocumentReference/mine'), {
      '1': achieng.personId,
      '2': okello.personId,
    });
    await _ctl(c).lock();

    // Achieng signs in again: her signed version and the record go up.
    await _ctl(c).unlock(accountId: achieng.id, pin: goodPin);
    await _ctl(c).syncIdle();
    await _ctl(c).syncNow();
    await _ctl(c).syncIdle();
    status = _ctl(c).syncStatus!.value;
    expect(status.refused, isEmpty);
    expect(status.toSend, isEmpty);
    expect(status.problem, isNull);
    expect(await main.savers('DocumentReference/mine'), {
      '1': achieng.personId,
      '2': okello.personId,
      '3': achieng.personId,
    });
    final above =
        (await main.db.getResource(R4ResourceType.DocumentReference, 'mine'))!
            as DocumentReference;
    expect(above.docStatus?.valueString, 'final');
    expect(above.description?.valueString, 'Okello added this');
    expect(
      [for (final a in above.author ?? <Reference>[]) a.reference?.valueString],
      [me, him],
    );
    expect(
      await main.db.getResource(R4ResourceType.Provenance, 'prov-mine'),
      isNotNull,
    );
  });

  // The phone counts a Practitioner as the person's own when it carries
  // their id (FhirStore._ownPractitioners); the main server, only when
  // every version it holds does (fhirant wholeHistoryIsOwn). Where they
  // differ the phone lets the signature through, so the person is never
  // stopped from signing, and the main server's refusal of the
  // copied-from record shows on the Sync page.
  group("a Practitioner made at the main server that carries the person's "
      'id, held on the phone in its newest version only', () {
    Future<({SyncStatus status, MainServerRig main})> signedAs({
      required bool olderVersionLacksId,
    }) async {
      final main = await MainServerRig.start();
      addTearDown(main.stop);
      final rig = await SessionRig.create();
      final c = rig.container();
      await _first(c, clinicianWork);
      final achieng = _in(c).account;
      if (olderVersionLacksId) {
        await main.db.saveResource(Practitioner(id: FhirId('made-above')));
      }
      await main.db.saveResource(
        Practitioner(
          id: FhirId('made-above'),
          identifier: [PersonId.identifier(achieng.personId)],
        ),
      );
      await _ctl(
        c,
      ).joinMainServer(confirmPin: goodPin, await main.invitation());
      await _ctl(c).syncIdle();
      await main.approve(achieng.personId);
      await _ctl(c).syncNow();
      await _ctl(c).syncIdle();
      final store = _in(c).store;
      expect(
        await store.deviceForTesting.history(
          resourceType: 'Practitioner',
          id: 'made-above',
        ),
        hasLength(1),
        reason: 'the phone holds the newest version only',
      );
      const her = 'Practitioner/made-above';
      await store.createAll([
        _patient(),
        _note('source', [her], 'final'),
      ]);
      expect(
        await store.writeTogether(
          create: [
            _note('mine', [her], 'final'),
            _record(her),
          ],
        ),
        isTrue,
      );
      await _ctl(c).syncIdle();
      // Either way the signed note goes up.
      expect(
        ((await main.db.getResource(
                  R4ResourceType.DocumentReference,
                  'mine',
                ))!
                as DocumentReference)
            .docStatus
            ?.valueString,
        'final',
      );
      return (status: _ctl(c).syncStatus!.value, main: main);
    }

    test('every version there carries it: the copied-from record goes '
        'up', () async {
      final (:status, :main) = await signedAs(olderVersionLacksId: false);
      expect(
        status.refused.map((r) => r.key),
        isNot(contains('Provenance/prov-mine')),
      );
      expect(
        await main.db.getResource(R4ResourceType.Provenance, 'prov-mine'),
        isNotNull,
      );
    });

    test('an older version there lacks it: the record is refused there, '
        'and the refusal shows', () async {
      final (:status, :main) = await signedAs(olderVersionLacksId: true);
      final record = status.refused.singleWhere(
        (r) => r.key == 'Provenance/prov-mine',
      );
      expect(record.status, 403);
      expect(record.diagnostics, contains('your own Practitioner'));
      expect(
        await main.db.getResource(R4ResourceType.Provenance, 'prov-mine'),
        isNull,
      );
    });
  });
}
