import 'package:flutter/services.dart';
import 'package:unorm_dart/unorm_dart.dart' as unorm;

/// What a person chose to sign in with: a PIN of digits on a keypad, or a
/// password typed on the keyboard (Grey, 2026-11-29: "People are used to a
/// pin being digits ... We should allow letters, but we shouldn't call it a
/// pin, we should call it a password").
///
/// Both are what NIST calls an activation secret: they unlock the store key
/// on this phone and never leave it (SP 800-63B-4 §3.2.10).
enum SecretKind { pin, password }

/// What makes a PIN or password acceptable when a person chooses one.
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
/// A PIN: six to twelve digits; a six-digit PIN on the blocklist is refused
/// (`assets/pin_blocklist.txt`, its source in its header).
///
/// A password: six to 64 characters of any kind, counted as code points,
/// normalised to NFC; refused when it is on the password blocklist
/// (`assets/password_blocklist.txt`), is the person's name, or is the app's
/// name. NIST §3.1.1.2, read 2026-11-29 at the same page: "Each Unicode code
/// point SHALL be counted as a single character"; "SHOULD permit a maximum
/// password length of at least 64 characters"; "SHALL NOT impose other
/// composition rules"; the verifier "SHOULD apply the normalization process
/// for stabilized strings" using NFC; and "SHALL compare the prospective
/// secret against a blocklist", which includes "context-specific words, such
/// as the name of the service, the username". The six-character minimum is
/// §3.2.10's, because the password unlocks a key on this phone and is never
/// sent to a server; §3.1.1.2's eight is for passwords a server checks.
class PinRules {
  PinRules(Iterable<String> blocklist, {Iterable<String> passwords = const []})
    : _blocked = blocklist.toSet(),
      _blockedPasswords = passwords.toSet();

  /// Reads the blocklist files' text. The PIN list: one PIN a line, `#`
  /// lines ignored. The password list: its header is the leading lines that
  /// start with `# `; every line after it is a password, even one that
  /// starts with `#`.
  factory PinRules.fromAsset(String text, {String passwords = ''}) => PinRules(
    text
        .split('\n')
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty && !l.startsWith('#')),
    passwords: passwords
        .split('\n')
        .map((l) => l.endsWith('\r') ? l.substring(0, l.length - 1) : l)
        .skipWhile((l) => l.startsWith('# '))
        .where((l) => l.isNotEmpty),
  );

  /// The rules with both shipped blocklists, read from [bundle].
  static Future<PinRules> load(AssetBundle bundle) async => PinRules.fromAsset(
    await bundle.loadString('assets/pin_blocklist.txt'),
    passwords: await bundle.loadString('assets/password_blocklist.txt'),
  );

  /// The shortest PIN or password accepted.
  static const minLength = 6;

  /// The longest PIN accepted. A PIN is typed on a keypad at every sign-in;
  /// past this it is a password.
  static const maxLength = 12;

  /// The longest password accepted, in code points.
  static const passwordMaxLength = 64;

  /// The app's name, refused as a password.
  static const appName = 'scarab';

  final Set<String> _blocked;
  final Set<String> _blockedPasswords;

  /// The form a secret is kept and compared in: a password in Unicode NFC,
  /// so the same word typed on two keyboards unlocks alike; a PIN as typed.
  static String normalize(String secret, SecretKind kind) =>
      kind == SecretKind.password ? unorm.nfc(secret) : secret;

  /// Why [secret] cannot be used as a [kind], or null when it can. [name] is
  /// the person's name, refused as a password.
  PinProblem? check(
    String secret, {
    SecretKind kind = SecretKind.pin,
    String? name,
  }) {
    if (kind == SecretKind.password) return _checkPassword(secret, name);
    if (!RegExp(r'^\d+$').hasMatch(secret)) return PinProblem.notDigits;
    if (secret.length < minLength) return PinProblem.tooShort;
    if (secret.length > maxLength) return PinProblem.tooLong;
    if (_blocked.contains(secret)) return PinProblem.common;
    return null;
  }

  PinProblem? _checkPassword(String password, String? name) {
    final p = normalize(password, SecretKind.password);
    final length = p.runes.length;
    if (length < minLength) return PinProblem.tooShort;
    if (length > passwordMaxLength) return PinProblem.tooLong;
    final folded = p.toLowerCase();
    // The more specific reason first: "scarab" is also on the breach list.
    final own = name == null
        ? null
        : normalize(name.trim(), SecretKind.password).toLowerCase();
    if (folded.trim() == appName || (own != null && folded.trim() == own)) {
      return PinProblem.contextWord;
    }
    // A password of digits only is a PIN in all but name: the PIN list
    // refuses it too, or choosing "password" would get round it (review of
    // 68f5104: 266 of the PIN list's numbers are not on the password list).
    if (_blockedPasswords.contains(folded) || _blocked.contains(folded)) {
      return PinProblem.common;
    }
    return null;
  }
}

/// Why a chosen PIN or password was refused. The screen says it in the
/// reader's language.
enum PinProblem { notDigits, tooShort, tooLong, common, contextWord }
