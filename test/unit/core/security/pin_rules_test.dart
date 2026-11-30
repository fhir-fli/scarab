import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scarab/core/security/pin_rules.dart';

import '../../../helpers/helpers.dart';

void main() {
  final rules = realPinRules();

  test('a six-digit PIN not on the list is accepted', () {
    expect(rules.check(goodPin), isNull);
  });

  test('five digits are too few', () {
    expect(rules.check('73918'), PinProblem.tooShort);
  });

  test('more than twelve digits are too many', () {
    expect(rules.check('7391827391827'), PinProblem.tooLong);
  });

  test('only digits', () {
    expect(rules.check('73918a'), PinProblem.notDigits);
    expect(rules.check(''), PinProblem.notDigits);
    expect(rules.check('７３９１８２'), PinProblem.notDigits);
  });

  test('the most chosen PINs are refused', () {
    for (final pin in ['123456', '000000', '111111', '654321', '123123']) {
      expect(rules.check(pin), PinProblem.common, reason: pin);
    }
  });

  test('the shipped list is the whole published cut', () {
    final pins = File('assets/pin_blocklist.txt')
        .readAsLinesSync()
        .where((l) => l.isNotEmpty && !l.startsWith('#'))
        .toList();
    // The 2,000 most chosen, plus the PINs tied with the 2,000th.
    expect(pins, hasLength(2035));
    expect(pins.every((p) => RegExp(r'^\d{6}$').hasMatch(p)), isTrue);
    expect(pins.toSet(), hasLength(pins.length));
  });

  // NIST SP 800-63B-4 section 3.1.1.2, Password Verifiers, read 2026-11-29 at
  // pages.nist.gov/800-63-4/sp800-63b/authenticators/.
  group('a password (Grey 2026-11-29: letters allowed, called a password)', () {
    const kind = SecretKind.password;

    test('six characters of any kind are accepted', () {
      expect(rules.check('kestrel-41', kind: kind), isNull);
      expect(rules.check('mango 7', kind: kind), isNull);
      expect(rules.check('Ñandú-9', kind: kind), isNull);
      expect(rules.check('موز٣٤٥٦', kind: kind), isNull);
    });

    test('digits alone are a password too: no composition rules', () {
      // 3.1.1.2 (NIST, read 2026-11-29): "SHALL NOT impose other
      // composition rules".
      expect(rules.check('738291045', kind: kind), isNull);
    });

    test('length is counted in code points, not UTF-16 units', () {
      // 3.1.1.2 (NIST, read 2026-11-29): "Each Unicode code point SHALL be
      // counted as a single character". Five emoji are ten UTF-16 units.
      expect(rules.check('🦉🦊🐝🐞🦂', kind: kind), PinProblem.tooShort);
      expect(rules.check('🦉🦊🐝🐞🦂🐢', kind: kind), isNull);
    });

    test('five characters are too few', () {
      expect(rules.check('kestr', kind: kind), PinProblem.tooShort);
    });

    test('up to 64 characters are allowed, 65 are too many', () {
      // 3.1.1.2 (NIST, read 2026-11-29): "SHOULD permit a maximum password
      // length of at least 64 characters".
      expect(rules.check('q' * 30 + 'w' * 34, kind: kind), isNull);
      expect(rules.check('q' * 30 + 'w' * 35, kind: kind), PinProblem.tooLong);
    });

    test('common passwords are refused, in any case', () {
      for (final p in [
        'password',
        'PASSWORD',
        'Password1',
        'qwerty123',
        'iloveyou',
        '123456789',
      ]) {
        expect(rules.check(p, kind: kind), PinProblem.common, reason: p);
      }
    });

    test('a listed password that starts with # is still refused', () {
      // The list's header is its leading # lines only.
      expect(rules.check('#1angel', kind: kind), PinProblem.common);
    });

    test("the person's own name or the app's name is refused", () {
      // 3.1.1.2 (NIST, read 2026-11-29): the blocklist includes
      // "context-specific words, such as the name of the service, the
      // username".
      expect(
        rules.check('Okello Amos', kind: kind, name: 'okello amos'),
        PinProblem.contextWord,
      );
      expect(rules.check('Scarab', kind: kind), PinProblem.contextWord);
      expect(rules.check('scarab2026', kind: kind, name: 'Achieng'), isNull);
    });

    test('a composed and a decomposed accent are the same password', () {
      const composed = 'caf\u00e9-noir';
      const decomposed = 'cafe\u0301-noir';
      expect(composed == decomposed, isFalse);
      expect(
        PinRules.normalize(composed, SecretKind.password),
        PinRules.normalize(decomposed, SecretKind.password),
      );
    });

    test('a PIN is never rewritten by normalising', () {
      expect(PinRules.normalize('739182', SecretKind.pin), '739182');
    });

    test('the shipped password list is the whole published cut', () {
      final lines = File('assets/password_blocklist.txt').readAsLinesSync();
      final header = lines.takeWhile((l) => l.startsWith('# ')).toList();
      final words = lines.skip(header.length).where((l) => l.isNotEmpty);
      expect(header.first, startsWith('# 92,067 passwords'));
      expect(words, hasLength(92067));
      expect(words.toSet(), hasLength(92067));
      expect(words.every((w) => w.runes.length >= 6), isTrue);
    });

    test('a common PIN is refused as a password too', () {
      // 010206 is on the PIN list but not the password list; choosing
      // "password" must not get round the PIN list.
      expect(rules.check('010206'), PinProblem.common);
      expect(rules.check('010206', kind: kind), PinProblem.common);
    });

    test('letters in a PIN are still refused', () {
      expect(rules.check('73918a'), PinProblem.notDigits);
    });
  });

  test('the rules the app loads from its assets hold both lists', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final loaded = await PinRules.load(rootBundle);
    expect(loaded.check('123456'), PinProblem.common);
    expect(
      loaded.check('password1', kind: SecretKind.password),
      PinProblem.common,
    );
  });
}
