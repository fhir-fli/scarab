import 'package:fhir_r4/fhir_r4.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scarab/core/fhir/copied_from_rule.dart';
import 'package:scarab/core/fhir/fhir_store.dart';
import 'package:scarab/core/fhir/signed_note_rule.dart';
import 'package:scarab/core/security/access.dart';
import 'package:scarab/core/security/person_id.dart';
import 'package:scarab/core/security/roles.dart';

import '../../../helpers/helpers.dart';

// The one Provenance a clinician may save: when they sign their own note,
// the record of the notes they copied text from (copied_from_rule.dart,
// the main server's rule in fhirant #227), saved with the signed note in
// one write (FhirStore.writeTogether).

final _me = 'Practitioner/${PersonId.practitionerId(testPersonId)}';
const _other = 'Practitioner/someone-else';
const _otherPersonId = 'urn:uuid:00000000-0000-4000-8000-000000000002';

DocumentReference _note(
  String id, {
  String patient = 'Patient/p1',
  String docStatus = 'preliminary',
  String status = 'current',
  String? author,
}) => DocumentReference(
  id: FhirId(id),
  status: DocumentReferenceStatus(status),
  docStatus: CompositionStatus(docStatus),
  subject: Reference(reference: patient.toFhirString),
  author: [Reference(reference: (author ?? _me).toFhirString)],
  content: [
    DocumentReferenceContent(
      attachment: Attachment(contentType: 'text/plain'.toFhirCode),
    ),
  ],
);

Provenance _copiedFrom({
  String id = 'prov1',
  List<String> targets = const ['DocumentReference/mine'],
  List<String> sources = const ['DocumentReference/source'],
  String role = 'quotation',
  String agentWho = '',
  String agentSystem = participantTypeSystem,
  String agentCode = 'author',
  int agents = 1,
  Reference? onBehalfOf,
  String? signer,
}) => Provenance(
  id: FhirId(id),
  target: [for (final t in targets) Reference(reference: t.toFhirString)],
  recorded: FhirInstant.fromDateTime(DateTime.utc(2026, 12, 27, 12)),
  agent: [
    for (var i = 0; i < agents; i++)
      ProvenanceAgent(
        type: CodeableConcept(
          coding: [
            Coding(system: agentSystem.toFhirUri, code: agentCode.toFhirCode),
          ],
        ),
        who: Reference(
          reference: (agentWho.isEmpty ? _me : agentWho).toFhirString,
        ),
        onBehalfOf: onBehalfOf,
      ),
  ],
  entity: [
    for (final s in sources)
      ProvenanceEntity(
        role: ProvenanceEntityRole(role),
        what: Reference(reference: s.toFhirString),
      ),
  ],
  signature: signer == null
      ? null
      : [
          Signature(
            type: [Coding(code: '1.2.840.10065.1.12.1.1'.toFhirCode)],
            when: FhirInstant.fromDateTime(DateTime.utc(2026, 12, 27, 12)),
            who: Reference(reference: signer.toFhirString),
          ),
        ],
);

