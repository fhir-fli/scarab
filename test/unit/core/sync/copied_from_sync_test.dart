// A note signed with the record of what was copied into it
// (FhirStore.writeTogether, copied_from_rule.dart) reaches a real fhirant
// main server in this process, which takes both (fhirant #227): the phone
// and the main server let the same record through.

import 'dart:convert';

import 'package:fhir_r4/fhir_r4.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scarab/core/fhir/copied_from_rule.dart';
import 'package:scarab/core/security/session.dart';
import 'package:scarab/core/security/sign_in_audit.dart';
import 'package:scarab/features/chart/note_copy.dart';
import 'package:scarab/features/chart/note_writer.dart';

import '../../../helpers/helpers.dart';

SessionController _ctl(ProviderContainer c) => c.read(sessionProvider.notifier);

SessionUnlocked _in(ProviderContainer c) =>
    c.read(sessionProvider) as SessionUnlocked;

DocumentReference _note(String id, String author, String docStatus) =>
    DocumentReference(
      id: FhirId(id),
      status: DocumentReferenceStatus.current,
      docStatus: CompositionStatus(docStatus),
      subject: Reference(reference: 'Patient/p1'.toFhirString),
      author: [Reference(reference: author.toFhirString)],
      content: [
        DocumentReferenceContent(
          attachment: Attachment(
            contentType: 'text/plain'.toFhirCode,
            data: FhirBase64Binary('aGVsbG8='),
          ),
        ),
      ],
    );

/// A note [author] signs with words copied from the note [source], as the
/// note pane saves it: XHTML with the copied mark, then plain text, and
/// the record of the copy (write_pane.dart, signing).
({DocumentReference note, Provenance record}) _signedWithCopy(
  AuditPerson author, {
  required String id,
  required String source,
}) {
  final note = ProgressNote(
    id: id,
    patientId: 'p1',
    author: author,
    names: const ['Interval history', 'Physical exam', 'Assessment & plan'],
    parts: const ['Slept.', '', 'Heparin 5,000 units SC q8h.'],
    language: 'en',
    formatted: [
      const [
        {'insert': 'Slept.\n'},
      ],
      const [
        {'insert': '\n'},
      ],
      markedCopied(
        const [
          {'insert': 'Heparin 5,000 units SC q8h.\n'},
        ],
        'Progress note, Dr. B. Osei, Dec 7, 2026, 08:15',
        key: noteCopyKey(),
        source: source,
      ),
    ],
  );
  final now = DateTime.now();
  return (
    note: note.record(now, signed: true),
    record: note.copiedFrom(now, provenanceId: 'prov-$id', sources: [source]),
  );
}

Future<SessionController> _joined(
  ProviderContainer c,
  MainServerRig main,
) async {
  await _ctl(c).start();
  await _ctl(c).createFirstAccount(
    work: clinicianWork,
    name: 'Achieng',
    pin: goodPin,
  );
  await _ctl(c).recoveryCodeRecorded();
  await _ctl(c).joinMainServer(confirmPin: goodPin, await main.invitation());
  await _ctl(c).syncIdle();
  return _ctl(c);
}

