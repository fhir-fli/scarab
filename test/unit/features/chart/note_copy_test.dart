import 'package:flutter_quill/flutter_quill.dart'
    show Attribute, ChangeSource, Document;
import 'package:flutter_quill/quill_delta.dart' show Delta;
import 'package:flutter_test/flutter_test.dart';
import 'package:scarab/features/chart/note_copy.dart';

const labelA = 'Copied from Progress note, Dr. B. Osei, Dec 7, 2026, 08:15';
const labelB = 'Copied from Nursing note, R. Achieng, Dec 7, 2026, 23:10';

/// Copied runs' values: each copy's key, the id of the note it came
/// from, then its source.
const a = 'k000000001 note-a $labelA';
const b = 'k000000002 note-b $labelB';

/// A second copy from the same note as [a].
const a2 = 'k000000003 note-a $labelA';

Map<String, dynamic> t(String text, [Map<String, dynamic>? attributes]) => {
  'insert': text,
  'attributes': ?attributes,
};

/// Plan: [Heparin 5,000 units SC q8h](copied a). Walk.
List<Map<String, dynamic>> note() => [
  t('Plan: '),
  t('Heparin 5,000 units SC q8h', {'copied': a}),
  t(' Walk.\n'),
];

/// What the writer's edit does, as flutter_quill makes it: the document
/// before and the change, from the editor itself.
(List<Map<String, dynamic>>, List<Map<String, dynamic>>) edit(
  List<Map<String, dynamic>> ops,
  Delta Function(Document d) change,
) {
  final d = Document.fromJson(ops);
  final before = d.toDelta().toJson().cast<Map<String, dynamic>>();
  return (before, change(d).toJson().cast<Map<String, dynamic>>());
}

