/// What makes a PIN acceptable when a person chooses one.
///
/// NIST SP 800-63B rev 4 §3.2.10 (verbatim, read 2026-11-09 at
/// pages.nist.gov/800-63-4/sp800-63b/authenticators): activation secrets
/// "SHALL require the secrets to be at least four characters in length and
/// SHOULD require the secrets to be at least six characters in length.
/// Activation secrets MAY be entirely numeric (i.e., a PIN)... The
/// authenticator or its management tools SHOULD implement a blocklist to
/// discourage subscribers from selecting commonly used activation secrets
/// (e.g., 123456)."
///
/// Six digits or more; a six-digit PIN on the blocklist is refused
/// (`assets/pin_blocklist.txt`, its source in its header).
class PinRules {
  PinRules(Iterable<String> blocklist) : _blocked = blocklist.toSet();

  /// Reads the blocklist file's text: one PIN a line, `#` lines ignored.
  factory PinRules.fromAsset(String text) => PinRules(
    text
        .split('\n')
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty && !l.startsWith('#')),
  );

  /// The shortest PIN accepted.
  static const minLength = 6;

  /// The longest PIN accepted. A PIN is typed on a keypad at every sign-in;
  /// past this it is a password, which this screen does not take.
  static const maxLength = 12;

  final Set<String> _blocked;

  /// Why [pin] cannot be used, or null when it can.
  PinProblem? check(String pin) {
    if (!RegExp(r'^\d+$').hasMatch(pin)) return PinProblem.notDigits;
    if (pin.length < minLength) return PinProblem.tooShort;
    if (pin.length > maxLength) return PinProblem.tooLong;
    if (_blocked.contains(pin)) return PinProblem.common;
    return null;
  }
}

/// Why a chosen PIN was refused.
enum PinProblem {
  notDigits('Use digits only.'),
  tooShort('Use at least ${PinRules.minLength} digits.'),
  tooLong('Use at most ${PinRules.maxLength} digits.'),
  common('This PIN is one of the most often chosen. Pick another.');

  const PinProblem(this.message);

  final String message;
}