void main() {
  late MainServerRig main;

  setUp(() async => main = await MainServerRig.start());
  tearDown(() => main.stop());

  test('the main server takes a signed note and its copied-from record, '
      'sent up by the phone', () async {
    final rig = await SessionRig.create();
    final c = rig.container();
    await _ctl(c).start();
    await _ctl(c).createFirstAccount(
      work: clinicianWork,
      name: 'Achieng',
      pin: goodPin,
    );
    await _ctl(c).recoveryCodeRecorded();
    final achieng = _in(c).account;
    final me = 'Practitioner/${achieng.practitionerId}';
    final code = await main.invitation();
    await _ctl(c).joinMainServer(confirmPin: goodPin, code);
    await _ctl(c).syncIdle();
    await main.approve(achieng.personId);

    final store = _in(c).store;
    await store.createAll([
      Patient(
        id: FhirId('p1'),
        name: [HumanName(family: FhirString('Akello'))],
      ),
      _note('source', me, 'final'),
      _note('mine', me, 'preliminary'),
    ]);
    await _ctl(c).syncIdle();

    final draft =
        (await store.read(resourceType: 'DocumentReference', id: 'mine'))!
            as DocumentReference;
    expect(
      await store.writeTogether(
        update: [draft.copyWith(docStatus: CompositionStatus.final_)],
        create: [
          Provenance(
            id: FhirId('prov1'),
            target: [
              Reference(reference: 'DocumentReference/mine'.toFhirString),
            ],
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
                who: Reference(reference: me.toFhirString),
              ),
            ],
            entity: [
              ProvenanceEntity(
                role: ProvenanceEntityRole.quotation,
                what: Reference(
                  reference: 'DocumentReference/source'.toFhirString,
                ),
              ),
            ],
          ),
        ],
      ),
      isTrue,
    );
    await _ctl(c).syncIdle();

    final status = _ctl(c).syncStatus!.value;
    expect(status.refused, isEmpty);
    expect(status.problem, isNull);
    final above = await main.db.getResource(
      R4ResourceType.DocumentReference,
      'mine',
    );
    expect((above! as DocumentReference).docStatus?.valueString, 'final');
    expect(
      await main.db.getResource(R4ResourceType.Provenance, 'prov1'),
      isNotNull,
    );
  });

  test('the main server takes the note as the pane saves it: XHTML with '
      'its copied mark, and its record', () async {
    final rig = await SessionRig.create();
    final c = rig.container();
    await _joined(c, main);
    final achieng = _in(c).account;
    await main.approve(achieng.personId);
    final me = 'Practitioner/${achieng.practitionerId}';
    final store = _in(c).store;
    await store.createAll([
      Patient(
        id: FhirId('p1'),
        name: [HumanName(family: FhirString('A'))],
      ),
      _note('source', me, 'final'),
    ]);
    final signed = _signedWithCopy(
      AuditPerson.of(achieng),
      id: 'mine',
      source: 'source',
    );
    final xhtml = signed.note.content.first.attachment;
    expect(xhtml.contentType?.valueString, 'application/xhtml+xml');
    expect(
      utf8.decode(base64.decode(xhtml.data!.valueString!)),
      contains('copied'),
    );
    expect(
      await store.writeTogether(create: [signed.note, signed.record]),
      isTrue,
    );
    await _ctl(c).syncIdle();

    final status = _ctl(c).syncStatus!.value;
    expect(status.refused, isEmpty);
    expect(status.toSend, isEmpty);
    final above = await main.db.getResource(
      R4ResourceType.DocumentReference,
      'mine',
    );
    expect(
      (above! as DocumentReference).content.first.attachment.data,
      xhtml.data,
    );
    expect(
      await main.db.getResource(R4ResourceType.Provenance, 'prov-mine'),
      isNotNull,
    );
  });

  test('another person sending the draft back unchanged does not put the '
      'record ahead of its signed note', () async {
    // The one way, under signed_note_rule.dart, that someone else saves a
    // version of a person's note on this phone: sending it back unchanged.
    // Not approved at the main server, so that version waits. Measured
    // here: a save that changed nothing is not sent up (fhirant
    // record_times.dart timesThrough: "a save that changed nothing over
    // it, never sent up"), so the signed note goes up in its writer's own
    // run, before the record (FhirStore.writeTogether).
    final rig = await SessionRig.create();
    final c = rig.container();
    await _joined(c, main);
    final achieng = _in(c).account;
    final okello = await _ctl(c).addAccount(
      confirmPin: goodPin,
      work: clinicianWork,
      name: 'Okello',
      pin: otherPin,
    );
    await main.approve(achieng.personId, canAddPeople: true);
    final me = 'Practitioner/${achieng.practitionerId}';
    var store = _in(c).store;
    await store.createAll([
      Patient(
        id: FhirId('p1'),
        name: [HumanName(family: FhirString('A'))],
      ),
      _note('source', me, 'final'),
      _note('mine', me, 'preliminary'),
    ]);
    await _ctl(c).syncIdle();
    expect(_ctl(c).syncStatus!.value.toSend, isEmpty);

    await _ctl(c).lock();
    await _ctl(c).unlock(accountId: okello.id, pin: otherPin);
    await _ctl(c).changeOwnPin(confirmPin: otherPin, '630174');
    store = _in(c).store;
    await store.update(
      (await store.read(resourceType: 'DocumentReference', id: 'mine'))!,
    );
    expect(
      await store.history(resourceType: 'DocumentReference', id: 'mine'),
      hasLength(2),
    );
    await _ctl(c).syncIdle();
    expect(await main.savers('DocumentReference/mine'), {
      '1': achieng.personId,
    });
    await _ctl(c).lock();

    await _ctl(c).unlock(accountId: achieng.id, pin: goodPin);
    store = _in(c).store;
    final draft =
        (await store.read(resourceType: 'DocumentReference', id: 'mine'))!
            as DocumentReference;
    final record = _signedWithCopy(
      AuditPerson.of(achieng),
      id: 'mine',
      source: 'source',
    ).record;
    expect(
      await store.writeTogether(
        update: [draft.copyWith(docStatus: CompositionStatus.final_)],
        create: [record],
      ),
      isTrue,
    );
    await _ctl(c).syncIdle();
    final status = _ctl(c).syncStatus!.value;
    expect(status.refused, isEmpty);
    expect(status.toSend, isEmpty);
    expect(await main.savers('DocumentReference/mine'), {
      '1': achieng.personId,
      '2': achieng.personId,
    });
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
    expect(
      await main.db.getResource(R4ResourceType.Provenance, 'prov-mine'),
      isNotNull,
    );
  });
}
