import 'package:fhir_r4/fhir_r4.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scarab/core/fhir/fhir_store.dart';
import 'package:scarab/core/fhir/signed_note_rule.dart';
import 'package:scarab/core/security/person_id.dart';

import '../../../helpers/helpers.dart';

// A signed note is changed in place, as an amended version with a reason,
// only by its signer, and never deleted; a draft only by its author; a
// signed note names its signer and holds its words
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
  bool signer = true,
  String patient = 'Patient/p1',
  String text = 'first',
}) => DocumentReference(
  id: FhirId(id),
  status: DocumentReferenceStatus.current,
  docStatus: CompositionStatus(docStatus),
  subject: Reference(reference: patient.toFhirString),
  author: [Reference(reference: (author ?? _me).toFhirString)],
  // A signed note names its signer: its author, unless another is given.
  authenticator: !signer || (authenticator == null && docStatus != 'final')
      ? null
      : Reference(reference: (authenticator ?? author ?? _me).toFhirString),
  description: text.toFhirString,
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

  test('only the Practitioner at their person id is the person, not another '
      'carrying it', () async {
    await expectLater(
      store.update(_amend(await stored('under-other-id'))),
      refusedFor('only by its signer'),
    );
  });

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
      refusedFor('signed only by the person'),
    );
    await expectLater(
      store.create(_note('no-id', author: _other).copyWith(id: null)),
      refusedFor('as its author'),
    );
  });

  test('a stored note sent again unchanged is taken from its writer '
      'only', () async {
    await store.update(await stored('mine'));
    await store.update(await stored('draft-mine'));
    await store.update(await stored('signed-for-me'));
    expect(refused, isEmpty);
    for (final id in ['theirs', 'draft-theirs', 'author-not-signer']) {
      await expectLater(
        store.update(await stored(id)),
        refusedFor('unchanged only by its writer'),
      );
    }
  });

  test('a withdrawn note sent again: its signer if it was ever signed, else '
      'its author', () async {
    await store.update(_retract(await stored('signed-for-me')));
    await store.update(await stored('signed-for-me'));
    await store.update(
      _retract(await stored('draft-mine')).copyWith(authenticator: null),
    );
    await store.update(await stored('draft-mine'));
    expect(refused, isEmpty);
    // Withdrawn by someone as a draft naming another to sign it: its
    // author's. Signed once, then withdrawn: its signer's, not its author's.
    final device = store.deviceForTesting;
    for (final (id, author, signer) in [
      ('was-draft', _me, _other),
      ('was-signed', _other, _me),
    ]) {
      final note = _note(
        id,
        author: author,
        authenticator: signer,
        docStatus: id == 'was-draft' ? 'preliminary' : 'final',
      );
      await device.create(note);
      await device.update(_retract(note));
      await store.update(await stored(id));
    }
    final theirs = _note(
      'theirs-once',
      author: _other,
      authenticator: _me,
      docStatus: 'preliminary',
    );
    await device.create(theirs);
    await device.update(_retract(theirs));
    await expectLater(
      store.update(await stored('theirs-once')),
      refusedFor('unchanged only by its writer'),
    );
  });

  test('a withdrawn draft says why', () async {
    await expectLater(
      store.update(
        _retract(await stored('draft-mine')).copyWith(extension_: []),
      ),
      refusedFor('gives one reason'),
    );
  });

  test('tags and security labels alone are changed by the writer, without '
      'an amendment; a profile is not one of them', () async {
    FhirMeta tagged(DocumentReference n) => (n.meta ?? const FhirMeta())
        .copyWith(tag: [Coding(code: 'seen'.toFhirCode)]);
    final mine = await stored('mine');
    await store.update(mine.copyWith(meta: tagged(mine)));
    await store.update(_retract(await stored('signed-for-me')));
    final gone = await stored('signed-for-me');
    await store.update(gone.copyWith(meta: tagged(gone)));
    expect(refused, isEmpty);
    final theirs = await stored('theirs');
    await expectLater(
      store.update(theirs.copyWith(meta: tagged(theirs))),
      refusedFor('only by its writer'),
    );
    final now = await stored('mine');
    await expectLater(
      store.update(
        now.copyWith(
          meta: now.meta!.copyWith(
            profile: [FhirCanonical('http://example.org/p')],
          ),
        ),
      ),
      refusedFor('docStatus amended'),
    );
  });

  test('a signed note names its signer and holds its words', () async {
    Future<void> no(DocumentReference note, String part) =>
        expectLater(store.create(note), refusedFor(part));
    await no(_note('a', signer: false), 'names its signer');
    final linked = Attachment(url: 'https://example.org/w'.toFhirUrl);
    await no(
      _note('b').copyWith(
        content: [DocumentReferenceContent(attachment: linked)],
      ),
      'holds its words',
    );
    await no(
      _note('c').copyWith(
        content: [
          ..._note('c').content,
          DocumentReferenceContent(attachment: linked),
        ],
      ),
      'holds its words',
    );
    // Held here and pointed to as well, or neither.
    for (final attachment in [
      _note('e').content.single.attachment.copyWith(url: linked.url),
      Attachment(title: 'No words'.toFhirString),
    ]) {
      await no(
        _note('e').copyWith(
          content: [DocumentReferenceContent(attachment: attachment)],
        ),
        'holds its words',
      );
    }
    // A draft may point to them.
    await store.create(
      _note('d', docStatus: 'preliminary').copyWith(
        content: [DocumentReferenceContent(attachment: linked)],
      ),
    );
    await expectLater(
      store.update(
        (await stored('d')).copyWith(
          docStatus: CompositionStatus.final_,
          authenticator: Reference(reference: _me.toFhirString),
        ),
      ),
      refusedFor('holds its words'),
    );
  });

  test('a draft is signed only as the person, and keeps them as an '
      'author', () async {
    final draft = await stored('draft-mine');
    await expectLater(
      store.update(draft.copyWith(docStatus: CompositionStatus.final_)),
      refusedFor('names its signer'),
    );
    await expectLater(
      store.update(
        draft.copyWith(
          docStatus: CompositionStatus.final_,
          authenticator: Reference(reference: _other.toFhirString),
        ),
      ),
      refusedFor('signed only by the person'),
    );
    await expectLater(
      store.update(
        draft.copyWith(author: [Reference(reference: _other.toFhirString)]),
      ),
      refusedFor('who stays one'),
    );
    // A draft may name a colleague to sign it.
    await store.update(
      draft.copyWith(
        authenticator: Reference(reference: _other.toFhirString),
      ),
    );
    // Withdrawn, that would make the colleague its writer.
    await expectLater(
      store.update(_retract(await stored('draft-mine'))),
      refusedFor('signed only by the person'),
    );
  });

  test('a new note amended or withdrawn says why; one withdrawn names no '
      'colleague as its signer', () async {
    await expectLater(
      store.create(
        _note('a').copyWith(docStatus: CompositionStatus.amended),
      ),
      refusedFor('gives one reason'),
    );
    await expectLater(
      store.create(_retract(_note('b', authenticator: _other))),
      refusedFor('signed only by the person'),
    );
    await store.create(_retract(_note('c')));
  });

  test('an identifier beside a reference to the person is one of '
      'theirs', () async {
    Reference beside(String personId) => Reference(
      reference: _me.toFhirString,
      identifier: PersonId.identifier(personId),
    );
    await store.create(
      _note('a').copyWith(
        author: [beside(testPersonId)],
        authenticator: beside(testPersonId),
      ),
    );
    await expectLater(
      store.create(
        _note('b').copyWith(
          authenticator: beside(
            'urn:uuid:00000000-0000-4000-8000-0000000000ff',
          ),
        ),
      ),
      refusedFor('signed only by the person'),
    );
  });

  test('an identifier the staff record carries may stand beside it; one '
      'beside a stored signer is not asked about', () async {
    final badge = Identifier(
      system: FhirUri('http://example.org/badge'),
      value: FhirString('77'),
    );
    Reference me(Identifier i) =>
        Reference(reference: _me.toFhirString, identifier: i);
    final device = store.deviceForTesting;
    final note = _note('a').copyWith(authenticator: me(badge));
    await expectLater(
      store.create(note),
      refusedFor('signed only by the person'),
    );
    final record =
        (await store.read(
              resourceType: 'Practitioner',
              id: PersonId.practitionerId(testPersonId),
            ))!
            as Practitioner;
    await device.update(
      record.copyWith(identifier: [...record.identifier!, badge]),
    );
    await store.create(note);
    // The badge comes off the record: the note is still its signer's.
    await device.update(record);
    await store.update(_amend(await stored('a')));
  });

  test("the id of a deleted draft is its last author's", () async {
    final device = store.deviceForTesting;
    DocumentReference draft(String id, String author) =>
        _note(id, docStatus: 'preliminary', author: author);
    Future<void> gone(String id) =>
        device.delete(resourceType: 'DocumentReference', id: id);
    // Mine first, theirs last.
    await device.create(draft('handed-on', _me));
    await device.update(draft('handed-on', _other));
    await gone('handed-on');
    await expectLater(
      store.create(draft('handed-on', _me)),
      refusedFor('The id of a deleted draft'),
    );
  });

  test("a deleted draft's id is used again only by its author", () async {
    final device = store.deviceForTesting;
    for (final id in ['draft-theirs', 'draft-mine']) {
      await device.delete(resourceType: 'DocumentReference', id: id);
    }
    await store.create(_note('draft-mine', docStatus: 'preliminary'));
    await expectLater(
      store.create(_note('draft-theirs', docStatus: 'preliminary')),
      refusedFor('The id of a deleted draft'),
    );
  });

  group('a note says it replaces another', () {
    DocumentReference over(String target, {String id = 'new'}) =>
        _note(id, docStatus: 'preliminary').copyWith(
          relatesTo: [
            DocumentReferenceRelatesTo(
              code: DocumentRelationshipType.replaces,
              target: Reference(reference: target.toFhirString),
            ),
          ],
        );

    test('only a draft of their own, named plainly', () async {
      await store.create(over('DocumentReference/draft-mine'));
      expect(refused, isEmpty);
      for (final (target, why) in [
        ('DocumentReference/draft-theirs', 'its own author wrote'),
        ('DocumentReference/mine', 'amended in place'),
        ('https://example.org/DocumentReference/mine', 'names the one'),
        ('DocumentReference/draft-mine/_history/1', 'names the one'),
      ]) {
        await expectLater(
          store.create(over(target, id: 'other')),
          refusedFor(why),
        );
      }
    });

    test('and that draft is not signed while it does', () async {
      await store.create(over('DocumentReference/draft-mine'));
      final signed = (await stored('draft-mine')).copyWith(
        docStatus: CompositionStatus.final_,
        authenticator: Reference(reference: _me.toFhirString),
      );
      await expectLater(
        store.update(signed),
        refusedFor('says it replaces this draft'),
      );
      // The link dropped in the same write, it is.
      await store.writeTogether(
        update: [
          _note('new', docStatus: 'preliminary'),
          signed,
        ],
      );
      expect((await stored('draft-mine')).docStatus?.valueString, 'final');
    });
  });

  test('a note written twice in one write is checked against the '
      'first', () async {
    final draft = await stored('draft-mine');
    await expectLater(
      store.writeTogether(
        update: [
          draft.copyWith(
            docStatus: CompositionStatus.final_,
            authenticator: Reference(reference: _me.toFhirString),
          ),
          draft.copyWith(description: 'after'.toFhirString),
        ],
      ),
      refusedFor('docStatus amended'),
    );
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
    // The name beside the reference is part of who signed.
    await expectLater(
      store.update(
        _amend(await stored('mine')).copyWith(
          authenticator: Reference(
            reference: _me.toFhirString,
            display: 'Someone else'.toFhirString,
          ),
        ),
      ),
      refusedFor('keeps its signer'),
    );
    await expectLater(
      store.update(
        _amend(await stored('mine')).copyWith(
          context: DocumentReferenceContext(
            encounter: [Reference(reference: 'Encounter/e1'.toFhirString)],
          ),
        ),
      ),
      refusedFor('same patient and visit'),
    );
    await expectLater(
      store.update(
        _amend(await stored('mine')).copyWith(
          status: DocumentReferenceStatus.superseded,
        ),
      ),
      refusedFor('status current'),
    );
  });

  test('its signer marks it entered in error: both statuses, a reason, the '
      'content word for word; then nobody changes it again', () async {
    await store.update(_retract(await stored('mine')));
    expect(refused, isEmpty);
    await expectLater(
      store.update(
        _amend(
          await stored('mine'),
        ).copyWith(status: DocumentReferenceStatus.current),
      ),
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
        authenticator: Reference(reference: _me.toFhirString),
      ),
    );
    expect(
      await store.delete(resourceType: 'DocumentReference', id: 'draft-mine2'),
      isTrue,
    );
    expect(refused, isEmpty);
  });

  test("nobody makes someone else's draft theirs by adding themselves as "
      'an author', () async {
    final draft = await stored('draft-theirs');
    await expectLater(
      store.update(
        draft.copyWith(
          author: [
            ...draft.author!,
            Reference(reference: _me.toFhirString),
          ],
        ),
      ),
      refusedFor('only by its author'),
    );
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
