// The expected XHTML is split across adjacent strings with no space
// between tags on purpose.
// ignore_for_file: missing_whitespace_between_adjacent_strings

import 'package:fhir_r4/fhir_r4.dart' show FhirXhtml;
import 'package:flutter_quill/flutter_quill.dart' show Document;
import 'package:flutter_quill/quill_delta.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scarab/core/fhir/note_xhtml.dart';

/// [ops] as Quill itself keeps them: built with Delta.insert, which joins
/// neighbouring inserts with the same formats.
List<Map<String, dynamic>> quill(List<Map<String, dynamic>> ops) {
  final delta = Delta();
  for (final op in ops) {
    delta.insert(op['insert'], op['attributes'] as Map<String, dynamic>?);
  }
  return delta.toJson().cast<Map<String, dynamic>>();
}

Map<String, dynamic> t(String text, [Map<String, dynamic>? a]) => {
  'insert': text,
  'attributes': ?a,
};

Map<String, dynamic> nl([Map<String, dynamic>? a]) => t('\n', a);

/// Labels of where copied words came from.
/// Copied runs' values: the copy's key, the id of the note copied from,
/// then where the words came from.
const src =
    'k3f9a2c1zz 7f3e-a1.b2 Copied from Progress note, Dr. B. Osei, Dec 7, '
    '2026, 08:15';
const src2 =
    'p0q9r8s7t6 n2 Copied from Nursing note, R. Achieng, Dec 7, 2026, '
    '23:10 & "x"';

