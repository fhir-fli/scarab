import 'package:cryptography/cryptography.dart';
import 'package:flutter/services.dart';

/// Named keys that can be destroyed, for Tremulator's messages (tremulator
/// docs/F01-STEP3-PLAN.md, "Deleting"). The same calls as Tremulator's
/// KeyVault (packages/tremulator_keys lib/src/vault.dart), which Tremulator's
/// step 4 wires to this. Each name is its own AES-256-GCM key in the phone's
/// key hardware (HardwareKeys.kt): deleting it erases what it sealed.
///
/// A name is any text but the empty one, as Tremulator's KeyVault takes.
abstract class HardwareKeys {
  /// Makes a fresh key called [name]. Does nothing if it already exists.
  Future<void> make(String name);

  /// Encrypts [plain] under the key called [name]. Throws
  /// [HardwareKeyMissing] if there is none.
  Future<Uint8List> seal(String name, Uint8List plain);

  /// Decrypts [sealed], made by [seal] under [name]. Throws
  /// [HardwareKeyMissing] if the key is gone, [HardwareKeyChanged] if
  /// [sealed] was changed.
  Future<Uint8List> open(String name, Uint8List sealed);

  /// Destroys the key called [name]. Does nothing if it does not exist.
  Future<void> delete(String name);

  /// The names of every key that starts with [prefix], sorted.
  Future<List<String>> names(String prefix);
}

/// There is no key by that name: never made, or deleted.
class HardwareKeyMissing implements Exception {
  const HardwareKeyMissing(this.name);
  final String name;

  @override
  String toString() => 'HardwareKeyMissing: $name';
}

/// The sealed bytes were changed, or were sealed under another key.
class HardwareKeyChanged implements Exception {
  const HardwareKeyChanged();

  @override
  String toString() => 'HardwareKeyChanged';
}

/// The phone is locked, and the keys are usable only while it is
/// unlocked (Android 15 and later).
class HardwareKeysLocked implements Exception {
  const HardwareKeysLocked();

  @override
  String toString() => 'HardwareKeysLocked';
}

void _checkName(String name) {
  if (name.isEmpty) throw ArgumentError.value(name, 'name', 'is empty');
}

/// The phone's own, on Android.
class PlatformHardwareKeys implements HardwareKeys {
  const PlatformHardwareKeys();

  static const _channel = MethodChannel('scarab/hardware_keys');

  Future<T?> _call<T>(String method, Map<String, Object> arguments) async {
    try {
      return await _channel.invokeMethod<T>(method, arguments);
    } on PlatformException catch (e) {
      throw switch (e.code) {
        'missing' => HardwareKeyMissing('${arguments['name']}'),
        'changed' => const HardwareKeyChanged(),
        'locked' => const HardwareKeysLocked(),
        _ => e,
      };
    }
  }

  @override
  Future<void> make(String name) async {
    _checkName(name);
    await _call<void>('make', {'name': name});
  }

  @override
  Future<Uint8List> seal(String name, Uint8List plain) async {
    _checkName(name);
    return (await _call<Uint8List>('seal', {'name': name, 'plain': plain}))!;
  }

  @override
  Future<Uint8List> open(String name, Uint8List sealed) async {
    _checkName(name);
    return (await _call<Uint8List>('open', {'name': name, 'sealed': sealed}))!;
  }

  @override
  Future<void> delete(String name) async {
    _checkName(name);
    await _call<void>('delete', {'name': name});
  }

  @override
  Future<List<String>> names(String prefix) async =>
      (await _call<List<Object?>>('names', {'prefix': prefix}))!.cast<String>();

  /// Where the key [name] lives: `strongbox`, `tee`, `software`, or
  /// `unknown` (below Android 12). For measuring.
  Future<String> level(String name) async {
    _checkName(name);
    return (await _call<String>('level', {'name': name}))!;
  }
}

/// Keys held in memory, for tests and desktop development: the same
/// sealing (AES-256-GCM, a 12-byte nonce before the ciphertext and tag),
/// none of the hardware's protection.
class MemoryHardwareKeys implements HardwareKeys {
  final _keys = <String, SecretKey>{};
  final _aes = AesGcm.with256bits();

  SecretKey _key(String name) =>
      _keys[name] ?? (throw HardwareKeyMissing(name));

  @override
  Future<void> make(String name) async {
    _checkName(name);
    _keys[name] ??= await _aes.newSecretKey();
  }

  @override
  Future<Uint8List> seal(String name, Uint8List plain) async {
    _checkName(name);
    final box = await _aes.encrypt(plain, secretKey: _key(name));
    return Uint8List.fromList(box.concatenation());
  }

  @override
  Future<Uint8List> open(String name, Uint8List sealed) async {
    _checkName(name);
    final key = _key(name);
    if (sealed.length < _aes.nonceLength + _aes.macAlgorithm.macLength) {
      throw const HardwareKeyChanged();
    }
    try {
      final box = SecretBox.fromConcatenation(
        sealed,
        nonceLength: _aes.nonceLength,
        macLength: _aes.macAlgorithm.macLength,
      );
      return Uint8List.fromList(await _aes.decrypt(box, secretKey: key));
    } on SecretBoxAuthenticationError {
      throw const HardwareKeyChanged();
    }
  }

  @override
  Future<void> delete(String name) async {
    _checkName(name);
    _keys.remove(name);
  }

  @override
  Future<List<String>> names(String prefix) async =>
      _keys.keys.where((n) => n.startsWith(prefix)).toList()..sort();
}

/// Two readings of the phone's clock Tremulator's client needs.
class DeviceClock {
  const DeviceClock();

  static const _channel = MethodChannel('scarab/hardware_keys');

  /// The time since the phone started, sleep included
  /// (SystemClock.elapsedRealtime). Dart's Stopwatch does not count sleep.
  Future<Duration> uptime() async =>
      Duration(milliseconds: (await _channel.invokeMethod<int>('uptime'))!);

  /// How many times the phone has started (Settings.Global.BOOT_COUNT),
  /// or null when it cannot be read.
  Future<int?> bootCount() => _channel.invokeMethod<int>('bootCount');
}