void main() {
  late List<AccessRefused> refused;
  late FhirStore store;

  setUp(() async {
    refused = [];
    store = await memoryStore(
      seed: [
        Practitioner(
          id: FhirId(PersonId.practitionerId(testPersonId)),
          identifier: [PersonId.identifier(testPersonId)],
        ),
        Practitioner(
          id: FhirId('made-on-the-main-server'),
          identifier: [PersonId.identifier(testPersonId)],
        ),
        _note('mine'),
        _note('source', author: _other, docStatus: 'final'),
        _note('elsewhere', patient: 'Patient/p2', docStatus: 'final'),
        _note('signed-before', docStatus: 'final'),
      ],
      refusals: refused,
    );
  });

  Future<DocumentReference> stored(String id) async =>
      (await store.read(resourceType: 'DocumentReference', id: id))!
          as DocumentReference;

  test('signing a note and recording what was copied into it go in '
      'one write', () async {
    final signed = (await stored('mine')).copyWith(
      docStatus: CompositionStatus.final_,
    );
    expect(
      await store.writeTogether(update: [signed], create: [_copiedFrom()]),
      isTrue,
    );
    expect((await stored('mine')).docStatus?.valueString, 'final');
    expect(
      await store.read(resourceType: 'Provenance', id: 'prov1'),
      isNotNull,
    );
    expect(refused, isEmpty);
  });

  test('a note signed earlier can have its record saved on its own', () async {
    await store.create(
      _copiedFrom(targets: const ['DocumentReference/signed-before']),
    );
    expect(refused, isEmpty);
  });

  test('a refused record stores nothing: the note stays unsigned', () async {
    final signed = (await stored('mine')).copyWith(
      docStatus: CompositionStatus.final_,
    );
    await expectLater(
      store.writeTogether(
        update: [signed],
        create: [_copiedFrom(role: 'source')],
      ),
      throwsA(isA<AccessRefused>()),
    );
    expect((await stored('mine')).docStatus?.valueString, 'preliminary');
    expect(await store.read(resourceType: 'Provenance', id: 'prov1'), isNull);
    expect(refused.single.reason, contains('quotation'));
  });

  test('a note whose patient names a version of the patient is about that '
      'patient, as the main server reads it', () async {
    await store.deviceForTesting.create(
      _note('versioned', docStatus: 'final', patient: 'Patient/p1/_history/2'),
    );
    await store.create(
      _copiedFrom(targets: const ['DocumentReference/versioned']),
    );
    expect(refused, isEmpty);
  });

  test('a record whose id is held already stores nothing', () async {
    await store.create(
      _copiedFrom(targets: const ['DocumentReference/signed-before']),
    );
    final signed = (await stored('mine')).copyWith(
      docStatus: CompositionStatus.final_,
    );
    await expectLater(
      store.writeTogether(update: [signed], create: [_copiedFrom()]),
      throwsA(
        isA<AccessRefused>().having(
          (r) => r.reason,
          'reason',
          contains('made once'),
        ),
      ),
    );
    expect((await stored('mine')).docStatus?.valueString, 'preliminary');
  });

  test('any other record whose id is held stores nothing', () async {
    final signed = (await stored('mine')).copyWith(
      docStatus: CompositionStatus.final_,
    );
    expect(
      await store.writeTogether(
        update: [signed],
        create: [
          _copiedFrom(),
          await stored('source'),
        ],
      ),
      isFalse,
    );
    expect((await stored('mine')).docStatus?.valueString, 'preliminary');
    expect(await store.read(resourceType: 'Provenance', id: 'prov1'), isNull);
  });

  group('refused, as the main server refuses them', () {
    final cases = <String, Provenance Function()>{
      'the note is not signed': _copiedFrom,
      "someone else's note": () => _copiedFrom(
        targets: const ['DocumentReference/source'],
      ),
      'a target naming a version': () => _copiedFrom(
        targets: const ['DocumentReference/signed-before/_history/1'],
      ),
      'a target on another server': () => _copiedFrom(
        targets: const [
          'https://example.org/fhir/DocumentReference/signed-before',
        ],
      ),
      'no target': () => _copiedFrom(targets: const []),
      'targets about two patients': () => _copiedFrom(
        targets: const [
          'DocumentReference/signed-before',
          'DocumentReference/elsewhere',
        ],
      ),
      'two agents': () => _copiedFrom(
        targets: const ['DocumentReference/signed-before'],
        agents: 2,
      ),
      'another agent': () => _copiedFrom(
        targets: const ['DocumentReference/signed-before'],
        agentWho: _other,
      ),
      'an agent type from another code system': () => _copiedFrom(
        targets: const ['DocumentReference/signed-before'],
        agentSystem: 'http://example.org/types',
      ),
      'an agent acting for someone': () => _copiedFrom(
        targets: const ['DocumentReference/signed-before'],
        onBehalfOf: Reference(reference: _other.toFhirString),
      ),
      "someone else's signature": () => _copiedFrom(
        targets: const ['DocumentReference/signed-before'],
        signer: _other,
      ),
      'no source': () => _copiedFrom(
        targets: const ['DocumentReference/signed-before'],
        sources: const [],
      ),
      'a source about another patient': () => _copiedFrom(
        targets: const ['DocumentReference/signed-before'],
        sources: const ['DocumentReference/elsewhere'],
      ),
      'an agent naming a version of the Practitioner': () => _copiedFrom(
        targets: const ['DocumentReference/signed-before'],
        agentWho: '$_me/_history/1',
      ),
      'a source naming a version': () => _copiedFrom(
        targets: const ['DocumentReference/signed-before'],
        sources: const ['DocumentReference/source/_history/1'],
      ),
      'a source not on this phone': () => _copiedFrom(
        targets: const ['DocumentReference/signed-before'],
        sources: const ['DocumentReference/missing'],
      ),
      'a source that is not a note': () => _copiedFrom(
        targets: const ['DocumentReference/signed-before'],
        sources: const ['Patient/p1'],
      ),
      'a source with agents of its own': () =>
          _copiedFrom(
            targets: const ['DocumentReference/signed-before'],
          ).copyWith(
            entity: [
              ProvenanceEntity(
                role: ProvenanceEntityRole.quotation,
                what: Reference(
                  reference: 'DocumentReference/source'.toFhirString,
                ),
                agent: [
                  ProvenanceAgent(who: Reference(reference: _me.toFhirString)),
                ],
              ),
            ],
          ),
      'a signature acting for someone': () =>
          _copiedFrom(
            targets: const ['DocumentReference/signed-before'],
          ).copyWith(
            signature: [
              Signature(
                type: [Coding(code: '1.2.840.10065.1.12.1.1'.toFhirCode)],
                when: FhirInstant.fromDateTime(DateTime.utc(2026, 12, 27, 12)),
                who: Reference(reference: _me.toFhirString),
                onBehalfOf: Reference(reference: _other.toFhirString),
              ),
            ],
          ),
      'a target that is missing': () => _copiedFrom(
        targets: const ['DocumentReference/missing'],
      ),
    };
    // The part of the reason each case must give.
    String about(String name) => switch (name) {
      'no target' => 'target is the signed note.',
      'no source' => 'names the notes the text was copied from',
      'targets about two patients' => 'about one patient',
      _ when name.contains('signature') => 'signature',
      _ when name.contains('source') => 'source',
      _ when name.contains('agent') => 'agent',
      _ => 'docStatus final or amended',
    };
    for (final MapEntry(key: name, value: make) in cases.entries) {
      test(name, () async {
        await expectLater(
          store.create(make()),
          throwsA(
            isA<AccessRefused>().having(
              (r) => r.reason,
              'reason',
              contains(about(name)),
            ),
          ),
        );
        expect(refused, hasLength(1));
        expect(
          await store.read(resourceType: 'Provenance', id: 'prov1'),
          isNull,
        );
      });
    }

    test('a note entered in error', () async {
      await store.update(
        (await stored('signed-before')).copyWith(
          status: DocumentReferenceStatus.enteredInError,
          docStatus: CompositionStatus.enteredInError,
          extension_: [
            FhirExtension(
              url: statusReasonUrl.toFhirUri,
              valueX: CodeableConcept(text: 'Wrong patient'.toFhirString),
            ),
          ],
        ),
      );
      await expectLater(
        store.create(
          _copiedFrom(targets: const ['DocumentReference/signed-before']),
        ),
        throwsA(isA<AccessRefused>()),
      );
    });
  });

  test("the person's Practitioner under another id is theirs too, as "
      'author or authenticator, agent and signer', () async {
    const theirs = 'Practitioner/made-on-the-main-server';
    await store.create(
      _note('other-id', docStatus: 'final', author: theirs).copyWith(
        authenticator: Reference(reference: theirs.toFhirString),
      ),
    );
    await store.create(
      _copiedFrom(
        targets: const ['DocumentReference/other-id'],
        agentWho: theirs,
        signer: _me,
      ),
    );
    expect(refused, isEmpty);
  });

  // The main server's rule, on the versions this phone holds (fhirant
  // wholeHistoryIsOwnBy, byTime false): hipaa-program REQUEST-scarab item
  // 16 b and c. The main server refuses such a person's record at every
  // sync, so the phone refuses it first.
  group("a Practitioner that is not the person's own by the main "
      "server's rule", () {
    Future<void> refusedAsAgentAndAuthor(String id) async {
      await expectLater(
        store.create(
          _copiedFrom(
            targets: const ['DocumentReference/signed-before'],
            agentWho: 'Practitioner/$id',
          ),
        ),
        throwsA(
          isA<AccessRefused>().having(
            (r) => r.reason,
            'reason',
            contains('agent'),
          ),
        ),
      );
      await expectLater(
        store.create(_note('by-$id', author: 'Practitioner/$id')),
        throwsA(isA<AccessRefused>()),
      );
      expect(
        await store.read(resourceType: 'DocumentReference', id: 'by-$id'),
        isNull,
      );
    }

    test('an older version held here lacks their person id', () async {
      final device = store.deviceForTesting;
      await device.create(Practitioner(id: FhirId('older-lacked')));
      await device.update(
        Practitioner(
          id: FhirId('older-lacked'),
          identifier: [PersonId.identifier(testPersonId)],
        ),
      );
      await refusedAsAgentAndAuthor('older-lacked');
    });

    test("it carries another person's id beside theirs", () async {
      await store.deviceForTesting.create(
        Practitioner(
          id: FhirId('two-people'),
          identifier: [
            PersonId.identifier(testPersonId),
            PersonId.identifier(_otherPersonId),
          ],
        ),
      );
      await refusedAsAgentAndAuthor('two-people');
    });

    test('a value under the same system that is no person id leaves it '
        'theirs', () async {
      await store.deviceForTesting.create(
        Practitioner(
          id: FhirId('with-a-uri'),
          identifier: [
            PersonId.identifier(testPersonId),
            Identifier(
              system: FhirUri(PersonId.system),
              value: 'https://example.org/staff/7'.toFhirString,
            ),
          ],
        ),
      );
      await store.create(
        _copiedFrom(
          targets: const ['DocumentReference/signed-before'],
          agentWho: 'Practitioner/with-a-uri',
        ),
      );
      expect(refused, isEmpty);
    });
  });

  test('a Practitioner id that is not theirs on this phone is refused, '
      'even one shaped like their person id', () async {
    await expectLater(
      store.create(
        _copiedFrom(
          targets: const ['DocumentReference/signed-before'],
          agentWho: 'Practitioner/${PersonId.practitionerId(_otherPersonId)}',
        ),
      ),
      throwsA(
        isA<AccessRefused>().having(
          (r) => r.reason,
          'reason',
          contains('agent'),
        ),
      ),
    );
  });

  test('createAll checks each against the others', () async {
    expect(
      await store.createAll([
        _note('new-signed', docStatus: 'final'),
        _copiedFrom(targets: const ['DocumentReference/new-signed']),
      ]),
      isTrue,
    );
    await expectLater(
      store.createAll([
        _note('new-draft'),
        _copiedFrom(
          id: 'prov2',
          targets: const ['DocumentReference/new-draft'],
        ),
      ]),
      throwsA(isA<AccessRefused>()),
    );
    expect(
      await store.read(resourceType: 'DocumentReference', id: 'new-draft'),
      isNull,
    );
  });

  test('a record made is never changed, deleted or made again', () async {
    final made = _copiedFrom(
      targets: const ['DocumentReference/signed-before'],
    );
    await store.create(made);
    await expectLater(
      store.create(
        _copiedFrom(
          targets: const ['DocumentReference/signed-before'],
          sources: const ['DocumentReference/source', 'DocumentReference/mine'],
        ),
      ),
      throwsA(
        isA<AccessRefused>().having(
          (r) => r.reason,
          'reason',
          contains('made once'),
        ),
      ),
    );
    await expectLater(store.update(made), throwsA(isA<AccessRefused>()));
    await expectLater(
      store.delete(resourceType: 'Provenance', id: 'prov1'),
      throwsA(isA<AccessRefused>()),
    );
  });

  test('registration saves no Provenance at all', () async {
    final registration = await memoryStore(
      access: Access.of({ScarabRole.registration}),
    );
    await expectLater(
      registration.create(_copiedFrom()),
      throwsA(isA<AccessRefused>()),
    );
  });
}