void main() {
  const start = 6; // after "Plan: "
  const length = 26; // "Heparin 5,000 units SC q8h"

  group('copiedToUnmark', () {
    test('typing just after copied words leaves them marked', () {
      final (before, change) = edit(
        note(),
        (d) => d.insert(start + length, ' daily'),
      );
      expect(copiedToUnmark(before, change), isEmpty);
    });

    test('typed letters that carry the mark on lose it, the copied words '
        'before them keep theirs', () {
      // As the editor writes a change that carried the mark on.
      final before = note();
      final change = [
        {'retain': start + length},
        t(' daily', {'copied': a}),
      ];
      expect(copiedToUnmark(before, change), [(start + length, 6)]);
    });

    test("typing inside copied words: the whole run is the writer's now", () {
      final (before, change) = edit(note(), (d) => d.insert(start + 8, '10'));
      // The typed "10" took no mark: the run's two sides lose theirs.
      expect(copiedToUnmark(before, change), [
        (start, 8),
        (start + 10, length - 8),
      ]);
    });

    test('deleting some copied words: what is left of the run loses its '
        'mark', () {
      final (before, change) = edit(note(), (d) => d.delete(start + 22, 4));
      expect(copiedToUnmark(before, change), [(start, length - 4)]);
    });

    test('deleting all the copied words leaves nothing to unmark', () {
      final (before, change) = edit(note(), (d) => d.delete(start, length));
      expect(copiedToUnmark(before, change), isEmpty);
    });

    test('making copied words bold changes no words: the mark stays', () {
      final (before, change) = edit(
        note(),
        (d) => d.format(start, 7, Attribute.bold),
      );
      expect(copiedToUnmark(before, change), isEmpty);
    });

    test('typing away from copied words costs nothing and unmarks '
        'nothing', () {
      final (before, change) = edit(note(), (d) => d.insert(0, 'Day 3. '));
      expect(copiedToUnmark(before, change), isEmpty);
    });

    test("deleting a letter of the writer's own words beside a run leaves "
        'the run', () {
      final (before, change) = edit(note(), (d) => d.delete(start - 1, 1));
      expect(copiedToUnmark(before, change), isEmpty);
    });

    test('an edit in one run leaves another run from elsewhere marked', () {
      final ops = [
        t('Heparin', {'copied': a}),
        t('Walk', {'copied': b}),
        t('\n'),
      ];
      final (before, change) = edit(ops, (d) => d.delete(2, 1));
      expect(copiedToUnmark(before, change), [(0, 6)]);
    });
  });

  group('two copies from the same note', () {
    // X[aaa] mid [bbb]Y, each copied from the same note.
    List<Map<String, dynamic>> two() => [
      t('X'),
      t('aaa', {'copied': a}),
      t(' mid '),
      t('bbb', {'copied': a2}),
      t('Y\n'),
    ];

    test('deleting one copy and the words after it leaves the other '
        'marked', () {
      final (before, change) = edit(two(), (d) => d.delete(1, 8));
      expect(copiedToUnmark(before, change), isEmpty);
    });

    test('deleting the end of one copy and the words up to the other '
        'unmarks only what is left of the first', () {
      final (before, change) = edit(two(), (d) => d.delete(3, 6));
      expect(copiedToUnmark(before, change), [(1, 2)]);
    });

    test('typing inside one copy leaves the other marked', () {
      final (before, change) = edit(two(), (d) => d.insert(2, 'z'));
      expect(copiedToUnmark(before, change), [(1, 1), (3, 2)]);
    });

    test('two copies that touch stay apart: changing the second leaves the '
        'first marked', () {
      final touching = [
        t('Slept.', {'copied': a}),
        t('Heparin', {'copied': a2}),
        t('\n'),
      ];
      final (before, change) = edit(touching, (d) => d.delete(8, 1));
      expect(copiedToUnmark(before, change), [(6, 6)]);
    });
  });

  group('a copy over several lines is one copy', () {
    // [Line one.\nLine two.\nLine three.] copied at once.
    List<Map<String, dynamic>> lines() => [
      t('Line one.', {'copied': a}),
      t('\n'),
      t('Line two.', {'copied': a}),
      t('\n'),
      t('Line three.', {'copied': a}),
      t('\n'),
    ];

    test('fixing a word on one line unmarks every line of it', () {
      final (before, change) = edit(lines(), (d) => d.delete(15, 1));
      expect(copiedToUnmark(before, change), [(0, 9), (10, 8), (19, 11)]);
    });

    test('typing at the end of a line inside it unmarks it', () {
      final (before, change) = edit(lines(), (d) => d.insert(9, ' Yes.'));
      expect(copiedToUnmark(before, change), [(0, 9), (15, 9), (25, 11)]);
    });

    test('typing after its last line leaves it marked', () {
      final (before, change) = edit(lines(), (d) => d.insert(31, ' Yes.'));
      expect(copiedToUnmark(before, change), isEmpty);
    });
  });

  test('markedCopied marks words, not line ends', () {
    expect(
      markedCopied(
        [
          t('Pain', {'bold': true}),
          t('\n', {'list': 'bullet'}),
          t('Lungs clear\nWalk\n'),
        ],
        labelA,
        key: 'k000000001',
        source: 'note-a',
      ),
      [
        t('Pain', {'bold': true, 'copied': a}),
        t('\n', {'list': 'bullet'}),
        t('Lungs clear', {'copied': a}),
        t('\n'),
        t('Walk', {'copied': a}),
        t('\n'),
      ],
    );
  });

  test('noteCopyKey makes a new key each time', () {
    final keys = {for (var i = 0; i < 1000; i++) noteCopyKey()};
    expect(keys, hasLength(1000));
    expect(keys.every(RegExp(r'^[a-z0-9]{10}$').hasMatch), isTrue);
  });

  test('copiedSources lists each source once, in order', () {
    expect(
      copiedSources([
        t('x', {'copied': b}),
        t('y'),
        t('z', {'copied': a}),
        t('w', {'copied': b}),
        t('v', {'copied': a2}),
      ]),
      [labelB, labelA],
    );
  });

  test('copiedSourceIds lists each note copied from once, in order', () {
    expect(
      copiedSourceIds([
        t('x', {'copied': b}),
        t('y'),
        t('z', {'copied': a}),
        t('w', {'copied': b}),
        t('v', {'copied': a2}),
      ]),
      ['note-b', 'note-a'],
    );
    expect(copiedSourceIds([t('typed\n')]), isEmpty);
  });

  test('marked words go into a note through the editor with their mark', () {
    final d = Document.fromJson([t('Plan: \n')])
      ..compose(
        _delta(
          start,
          markedCopied(
            [t('Heparin\n')],
            labelA,
            key: 'k000000001',
            source: 'note-a',
          ),
        ),
        ChangeSource.local,
      );
    expect(
      d.toDelta().toJson(),
      [
        t('Plan: '),
        t('Heparin', {'copied': a}),
        t('\n\n'),
      ],
    );
  });
}

/// [ops] put in at [at].
Delta _delta(int at, List<Map<String, dynamic>> ops) {
  final d = Delta()..retain(at);
  for (final op in ops) {
    d.insert(op['insert'], (op['attributes'] as Map?)?.cast<String, dynamic>());
  }
  return d;
}
