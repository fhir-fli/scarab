// A note signed with the record of what was copied into it
// (FhirStore.writeTogether, copied_from_rule.dart) reaches a real fhirant
// main server in this process, which takes both (fhirant #227): the phone
// and the main server let the same record through.

import 'package:fhir_r4/fhir_r4.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scarab/core/fhir/copied_from_rule.dart';
import 'package:scarab/core/security/session.dart';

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
}
