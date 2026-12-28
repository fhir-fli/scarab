import 'package:fhir_r4/fhir_r4.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scarab/core/fhir/fhir_store.dart';
import 'package:scarab/core/fhir/signed_note_rule.dart';
import 'package:scarab/core/security/person_id.dart';

import '../../../helpers/helpers.dart';

// A signed note is changed in place, as an amended version with a reason,
// only by its signer, and never deleted; a draft only by its author
// (signed_note_rule.dart, the main server's rule).

final _me = 'Practitioner/${PersonId.practitionerId(testPersonId)}';
const _other = 'Practitioner/someone-else';

List<FhirExtension> _because(String text) => [
  FhirExtension(
    url: statusReasonUrl.toFhirUri,
    valueX: CodeableConcept(text: text.toFhirString),
  ),
];

/// [note] amended with a reason.
DocumentReference _amend(
  DocumentReference note, {
  String text = 'x',
  String reason = 'Corrected the dose',
}) => note.copyWith(
  docStatus: CompositionStatus.amended,
  description: text.toFhirString,
  extension_: _because(reason),
);

/// [note] marked entered in error with a reason.
DocumentReference _retract(DocumentReference note) => note.copyWith(
  status: DocumentReferenceStatus.enteredInError,
  docStatus: CompositionStatus.enteredInError,
  extension_: _because('Wrong patient'),
);

