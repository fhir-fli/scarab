import 'dart:convert';
import 'dart:io';

import 'package:scarab/core/security/pin_wrap.dart';

/// The people who can sign in on this device.
///
/// Kept outside the encrypted store, because it is read before the store
/// can be opened. It holds no secret: a name, the salt for that person's
/// PIN, the Argon2id settings, and the count of wrong PINs since the last
/// right one. The locked store key itself is in the [KeyVault].
///
/// Each person has their own account: HIPAA 45 CFR 164.312(a)(2)(i),
/// "Unique user identification (Required). Assign a unique name and/or
/// number for identifying and tracking user identity" (eCFR, read
/// 2026-11-09).
class AccountRegistry {
  AccountRegistry(this.file);

  final File file;

  /// Every account, in the order they were made.
  Future<List<DeviceAccount>> read() async {
    if (!file.existsSync()) return const [];
    final json = jsonDecode(await file.readAsString()) as Map<String, dynamic>;
    return [
      for (final a in json['accounts'] as List<dynamic>)
        DeviceAccount.fromJson(a as Map<String, dynamic>),
    ];
  }

  /// Replaces the whole list. Written to a new file then renamed over the
  /// old, so a crash mid-write leaves the old list, never half of one; a
  /// wrong-PIN count must never be lost that way.
  Future<void> write(List<DeviceAccount> accounts) async {
    file.parent.createSync(recursive: true);
    final tmp = File('${file.path}.tmp');
    tmp.openSync(mode: FileMode.write)
      ..writeStringSync(
        jsonEncode({
          'version': 1,
          'accounts': [for (final a in accounts) a.toJson()],
        }),
      )
      ..flushSync()
      ..closeSync();
    tmp.renameSync(file.path);
  }

  /// Applies [change] to the account with [id] and writes the list.
  Future<DeviceAccount> update(
    String id,
    DeviceAccount Function(DeviceAccount) change,
  ) async {
    final accounts = await read();
    final i = accounts.indexWhere((a) => a.id == id);
    if (i < 0) throw StateError('No account $id');
    final changed = change(accounts[i]);
    accounts[i] = changed;
    await write(accounts);
    return changed;
  }
}

/// One person who can sign in.
class DeviceAccount {
  const DeviceAccount({
    required this.id,
    required this.name,
    required this.practitionerId,
    required this.salt,
    required this.kdf,
    this.failures = 0,
    this.disabled = false,
  });

  factory DeviceAccount.fromJson(Map<String, dynamic> json) => DeviceAccount(
    id: json['id'] as String,
    name: json['name'] as String,
    practitionerId: json['practitionerId'] as String,
    salt: base64Decode(json['salt'] as String),
    kdf: KdfParams.fromJson(json['kdf'] as Map<String, dynamic>),
    failures: json['failures'] as int,
    disabled: json['disabled'] as bool,
  );

  final String id;

  /// The name shown on the sign-in screen.
  final String name;

  /// The id of this person's Practitioner resource in the store.
  final String practitionerId;

  final List<int> salt;
  final KdfParams kdf;

  /// Wrong PINs since the last right one.
  final int failures;

  /// The PIN stopped working after too many wrong ones; a colleague must
  /// set a new one.
  final bool disabled;

  /// Where this account's locked store key is kept in the vault.
  String get vaultName => 'account-$id';

  DeviceAccount copyWith({
    int? failures,
    bool? disabled,
    List<int>? salt,
    KdfParams? kdf,
  }) => DeviceAccount(
    id: id,
    name: name,
    practitionerId: practitionerId,
    salt: salt ?? this.salt,
    kdf: kdf ?? this.kdf,
    failures: failures ?? this.failures,
    disabled: disabled ?? this.disabled,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'practitionerId': practitionerId,
    'salt': base64Encode(salt),
    'kdf': kdf.toJson(),
    'failures': failures,
    'disabled': disabled,
  };
}
