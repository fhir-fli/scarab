// The rule that puts a draft note back together after one device's save
// took the whole record (draft_rebuild.dart; Grey 2026-12-30 for the note
// pane, 2026-12-31 for a draft after a sync clash).

import 'package:fhir_r4/fhir_r4.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scarab/core/fhir/fhir_store.dart';
import 'package:scarab/core/fhir/note_xhtml.dart' show notePlainText;
import 'package:scarab/core/security/person_id.dart';
import 'package:scarab/core/security/sign_in_audit.dart';
import 'package:scarab/features/chart/chart_data.dart' show noteText;
import 'package:scarab/features/chart/draft_rebuild.dart';
import 'package:scarab/features/chart/note_writer.dart';

import '../../../helpers/helpers.dart';

const _names = ['Interval history', 'Physical exam', 'Assessment & plan'];
const _me = AuditPerson(
  practitionerId: 'me',
  personId: testPersonId,
  name: 'Achieng',
);
const _other = AuditPerson(
  practitionerId: 'other',
  personId: 'urn:uuid:00000000-0000-4000-8000-000000000002',
  name: 'Okello',
);

ProgressNote _note(List<String> parts, {AuditPerson author = _me}) =>
    ProgressNote(
      id: 'n1',
      patientId: 'p1',
      author: author,
      names: _names,
      parts: parts,
      language: 'en',
    );

List<String> _parts(Resource? r) =>
    ProgressNote.partsOf(noteText(r! as DocumentReference)?.text ?? '', _names);

/// A draft both devices started from (version 1), this phone's save
/// (version 2, saved as the person) and the other device's, which came
/// down by sync (version 3, with no saver, as a sync writes it).
class _History {
  _History(this.device, this.store);
  final DeviceStore device;
  final FhirStore store;

  static Future<_History> make({
    List<String> theirs = const ['a', 'theirs', ''],
    bool signed = false,
    AuditPerson author = _me,
    FhirStore Function(DeviceStore device)? wrap,
  }) async {
    final device = await memoryDevice();
    final seed = [
      Patient(id: FhirId('p1')),
      // The person's own Practitioner: a note names it as its author.
      Practitioner(
        id: FhirId('me'),
        identifier: [
          Identifier(
            system: FhirUri(PersonId.system),
            value: FhirString(testPersonId),
          ),
        ],
      ),
    ];
    final store = wrap?.call(device) ?? await memoryStore(device: device);
    for (final r in seed) {
      await device.create(r);
    }
    final at = DateTime(2026, 12, 31, 8);
    // Another person's draft is not this person's to write: its versions
    // are put in the store unchecked.
    final mine = author == _me;
    final v1 = _note(['a', '', ''], author: author).record(at);
    final held1 = mine ? await store.create(v1) : await device.create(v1);
    final v2 = _note(
      ['a', '', 'mine'],
      author: author,
    ).record(at, held: held1 as DocumentReference);
    final held2 = mine ? await store.update(v2) : await device.update(v2);
    await device.update(
      _note(
        theirs,
        author: author,
      ).record(at, held: held2 as DocumentReference, signed: signed),
    );
    return _History(device, store);
  }

  Future<Resource?> now() =>
      store.read(resourceType: 'DocumentReference', id: 'n1');

  Future<DraftRebuild> rebuild() => rebuildLostDraft(
    store: store,
    me: _me,
    lost: (key: 'DocumentReference/n1', first: '2', last: '2'),
    clock: () => DateTime(2026, 12, 31, 9),
  );
}

/// A store in which another save of the draft lands just before the
/// first change made through it.
class _Racing extends FhirStore {
  _Racing({required super.device})
    : _device = device,
      super(personId: testPersonId, access: clinicianAccess, onRefused: (_) {});

  final DeviceStore _device;
  bool armed = false;

  @override
  Future<Resource> update(Resource resource, {String? ifVersion}) async {
    if (armed) {
      armed = false;
      final held = await _device.read(
        resourceType: 'DocumentReference',
        id: 'n1',
      );
      await _device.update(
        _note([
          'a',
          'theirs',
          'theirs again',
        ]).record(
          DateTime(2026, 12, 31, 8, 30),
          held: held! as DocumentReference,
        ),
      );
    }
    return super.update(resource, ifVersion: ifVersion);
  }
}

