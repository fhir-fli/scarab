import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

/// Locks and unlocks the store key with a person's PIN or password.
///
/// The PIN is turned into a key with Argon2id and that key encrypts the
/// store key with AES-256-GCM. A wrong PIN fails the decryption itself, so
/// the PIN is checked by cryptography, never by comparing values in app
/// code (NIST SP 800-63B rev 4 §3.2.10, verbatim, read 2026-11-09 at
/// pages.nist.gov/800-63-4/sp800-63b/authenticators: "At AAL2, if a
/// hardware-protected environment is not used, the authenticator SHALL use
/// the activation secret to derive a key used to decrypt the authentication
/// key"; OWASP MASWE-0020 lists "a plain comparison in code" as a weakness).
///
/// The Argon2id settings are OWASP's minimum: "Use Argon2id with a minimum
/// configuration of 19 MiB of memory, an iteration count of 2, and 1 degree
/// of parallelism" (Password Storage Cheat Sheet, read 2026-11-09). They are
/// kept in each account's record, so they can be raised later without
/// breaking older accounts.
class PinWrap {
  const PinWrap({this.params = KdfParams.owaspMinimum});

  final KdfParams params;

  static final _aes = AesGcm.with256bits();

  /// The store key locked under [pin]. [accountId] is bound into the
  /// encryption, so one account's locked key cannot be passed off as
  /// another's.
  Future<Uint8List> wrap({
    required List<int> storeKey,
    required String pin,
    required List<int> salt,
    required String accountId,
    required KdfParams params,
  }) async {
    final kek = await _kek(pin, salt, params);
    final box = await _aes.encrypt(
      storeKey,
      secretKey: kek,
      aad: accountId.codeUnits,
    );
    return Uint8List.fromList(box.concatenation());
  }

  /// The store key, or null when [pin] is wrong.
  Future<Uint8List?> unwrap({
    required List<int> wrapped,
    required String pin,
    required List<int> salt,
    required String accountId,
    required KdfParams params,
  }) async {
    final kek = await _kek(pin, salt, params);
    final box = SecretBox.fromConcatenation(
      wrapped,
      nonceLength: _aes.nonceLength,
      macLength: _aes.macAlgorithm.macLength,
    );
    try {
      final key = await _aes.decrypt(
        box,
        secretKey: kek,
        aad: accountId.codeUnits,
      );
      return Uint8List.fromList(key);
    } on SecretBoxAuthenticationError {
      return null;
    }
  }

  Future<SecretKey> _kek(String pin, List<int> salt, KdfParams params) =>
      Argon2id(
        memory: params.memoryKib,
        iterations: params.iterations,
        parallelism: params.parallelism,
        hashLength: 32,
        // UTF-8, so every character of a password counts. A PIN or a
        // recovery code is ASCII, whose UTF-8 bytes are its code units, so
        // keys locked before this change open the same.
      ).deriveKey(secretKey: SecretKey(utf8.encode(pin)), nonce: salt);
}

/// Argon2id settings, as kept in an account record.
class KdfParams {
  const KdfParams({
    required this.memoryKib,
    required this.iterations,
    required this.parallelism,
  });

  factory KdfParams.fromJson(Map<String, dynamic> json) => KdfParams(
    memoryKib: json['memoryKib'] as int,
    iterations: json['iterations'] as int,
    parallelism: json['parallelism'] as int,
  );

  /// OWASP Password Storage Cheat Sheet: 19 MiB, 2 iterations, 1 lane.
  static const owaspMinimum = KdfParams(
    memoryKib: 19 * 1024,
    iterations: 2,
    parallelism: 1,
  );

  final int memoryKib;
  final int iterations;
  final int parallelism;

  Map<String, dynamic> toJson() => {
    'algorithm': 'argon2id',
    'memoryKib': memoryKib,
    'iterations': iterations,
    'parallelism': parallelism,
  };
}