void main() {
  // Every format the note editor offers, alone and together, and every
  // shape of list. Each must be a legal narrative and come back exactly.
  final notes = <String, List<Map<String, dynamic>>>{
    'plain': [t('Afebrile overnight. Tolerating diet.\n')],
    'bold': [
      t('Small left pneumothorax', {'bold': true}),
      nl(),
    ],
    'italic': [
      t('improving', {'italic': true}),
      nl(),
    ],
    'underline': [
      t('recheck', {'underline': true}),
      nl(),
    ],
    'strike': [
      t('old plan', {'strike': true}),
      nl(),
    ],
    'underline and strike': [
      t('both', {'underline': true, 'strike': true}),
      nl(),
    ],
    'colour': [
      t('Allergy: penicillin', {'color': '#FFD32F2F'}),
      nl(),
    ],
    'see-through colour': [
      t('faint', {'color': '#80D32F2F'}),
      nl(),
    ],
    'background': [
      t('NPO', {'background': '#FFFFEB3B'}),
      nl(),
    ],
    'named sizes': [
      t('s', {'size': 'small'}),
      t('l', {'size': 'large'}),
      t('h', {'size': 'huge'}),
      nl(),
    ],
    // flutter_quill stores a picked number size as a double.
    'number size': [
      t('Big', {'size': 18.0}),
      nl(),
    ],
    'half size': [
      t('Mid', {'size': 14.5}),
      nl(),
    ],
    'font': [
      t('Mono', {'font': 'monospace'}),
      nl(),
    ],
    'web link': [
      t('WHO guideline', {'link': 'https://www.who.int/'}),
      nl(),
    ],
    'record link': [
      t('the film', {'link': 'DiagnosticReport/abc-1'}),
      nl(),
    ],
    'everything at once': [
      t('Code status: DNR', {
        'bold': true,
        'italic': true,
        'underline': true,
        'strike': true,
        'color': '#FFD32F2F',
        'background': '#FFFFEB3B',
        'size': 'large',
        'font': 'serif',
        'link': 'https://example.org/dnr',
      }),
      nl(),
    ],
    'heading': [
      t('Assessment'),
      nl({'header': 2}),
      t('Rib fractures 7–9.\n'),
    ],
    'centred and right': [
      t('Title'),
      nl({'align': 'center'}),
      t('Signed'),
      nl({'align': 'right'}),
    ],
    'right to left': [
      t('ألم في الصدر'),
      nl({'direction': 'rtl'}),
    ],
    'indented paragraph': [
      t('Note'),
      nl({'indent': 2}),
    ],
    'bullets': [
      t('Chest tube to suction'),
      nl({'list': 'bullet'}),
      t('Repeat film AM'),
      nl({'list': 'bullet'}),
    ],
    'numbered': [
      t('Analgesia'),
      nl({'list': 'ordered'}),
      t('Incentive spirometry'),
      nl({'list': 'ordered'}),
    ],
    'nested': [
      t('Pain'),
      nl({'list': 'bullet'}),
      t('paracetamol 1 g q6h'),
      nl({'list': 'ordered', 'indent': 1}),
      t('ibuprofen 400 mg q8h'),
      nl({'list': 'ordered', 'indent': 1}),
      t('Lungs'),
      nl({'list': 'bullet'}),
    ],
    'a skipped level': [
      t('top'),
      nl({'list': 'bullet'}),
      t('two down'),
      nl({'list': 'bullet', 'indent': 2}),
      t('top again'),
      nl({'list': 'bullet'}),
    ],
    'starts indented': [
      t('deep'),
      nl({'list': 'ordered', 'indent': 1}),
    ],
    'bullets then numbers': [
      t('a'),
      nl({'list': 'bullet'}),
      t('b'),
      nl({'list': 'ordered'}),
    ],
    'empty bullet': [
      t('a'),
      nl({'list': 'bullet'}),
      nl({'list': 'bullet'}),
    ],
    // Typed in flutter_quill: a, Enter, Enter, x, then x indented.
    'empty bullet before a sub-item': [
      t('a'),
      nl({'list': 'bullet'}),
      nl({'list': 'bullet'}),
      t('x'),
      nl({'list': 'bullet', 'indent': 1}),
    ],
    'centred empty bullet before a sub-item': [
      t('a'),
      nl({'list': 'bullet'}),
      nl({'list': 'bullet', 'align': 'center'}),
      t('x'),
      nl({'list': 'bullet', 'indent': 1}),
    ],
    'deepest indent': [
      t('five'),
      nl({'list': 'bullet', 'indent': 5}),
    ],
    'list then text': [
      t('item'),
      nl({'list': 'bullet'}),
      t('After the list.\n'),
    ],
    'blank lines, accents and symbols': [
      t('Línea uno\n\nNiño, dolor torácico ≥ 3 días & <2 cm "x" \'y\'\n'),
    ],
    'bold across lines': [
      t('Sinus tachycardia 126.', {'bold': true}),
      t('\nNo ST changes.\n'),
    ],
    'copied, with formats inside and words around': [
      t('Plan: '),
      t('Heparin 5,000 units SC ', {'copied': src}),
      t('q8h', {'copied': src, 'bold': true, 'link': 'https://a.example/'}),
      t(' — continue.\n'),
      t('Chest tube to suction', {'copied': src2}),
      nl({'list': 'bullet'}),
    ],
  };

  group('a note comes back exactly', () {
    for (final MapEntry(key: name, value: ops) in notes.entries) {
      test(name, () {
        final xhtml = deltaToXhtml(ops);
        expect(
          FhirXhtml.narrativeProblems(xhtml, requireContent: false),
          isEmpty,
          reason: xhtml,
        );
        expect(xhtmlToDelta(xhtml), quill(ops), reason: xhtml);
      });
    }
  });

  test('a note as flutter_quill keeps it comes back as it was', () {
    final document = Document.fromJson(notes['everything at once']!)
      ..insert(0, 'Plan: ');
    final ops = document.toDelta().toJson().cast<Map<String, dynamic>>();
    final back = Document.fromJson(xhtmlToDelta(deltaToXhtml(ops)));
    expect(back.toDelta(), document.toDelta());
  });

  group('the XHTML written', () {
    test('styles are inline, in the form FHIR shows', () {
      expect(
        deltaToXhtml([
          t('x', {
            'bold': true,
            'underline': true,
            'color': '#FFD32F2F',
            'size': 'large',
          }),
          nl({'align': 'center'}),
        ]),
        '<div xmlns="http://www.w3.org/1999/xhtml">'
        '<p style="text-align: center"><b><span style="text-decoration: '
        'underline; color: #d32f2f; font-size: 1.5em">x</span></b></p></div>',
      );
    });

    test('a nested list sits inside its parent item', () {
      expect(
        deltaToXhtml(notes['nested']!),
        '<div xmlns="http://www.w3.org/1999/xhtml"><ul><li>Pain<ol>'
        '<li>paracetamol 1 g q6h</li><li>ibuprofen 400 mg q8h</li></ol>'
        '</li><li>Lungs</li></ul></div>',
      );
    });

    test('copied words are a span with class copied and their source as '
        'its title, outside every other format', () {
      expect(
        deltaToXhtml([
          t('q8h', {'copied': src2, 'bold': true}),
          nl(),
        ]),
        '<div xmlns="http://www.w3.org/1999/xhtml"><p><span class="copied '
        'p0q9r8s7t6 from-n2" '
        'title="Copied from Nursing note, R. Achieng, Dec 7, 2026, 23:10 '
        '&amp; &quot;x&quot;"><b>q8h</b></span></p></div>',
      );
    });

    test('no HTML named entities, only XML escapes', () {
      final xhtml = deltaToXhtml([t('a & b < c > d "e"  f\n')]);
      expect(xhtml, contains('a &amp; b &lt; c &gt; d &quot;e&quot;  f'));
      expect(xhtml, isNot(contains('&nbsp;')));
    });
  });

  group('refused, never cleaned', () {
    final refused = <String, List<Map<String, dynamic>>>{
      'a script link': [
        t('x', {'link': 'javascript:alert(1)'}),
        nl(),
      ],
      'a data link': [
        t('x', {'link': 'data:text/html,<script>'}),
        nl(),
      ],
      'a picture': [
        {
          'insert': {'image': 'https://tracker.example/p.gif'},
        },
        nl(),
      ],
      'a format not offered': [
        t('x', {'code': true}),
        nl(),
      ],
      'a check list': [
        t('x'),
        nl({'list': 'checked'}),
      ],
      'a heading in a list': [
        t('x'),
        nl({'header': 1, 'list': 'bullet'}),
      ],
      'a colour by name': [
        t('x', {'color': 'red'}),
        nl(),
      ],
      'a style smuggled in a font': [
        t('x', {'font': 'a; background: url(https://t.example/p)'}),
        nl(),
      ],
      'a size with a unit': [
        t('x', {'size': '1em'}),
        nl(),
      ],
      'a size as text': [
        t('x', {'size': '18'}),
        nl(),
      ],
      'a size as a whole number': [
        t('x', {'size': 18}),
        nl(),
      ],
      'a size of nothing': [
        t('x', {'size': 0.0}),
        nl(),
      ],
      'a colour in lower case': [
        t('x', {'color': '#ffd32f2f'}),
        nl(),
      ],
      'a colour without alpha': [
        t('x', {'color': '#D32F2F'}),
        nl(),
      ],
      'a font name ending in a space': [
        t('x', {'font': 'serif '}),
        nl(),
      ],
      'bold on a line end': [
        t('x\n', {'bold': true}),
      ],
      'a link on a list line end': [
        t('x'),
        nl({'list': 'bullet', 'link': 'https://a.example/'}),
      ],
      'deeper than the editor goes': [
        t('x'),
        nl({'list': 'bullet', 'indent': 6}),
      ],
      'a NUL': [t('a\u0000b\n')],
      'a vertical tab': [t('a\u000bb\n')],
      'a non-character': [t('a\ufffeb\n')],
      'half a surrogate pair': [t('a\ud800b\n')],
      'a carriage return': [t('a\rb\n')],
      'a control character in a link': [
        t('x', {'link': 'https://a.b/\u0001'}),
        nl(),
      ],
      'no line end': [t('x')],
      'a copied mark with no source': [
        t('x', {'copied': ''}),
        nl(),
      ],
      'a copied mark with no key': [
        t('x', {'copied': 'Copied from a note'}),
        nl(),
      ],
      'a copied mark with a key of other letters': [
        t('x', {'copied': 'K3F9A2C1ZZ Copied from a note'}),
        nl(),
      ],
      'a copied mark with a key and no source': [
        t('x', {'copied': 'k3f9a2c1zz '}),
        nl(),
      ],
      'a copied mark with a key and a note but no source': [
        t('x', {'copied': 'k3f9a2c1zz n2 '}),
        nl(),
      ],
      'a copied mark whose note is not an id': [
        t('x', {'copied': 'k3f9a2c1zz n/2 Copied from a note'}),
        nl(),
      ],
      'a copied mark whose note id is too long': [
        t('x', {'copied': 'k3f9a2c1zz ${'n' * 65} Copied from a note'}),
        nl(),
      ],
      'a copied mark that is not words': [
        t('x', {'copied': true}),
        nl(),
      ],
      'a copied source on two lines': [
        t('x', {'copied': 'k3f9a2c1zz n2 a\nb'}),
        nl(),
      ],
      'a copied source too long': [
        t('x', {'copied': 'k3f9a2c1zz n2 ${'a' * 301}'}),
        nl(),
      ],
      'a copied mark on a line end': [
        t('x'),
        nl({'copied': src}),
      ],
    };
    for (final MapEntry(key: name, value: ops) in refused.entries) {
      test(name, () {
        expect(() => deltaToXhtml(ops), throwsA(isA<NoteXhtmlRefusal>()));
      });
    }

    final foreign = <String, String>{
      'a script': '<script>alert(1)</script>',
      'a click handler': '<p onclick="alert(1)">x</p>',
      'an outside picture': '<p><img src="https://tracker.example/p.gif"/></p>',
      'a picture in a style':
          '<p><span style="background: url(https://t.example/p)">x</span></p>',
      'a script link': '<p><a href="javascript:alert(1)">x</a></p>',
      'a table': '<table><tr><td>x</td></tr></table>',
      'a br with a handler': '<p>a<br onclick="alert(1)"/>b</p>',
      'a br holding a script': '<p>a<br><script>alert(1)</script></br>b</p>',
      'an unmarked level with a handler':
          '<ul><li onclick="alert(1)"><ul><li>x</li></ul></li></ul>',
      'an unmarked level with words': '<ul><li style="list-style-type: none">w<ul><li>x</li></ul></li></ul>',
      'words after a sub-list': '<ul><li>a<ul><li>x</li></ul>b</li></ul>',
      'an HTML entity': '<p>a&nbsp;b</p>',
      'a reference to a control character': '<p>&#x1;</p>',
      'ten lists deep': '${'<ul><li>' * 10}x${'</li></ul>' * 10}',
      'a huge indent': '<p style="padding-left: 99em">x</p>',
      'a size of nothing': '<p><span style="font-size: 0px">x</span></p>',
      'a reference past the last character': '<p>&#9999999;</p>',
      'a hex reference past the last character': '<p>&#x110000;</p>',
      'a size written another way':
          '<p><span style="font-size: 18.50px">x</span></p>',
      'a size with a leading zero':
          '<p><span style="font-size: 018px">x</span></p>',
      'an unmarked level in a numbered list':
          '<ol><li style="list-style-type: none"><ol><li>x</li></ol></li></ol>',
      'a span of another class': '<p><span class="red" title="t">x</span></p>',
      'a copied span with no source':
          '<p><span class="copied k3f9a2c1zz from-n2">x</span></p>',
      'a copied span with no note copied from':
          '<p><span class="copied k3f9a2c1zz" title="t">x</span></p>',
      'a copied span whose note is not an id':
          '<p><span class="copied k3f9a2c1zz from-n;2" title="t">x</span></p>',
      'a copied span with more after its note':
          '<p><span class="copied k3f9a2c1zz from-n2 red" title="t">x</span>'
          '</p>',
      'a copied span with no key':
          '<p><span class="copied" title="t">x</span></p>',
      'a copied span with a key that is not one':
          '<p><span class="copied k3;x" title="t">x</span></p>',
      'a copied span with a style too':
          '<p><span class="copied k3f9a2c1zz from-n2" title="t" style="color: #d32f2f">x</span>'
          '</p>',
      'a copied span with a handler': '<p><span class="copied k3f9a2c1zz from-n2" title="t" onclick="alert(1)">x</span></p>',
      'a copied span inside a copied span':
          '<p><span class="copied k3f9a2c1zz from-n2" title="a">'
          '<span class="copied p0q9r8s7t6 from-n3" title="b">'
          'x</span></span></p>',
      'a title on a plain span': '<p><span title="t">x</span></p>',
    };
    for (final MapEntry(key: name, value: body) in foreign.entries) {
      test('reading $name', () {
        expect(
          () => xhtmlToDelta(
            '<div xmlns="http://www.w3.org/1999/xhtml">$body</div>',
          ),
          throwsA(isA<NoteXhtmlRefusal>()),
        );
      });
    }

    test('reading a div with attributes of its own', () {
      expect(
        () => xhtmlToDelta(
          '<div xmlns="http://www.w3.org/1999/xhtml" onclick="alert(1)">'
          '<p>x</p></div>',
        ),
        throwsA(isA<NoteXhtmlRefusal>()),
      );
    });

    final outside = <String, String>{
      'a DOCTYPE': '<!DOCTYPE div>',
      'a DOCTYPE naming an outside entity':
          '<!DOCTYPE div [<!ENTITY e SYSTEM "https://evil.example/x">]>',
      'a stylesheet instruction': '<?xml-stylesheet type="text/css" href="https://evil.example/x.css"?>',
    };
    for (final MapEntry(key: name, value: before) in outside.entries) {
      test('reading $name before the div', () {
        expect(
          () => xhtmlToDelta(
            '$before<div xmlns="http://www.w3.org/1999/xhtml"><p>x</p></div>',
          ),
          throwsA(isA<NoteXhtmlRefusal>()),
        );
      });
    }

    test('reading a comment after the div', () {
      expect(
        () => xhtmlToDelta(
          '<div xmlns="http://www.w3.org/1999/xhtml"><p>x</p></div><!-- hi -->',
        ),
        throwsA(isA<NoteXhtmlRefusal>()),
      );
    });

    test('reading something that is not an XHTML div', () {
      expect(() => xhtmlToDelta('<p>x</p>'), throwsA(isA<NoteXhtmlRefusal>()));
      expect(() => xhtmlToDelta('<div>x'), throwsA(isA<NoteXhtmlRefusal>()));
    });
  });

  test('strong, em and br, which other systems write, are read', () {
    expect(
      xhtmlToDelta(
        '<div xmlns="http://www.w3.org/1999/xhtml"><p><strong>a</strong>'
        '<br/><em>b</em></p></div>',
      ),
      quill([
        t('a', {'bold': true}),
        nl(),
        t('b', {'italic': true}),
        nl(),
      ]),
    );
  });

  group('a note in parts', () {
    const x = 'xmlns="http://www.w3.org/1999/xhtml"';
    final parts = [
      (name: 'Interval history', ops: notes['everything at once']!),
      (name: 'Physical exam', ops: [nl()]),
      (name: 'Assessment & plan', ops: notes['nested']!),
    ];

    test('every part comes back with its name; an empty one is left out', () {
      final xhtml = notePartsToXhtml(parts);
      expect(
        FhirXhtml.narrativeProblems(xhtml, requireContent: false),
        isEmpty,
        reason: xhtml,
      );
      final back = xhtmlToNoteParts(xhtml);
      expect(
        [for (final p in back) p.name],
        [
          'Interval history',
          'Assessment & plan',
        ],
      );
      expect(back[0].ops, quill(parts[0].ops));
      expect(back[1].ops, quill(parts[2].ops));
    });

    test('each part is a div, its name an h2 first', () {
      expect(
        notePartsToXhtml([
          (name: 'Plan', ops: [t('Walk'), nl()]),
        ]),
        '<div $x><div><h2>Plan</h2><p>Walk</p></div></div>',
      );
    });

    test('a heading the writer made stays words of the part', () {
      final ops = [
        t('Big'),
        nl({'header': 2}),
        t('x'),
        nl(),
      ];
      final back = xhtmlToNoteParts(
        notePartsToXhtml([(name: 'Plan', ops: ops)]),
      );
      expect(back.single.name, 'Plan');
      expect(back.single.ops, quill(ops));
    });

    final refused = <String, String>{
      'words outside a part': '<p>x</p>',
      'a part with attributes': '<div class="a"><h2>A</h2><p>x</p></div>',
      'a part without a name': '<div><p>x</p></div>',
      'a name with attributes': '<div><h2 style="color: #000000">A</h2></div>',
      'a name with formatting': '<div><h2><b>A</b></h2></div>',
      'a part holding a script': '<div><h2>A</h2><script>x</script></div>',
    };
    for (final MapEntry(key: name, value: inner) in refused.entries) {
      test('refused: $name', () {
        expect(
          () => xhtmlToNoteParts('<div $x>$inner</div>'),
          throwsA(isA<NoteXhtmlRefusal>()),
        );
      });
    }

    test('refused: a part name XML cannot hold', () {
      expect(
        () => notePartsToXhtml([
          (name: 'A\u0000', ops: [t('x'), nl()]),
        ]),
        throwsA(isA<NoteXhtmlRefusal>()),
      );
    });
  });

  // The editor makes formats the writer refuses (a pasted web page, the
  // keyboard shortcuts, its own link-making); noteOpsKept takes out exactly
  // those, so a note is never left unsaveable.
  group('noteOpsKept', () {
    // What flutter_quill 11.6.0 makes: DeltaX.fromHtml (paste) writes
    // sizes as text and align left; the shortcuts write code, code-block,
    // blockquote and list "unchecked" (editor_keyboard_shortcut_actions).
    final cases =
        <String, (List<Map<String, dynamic>>, List<Map<String, dynamic>>)>{
          'a pasted size as text is kept as a number': (
            [
              t('Big', {'size': '16'}),
              nl(),
            ],
            [
              t('Big', {'size': 16.0}),
              nl(),
            ],
          ),
          'a copied mark is kept; one with no source goes': (
            [
              t('Heparin', {'copied': src}),
              t(' and ', {'copied': 'Copied with no key'}),
              nl(),
            ],
            [
              t('Heparin', {'copied': src}),
              t(' and \n'),
            ],
          ),
          'pasted align left, the default, goes': (
            [
              t('Left'),
              nl({'align': 'left'}),
            ],
            [t('Left\n')],
          ),
          'inline code goes, bold beside it stays': (
            [
              t('x', {'code': true, 'bold': true}),
              nl(),
            ],
            [
              t('x', {'bold': true}),
              nl(),
            ],
          ),
          'a code block, a quote and a checklist line go': (
            [
              t('a'),
              nl({'code-block': true}),
              t('b'),
              nl({'blockquote': true}),
              t('c'),
              nl({'list': 'unchecked'}),
            ],
            [t('a\nb\nc\n')],
          ),
          'a link the writer refuses goes; the words stay': (
            [
              t('http:', {'link': 'http:'}),
              t(' and '),
              t('page', {'link': 'https://who.int'}),
              nl(),
            ],
            [
              t('http: and '),
              t('page', {'link': 'https://who.int'}),
              nl(),
            ],
          ),
          'a pasted CSS colour is kept as Quill writes it': (
            [
              t('High', {'color': '#c00000', 'background': '#ff0'}),
              nl(),
            ],
            [
              t('High', {'color': '#FFC00000', 'background': '#FFFFFF00'}),
              nl(),
            ],
          ),
          'a picture goes': (
            [
              t('Rash'),
              {
                'insert': {'image': 'file:///x.png'},
              },
              nl(),
            ],
            [t('Rash\n')],
          ),
          'characters XML cannot hold go': (
            [t('a\u0000b\rc￿d\n')],
            [t('abcd\n')],
          ),
          'a heading in a list keeps the list': (
            [
              t('Item'),
              nl({'header': 2, 'list': 'bullet'}),
            ],
            [
              t('Item'),
              nl({'list': 'bullet'}),
            ],
          ),
          'a text format on a line end goes': (
            [
              t('a'),
              nl({'bold': true, 'list': 'ordered'}),
            ],
            [
              t('a'),
              nl({'list': 'ordered'}),
            ],
          ),
          'what is kept is untouched': (
            notes['everything at once']!,
            notes['everything at once']!,
          ),
        };
    for (final MapEntry(key: name, value: (given, want)) in cases.entries) {
      test(name, () {
        final kept = noteOpsKept(given);
        expect(quill(kept), quill(want));
        // Whatever it keeps, the writer writes.
        expect(() => deltaToXhtml(kept), returnsNormally);
      });
    }
    test('a whole-number size is not a double: 16 goes, 16.0 stays, in '
        'either order', () {
      expect(noteFormatKept('size', 16), isFalse);
      expect(noteFormatKept('size', 16.0), isTrue);
      expect(noteFormatKept('size', 18.0), isTrue);
      expect(noteFormatKept('size', 18), isFalse);
      expect(noteFormatKept('size', double.nan), isFalse);
    });
    test('every note above is kept as it is', () {
      for (final MapEntry(key: name, value: ops) in notes.entries) {
        expect(quill(noteOpsKept(ops)), quill(ops), reason: name);
      }
    });
  });

  group('notePlainText', () {
    test('list marks, numbers by level, indents and struck words', () {
      expect(
        notePlainText([
          t('Plan'),
          nl(),
          t('Heparin', {'strike': true}),
          t(' stopped'),
          nl({'list': 'bullet'}),
          t('Labs'),
          nl({'list': 'ordered'}),
          t('CBC'),
          nl({'list': 'ordered', 'indent': 1}),
          t('BMP'),
          nl({'list': 'ordered', 'indent': 1}),
          t('Imaging'),
          nl({'list': 'ordered'}),
          nl({'list': 'ordered'}),
          t('Note'),
          nl({'indent': 2}),
          t('Again'),
          nl({'list': 'ordered'}),
        ]),
        'Plan\n'
        '• ~~Heparin~~ stopped\n'
        '1. Labs\n'
        '  1. CBC\n'
        '  2. BMP\n'
        '2. Imaging\n'
        '\n'
        '    Note\n'
        '1. Again',
      );
    });
    test('struck words holding other formats have one pair of marks', () {
      expect(
        notePlainText([
          t('Hep', {'strike': true, 'bold': true}),
          t('arin', {'strike': true}),
          t(' held'),
          nl(),
          t('struck to the end', {'strike': true}),
          nl(),
        ]),
        '~~Heparin~~ held\n~~struck to the end~~',
      );
    });
    test('plain words are as typed', () {
      expect(
        notePlainText([t('Slept well.\nNo pain.\n')]),
        'Slept well.\nNo pain.',
      );
    });
  });

  group('noteChunks', () {
    Map<String, dynamic> end([Map<String, dynamic>? a]) => {
      'insert': '\n',
      'attributes': ?a,
    };
    List<Map<String, dynamic>> line(int i, [Map<String, dynamic>? a]) => [
      {'insert': 'line $i'},
      end(a),
    ];
    int lineCount(List<Map<String, dynamic>> c) =>
        c.where((o) => o['insert'] == '\n').length;

    test('plain lines are cut every 20 and lose nothing', () {
      final ops = [for (var i = 0; i < 50; i++) ...line(i)];
      final chunks = noteChunks(ops);
      expect(chunks.map(lineCount), [20, 20, 10]);
      expect(chunks.expand((c) => c).toList(), ops);
    });

    test('a numbered list is not cut in two; the cut moves to its end', () {
      const ordered = {'list': 'ordered'};
      final ops = [
        for (var i = 0; i < 18; i++) ...line(i),
        for (var i = 18; i < 26; i++) ...line(i, ordered),
        for (var i = 26; i < 40; i++) ...line(i),
      ];
      expect(noteChunks(ops).map(lineCount), [26, 14]);
    });

    test('a run holding any numbered item is not cut, even nested', () {
      final ops = [
        for (var i = 0; i < 15; i++) ...line(i, const {'list': 'bullet'}),
        ...line(15, const {'list': 'ordered', 'indent': 1}),
        for (var i = 16; i < 30; i++) ...line(i, const {'list': 'bullet'}),
      ];
      expect(noteChunks(ops).map(lineCount), [30]);
    });

    test('bulleted, indented, aligned and right-to-left runs are cut', () {
      for (final a in const <Map<String, dynamic>>[
        {'list': 'bullet'},
        {'indent': 1},
        {'align': 'center'},
        {'direction': 'rtl'},
      ]) {
        final chunks = noteChunks([for (var i = 0; i < 30; i++) ...line(i, a)]);
        expect(chunks.map(lineCount), [20, 10], reason: '$a');
      }
    });

    test('a cut may fall between a numbered list and a plain line', () {
      const ordered = {'list': 'ordered'};
      final chunks = noteChunks([
        for (var i = 0; i < 20; i++) ...line(i, ordered),
        for (var i = 20; i < 25; i++) ...line(i),
      ]);
      expect(chunks.map(lineCount), [20, 5]);
    });

    test('an op holding several lines is split at its line ends', () {
      final ops = [
        {
          'insert': 'a\nb\nc\n',
          'attributes': {'bold': true},
        },
      ];
      final chunks = noteChunks(ops, lines: 1);
      expect(chunks.map(lineCount), [1, 1, 1]);
      expect(chunks.first, [
        {
          'insert': 'a',
          'attributes': {'bold': true},
        },
        {
          'insert': '\n',
          'attributes': {'bold': true},
        },
      ]);
    });

    test('text with no line end gets one', () {
      expect(
        noteChunks([
          {'insert': 'last words'},
        ]).single,
        [
          {'insert': 'last words'},
          {'insert': '\n'},
        ],
      );
    });
  });
}
