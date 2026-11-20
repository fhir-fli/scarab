import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Every translation file carries every message of the English template,
/// with the same placeholders and the same select cases, so no screen falls
/// back to English or drops a value in another language.

Map<String, String> _messages(File f) => {
  for (final MapEntry(:key, :value)
      in (jsonDecode(f.readAsStringSync()) as Map<String, dynamic>).entries)
    if (!key.startsWith('@')) key: value as String,
};

/// An ICU message read for its arguments and the case keys of each
/// select, at any depth.
class _Icu {
  _Icu(this.s) {
    _message();
  }

  final String s;
  var _i = 0;
  final arguments = <String>{};
  final selects = <String, Set<String>>{};

  void _message() {
    while (_i < s.length && s[_i] != '}') {
      if (s[_i] == '{') {
        _i++;
        _argument();
      } else {
        _i++;
      }
    }
  }

  String _word() {
    while (s[_i] == ' ') {
      _i++;
    }
    final from = _i;
    while (!' ,{}'.contains(s[_i])) {
      _i++;
    }
    final w = s.substring(from, _i);
    while (s[_i] == ' ') {
      _i++;
    }
    return w;
  }

  void _argument() {
    final name = _word();
    arguments.add(name);
    if (s[_i] == '}') {
      _i++;
      return;
    }
    _i++; // ,
    final type = _word();
    _i++; // ,
    final cases = <String>{};
    while (true) {
      final key = _word();
      if (s[_i] == '}') break;
      cases.add(key);
      _i++; // {
      _message();
      _i++; // }
    }
    _i++; // the argument's }
    if (type == 'select') selects[name] = cases;
  }
}

Set<String> _arguments(String m) => _Icu(m).arguments;

Map<String, Set<String>> _selectCases(String m) => _Icu(m).selects;

void main() {
  final dir = Directory('lib/l10n');
  final template = File('${dir.path}/app_en.arb');
  final english = _messages(template);
  final others = dir
      .listSync()
      .whereType<File>()
      .where((f) => f.path.endsWith('.arb') && f.path != template.path)
      .toList();

  test('the instrument reads arguments and select cases', () {
    expect(
      _arguments('{a} and {n, plural, =1{1} other{{n} of {b}}}'),
      {'a', 'n', 'b'},
    );
    expect(_selectCases('{c, select, x{X} y{Y {d}} other{{c}}}'), {
      'c': {'x', 'y', 'other'},
    });
    expect(english, contains('msgWrongPin'));
    expect(others, isNotEmpty);
  });

  for (final f in others) {
    final name = f.uri.pathSegments.last;
    final theirs = _messages(f);

    test('$name has every message and no other', () {
      expect(
        english.keys.toSet().difference(theirs.keys.toSet()),
        isEmpty,
        reason: 'missing',
      );
      expect(
        theirs.keys.toSet().difference(english.keys.toSet()),
        isEmpty,
        reason: 'not in the template',
      );
    });

    test('$name keeps every placeholder and select case', () {
      final wrong = [
        for (final k in english.keys)
          if (theirs[k] case final t?)
            if (!_sameSet(_arguments(english[k]!), _arguments(t)) ||
                !_sameCases(_selectCases(english[k]!), _selectCases(t)))
              '$k: ${theirs[k]}',
      ];
      expect(wrong, isEmpty, reason: wrong.join('\n'));
    });
  }
}

bool _sameSet(Set<String> a, Set<String> b) =>
    a.length == b.length && a.containsAll(b);

bool _sameCases(Map<String, Set<String>> a, Map<String, Set<String>> b) =>
    a.length == b.length &&
    a.entries.every((e) => _sameSet(e.value, b[e.key] ?? const {}));