NotePartOps _p(String words) => [
  if (words.isNotEmpty) {'insert': '$words\n'},
];

List<String> _rebuilt(
  List<String> base,
  List<String> mine,
  List<String> theirs,
) => [
  for (final part in rebuiltParts(
    base: base.map(_p).toList(),
    mine: mine.map(_p).toList(),
    theirs: theirs.map(_p).toList(),
  ))
    notePlainText(part).trim(),
];

void main() {
  test("a part only this phone changed keeps this phone's words", () {
    expect(_rebuilt(['a', '', ''], ['a', '', 'mine'], ['a', '', '']), [
      'a',
      '',
      'mine',
    ]);
  });

  test('a part only the other device changed keeps its words', () {
    expect(_rebuilt(['a', '', ''], ['a', '', ''], ['a', 'theirs', '']), [
      'a',
      'theirs',
      '',
    ]);
  });

  test("a part both changed keeps both, this phone's first", () {
    expect(_rebuilt(['a', '', ''], ['a mine', '', ''], ['a theirs', '', '']), [
      'a mine\na theirs',
      '',
      '',
    ]);
  });

  test('words this phone deleted stay deleted when the other device left '
      'the part alone', () {
    expect(_rebuilt(['a', 'b', ''], ['a', '', ''], ['a', 'b', '']), [
      'a',
      '',
      '',
    ]);
  });

  test('a part this phone emptied and the other device changed keeps the '
      "other device's words", () {
    expect(_rebuilt(['a', 'b', ''], ['a', '', ''], ['a', 'b more', '']), [
      'a',
      'b more',
      '',
    ]);
  });

  test('both made the same change: kept once', () {
    expect(_rebuilt(['a', '', ''], ['a', 'same', ''], ['a', 'same', '']), [
      'a',
      'same',
      '',
    ]);
  });

  test('words inside other words are not the same words: both kept', () {
    expect(_rebuilt(['', '', ''], ['', 'tender', ''], ['', 'non-tender', '']), [
      '',
      'tender\nnon-tender',
      '',
    ]);
  });

  test('rebuilt twice: nothing is added twice', () {
    final once = _rebuilt(['a', '', ''], ['a mine', '', ''], [
      'a theirs',
      '',
      '',
    ]);
    expect(_rebuilt(['a', '', ''], ['a mine', '', ''], once), once);
  });

  test('a new draft (nothing both started from): both kept', () {
    expect(_rebuilt(['', '', ''], ['mine', '', ''], ['theirs', 'x', '']), [
      'mine\ntheirs',
      'x',
      '',
    ]);
  });

  group('a draft in the store', () {
    test(
      'this phone\u2019s words are put back and saved as a new version',
      () async {
        final h = await _History.make();
        expect(await h.rebuild(), DraftRebuild.saved);
        final now = await h.now();
        expect(_parts(now), ['a', 'theirs', 'mine']);
        expect(now!.meta?.versionId?.valueString, '4');
        expect(
          (now as DocumentReference).docStatus?.valueString,
          'preliminary',
        );
        // Again: nothing is missing, nothing is saved.
        expect(await h.rebuild(), DraftRebuild.nothingMissing);
        expect((await h.now())!.meta?.versionId?.valueString, '4');
      },
    );

    test('signed on the other device: left as it is, no save tried', () async {
      final h = await _History.make(signed: true);
      expect(await h.rebuild(), DraftRebuild.left);
      final now = await h.now();
      expect(now!.meta?.versionId?.valueString, '3');
      expect((now as DocumentReference).docStatus?.valueString, 'final');
    });

    test('another person\u2019s draft: left as it is', () async {
      final h = await _History.make(author: _other);
      expect(await h.rebuild(), DraftRebuild.left);
      expect((await h.now())!.meta?.versionId?.valueString, '3');
    });

    test('a save that lands between the read and the save is not written '
        'over: the draft is read and rebuilt again', () async {
      late _Racing racing;
      final h = await _History.make(
        wrap: (device) => racing = _Racing(device: device),
      );
      racing.armed = true;
      expect(await h.rebuild(), DraftRebuild.saved);
      expect(_parts(await h.now()), ['a', 'theirs', 'mine\ntheirs again']);
    });
  });
}