DocumentReference _note(
  String id, {
  String docStatus = 'final',
  String? author,
  String? authenticator,
  String patient = 'Patient/p1',
  String text = 'first',
}) => DocumentReference(
  id: FhirId(id),
  status: DocumentReferenceStatus.current,
  docStatus: CompositionStatus(docStatus),
  subject: Reference(reference: patient.toFhirString),
  author: [Reference(reference: (author ?? _me).toFhirString)],
  authenticator: authenticator == null
      ? null
      : Reference(reference: authenticator.toFhirString),
  description: text.toFhirString,
  content: [
    DocumentReferenceContent(
      attachment: Attachment(contentType: 'text/plain'.toFhirCode),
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
          id: FhirId('made-on-the-main-server'),
          identifier: [PersonId.identifier(testPersonId)],
        ),
        Practitioner(
          id: FhirId(PersonId.practitionerId(testPersonId)),
          identifier: [PersonId.identifier(testPersonId)],
        ),
        _note('mine'),
        _note('theirs', author: _other),
        _note('signed-for-me', author: _other, authenticator: _me),
        _note('author-not-signer', authenticator: _other),
        _note('under-other-id', author: 'Practitioner/made-on-the-main-server'),
        _note('draft-theirs', author: _other, docStatus: 'preliminary'),
        _note('draft-mine', docStatus: 'preliminary'),
        _note('draft-mine2', docStatus: 'preliminary'),
      ],
      refusals: refused,
    );
  });

  Future<DocumentReference> stored(String id) async =>
      (await store.read(resourceType: 'DocumentReference', id: id))!
          as DocumentReference;

  Matcher refusedFor(String part) => throwsA(
    isA<AccessRefused>().having((r) => r.reason, 'reason', contains(part)),
  );

  test('its signer changes it as an amended version; every version kept '
      'and readable, oldest first', () async {
    await store.update(_amend(await stored('mine'), text: 'second'));
    await store.update(
      _amend(await stored('mine'), text: 'third', reason: 'Added the plan'),
    );
    expect(refused, isEmpty);
    final versions = await store.history(
      resourceType: 'DocumentReference',
      id: 'mine',
    );
    expect(
      [
        for (final v in versions)
          (v as DocumentReference).description?.valueString,
      ],
      ['first', 'second', 'third'],
    );
    expect(
      [
        for (final v in versions)
          (v as DocumentReference).docStatus?.valueString,
      ],
      ['final', 'amended', 'amended'],
    );
  });

  test('its authenticator is its signer: they change it, its author does '
      'not', () async {
    await store.update(_amend(await stored('signed-for-me')));
    expect(refused, isEmpty);
    await expectLater(
      store.update(_amend(await stored('author-not-signer'))),
      refusedFor('only by its signer'),
    );
  });

  test(
    'the person is matched by any Practitioner carrying their person id',
    () async {
      await store.update(_amend(await stored('under-other-id')));
      expect(refused, isEmpty);
    },
  );

  test("another clinician's signed note is refused, every way of "
      'writing it', () async {
    final changed = _amend(await stored('theirs'));
    await expectLater(store.update(changed), refusedFor('only by its signer'));
    await expectLater(store.create(changed), refusedFor('only by its signer'));
    await expectLater(
      store.writeTogether(update: [changed]),
      refusedFor('only by its signer'),
    );
    await expectLater(
      store.createAll([changed]),
      refusedFor('only by its signer'),
    );
    expect((await stored('theirs')).docStatus?.valueString, 'final');
    expect(refused, hasLength(4));
  });

  test('the change gives its reason', () async {
    await expectLater(
      store.update(
        (await stored('mine')).copyWith(docStatus: CompositionStatus.amended),
      ),
      refusedFor('reason'),
    );
    await expectLater(
      store.update(
        (await stored('mine')).copyWith(
          docStatus: CompositionStatus.amended,
          extension_: _because('  '),
        ),
      ),
      refusedFor('reason'),
    );
  });

  test('each change gives its own reason: one kept from the version '
      'before does not count, nor two reasons', () async {
    await store.update(_amend(await stored('mine')));
    final amended = await stored('mine');
    await expectLater(
      store.update(amended.copyWith(description: 'again'.toFhirString)),
      refusedFor('its own reason'),
    );
    await expectLater(
      store.update(
        amended.copyWith(
          status: DocumentReferenceStatus.enteredInError,
          docStatus: CompositionStatus.enteredInError,
        ),
      ),
      refusedFor('its own reason'),
    );
    await expectLater(
      store.update(
        amended.copyWith(
          description: 'again'.toFhirString,
          extension_: [..._because('One'), ..._because('Two')],
        ),
      ),
      refusedFor('one reason'),
    );
    await store.update(
      amended.copyWith(
        description: 'again'.toFhirString,
        extension_: _because('Added the allergy'),
      ),
    );
    await store.update(_retract(await stored('mine')));
    expect(refused, hasLength(3));
  });

  test(
    'a create of a held signed note through writeTogether is checked',
    () async {
      await expectLater(
        store.writeTogether(create: [_amend(await stored('theirs'))]),
        refusedFor('only by its signer'),
      );
    },
  );

  test('a new note names the person as author, and as authenticator if '
      'it has one', () async {
    await store.create(_note('new-mine'));
    await store.create(
      _note(
        'new-signed-by-me',
        author: _other,
        authenticator: _me,
      ).copyWith(author: [Reference(reference: _me.toFhirString)]),
    );
    expect(refused, isEmpty);
    await expectLater(
      store.create(_note('new-theirs', author: _other)),
      refusedFor('as its author'),
    );
    await expectLater(
      store.create(_note('new-for-them', authenticator: _other)),
      refusedFor('authenticated only by the person'),
    );
    await expectLater(
      store.create(_note('no-id', author: _other).copyWith(id: null)),
      refusedFor('as its author'),
    );
  });

  test('a stored note sent again unchanged is taken from anyone', () async {
    await store.update(await stored('theirs'));
    await store.update(await stored('draft-theirs'));
    expect(refused, isEmpty);
  });

  test('a change not marked amended is refused', () async {
    for (final status in [null, CompositionStatus.preliminary]) {
      await expectLater(
        store.update(
          (await stored('mine')).copyWith(
            docStatus: status,
            description: 'x'.toFhirString,
            extension_: _because('Typo'),
          ),
        ),
        refusedFor('docStatus amended'),
      );
    }
  });

  test('the patient and the signer stay the same', () async {
    await expectLater(
      store.update(
        _amend(await stored('mine')).copyWith(
          subject: Reference(reference: 'Patient/p2'.toFhirString),
        ),
      ),
      refusedFor('same patient'),
    );
    await expectLater(
      store.update(
        _amend(await stored('mine')).copyWith(
          author: [Reference(reference: _other.toFhirString)],
        ),
      ),
      refusedFor('keeps its signer'),
    );
  });

  test('its signer marks it entered in error: both statuses, a reason, the '
      'content word for word; then nobody changes it again', () async {
    await store.update(_retract(await stored('mine')));
    expect(refused, isEmpty);
    await expectLater(
      store.update(_amend(await stored('mine'))),
      refusedFor('never changed again'),
    );
    await expectLater(
      store.delete(resourceType: 'DocumentReference', id: 'mine'),
      refusedFor('never changed again'),
    );
  });

  test(
    'marking entered in error is refused when not done that way',
    () async {
      final note = await stored('signed-for-me');
      await expectLater(
        store.update(
          _retract(note).copyWith(docStatus: CompositionStatus.final_),
        ),
        refusedFor('both to entered-in-error'),
      );
      await expectLater(
        store.update(_retract(note).copyWith(description: 'y'.toFhirString)),
        refusedFor('word for word'),
      );
      await expectLater(
        store.update(_retract(note).copyWith(extension_: [])),
        refusedFor('reason'),
      );
      await expectLater(
        store.update(_retract(await stored('theirs'))),
        refusedFor('only by its signer'),
      );
    },
  );

  test('a signed note is never deleted, even by its signer', () async {
    await expectLater(
      store.delete(resourceType: 'DocumentReference', id: 'mine'),
      refusedFor('never deleted'),
    );
    expect(await stored('mine'), isNotNull);
  });

  test('a draft is changed, signed and deleted by its author', () async {
    await store.update(
      (await stored('draft-mine')).copyWith(
        description: 'edited'.toFhirString,
      ),
    );
    await store.update(
      (await stored('draft-mine')).copyWith(
        docStatus: CompositionStatus.final_,
      ),
    );
    expect(
      await store.delete(resourceType: 'DocumentReference', id: 'draft-mine2'),
      isTrue,
    );
    expect(refused, isEmpty);
  });

  test("someone else's draft is neither changed nor deleted", () async {
    await expectLater(
      store.update(
        (await stored('draft-theirs')).copyWith(
          description: 'edited'.toFhirString,
        ),
      ),
      refusedFor('only by its author'),
    );
    await expectLater(
      store.delete(resourceType: 'DocumentReference', id: 'draft-theirs'),
      refusedFor('only by its author'),
    );
  });
}
