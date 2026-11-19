import 'dart:math';

/// The saved recovery code: the way back in when nobody can sign in on this
/// phone (EMERGENCY-ACCESS.md).
///
/// Source: NIST SP 800-63B-4 §4.2.1.1, read from the PDF 2026-11-19. At
/// least 64 bits from an approved random generator; printable for manual
/// entry; kept offline; throttled; stored one-way; replaced after each use.
///
/// 24 characters of base32 (RFC 4648 alphabet, A–Z and 2–7) carry 120 bits.
/// Base32 has no 0, 1, 8 or 9, so a code copied by hand cannot confuse O
/// with 0 or I with 1; those digits are read as the letters they look like.
abstract final class RecoveryCode {
  static const length = 24;
  static const _alphabet = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567';

  static final _random = Random.secure();

  /// A new code from the system's secure random generator.
  static String generate() => String.fromCharCodes(
    List<int>.generate(
      length,
      (_) => _alphabet.codeUnitAt(_random.nextInt(_alphabet.length)),
    ),
  );

  /// [input] as typed, made into a code: case, spaces and dashes ignored,
  /// 0/1/8 read as O/I/B. Null when it cannot be a code.
  static String? normalize(String input) {
    final s = input
        .toUpperCase()
        .replaceAll(RegExp(r'[\s-]'), '')
        .replaceAll('0', 'O')
        .replaceAll('1', 'I')
        .replaceAll('8', 'B');
    if (s.length != length) return null;
    for (final c in s.codeUnits) {
      if (!_alphabet.codeUnits.contains(c)) return null;
    }
    return s;
  }

  /// [code] in groups of four, for writing down: `ABCD-EFGH-…`.
  static String format(String code) => [
    for (var i = 0; i < code.length; i += 4)
      code.substring(i, min(i + 4, code.length)),
  ].join('-');
}
