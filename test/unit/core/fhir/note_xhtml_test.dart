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
    'number size': [
      t('Big', {'size': '18'}),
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
      'no line end': [t('x')],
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
}
