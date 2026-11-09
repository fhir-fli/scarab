import 'dart:io';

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
}
