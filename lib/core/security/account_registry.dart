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
  Future<List<DeviceAccount>> read() async => (await _readAll()).accounts;

  /// The saved recovery code's record, or null when none was made (a
  /// device set up before recovery codes existed).
  Future<RecoveryRecord?> readRecovery() async => (await _readAll()).recovery;

  /// Replaces the whole account list, keeping the recovery record.
  Future<void> write(List<DeviceAccount> accounts) async =>
      writeAll(accounts, (await _readAll()).recovery);

  /// Replaces the recovery record, keeping the accounts.
  Future<void> writeRecovery(RecoveryRecord? recovery) async =>
      writeAll((await _readAll()).accounts, recovery);

  Future<({List<DeviceAccount> accounts, RecoveryRecord? recovery})>
  _readAll() async {
    if (!file.existsSync()) {
      return (accounts: <DeviceAccount>[], recovery: null);
    }
    final json = jsonDecode(await file.readAsString()) as Map<String, dynamic>;
    final recovery = json['recovery'] as Map<String, dynamic>?;
    return (
      accounts: [
        for (final a in json['accounts'] as List<dynamic>)
          DeviceAccount.fromJson(a as Map<String, dynamic>),
      ],
      recovery: recovery == null ? null : RecoveryRecord.fromJson(recovery),
    );
  }

  /// Replaces both in one write.
  ///
  /// Written to a new file then renamed over the old, so a crash mid-write
  /// leaves the old list, never half of one; a wrong-PIN count must never
  /// be lost that way.
  Future<void> writeAll(
    List<DeviceAccount> accounts,
    RecoveryRecord? recovery,
  ) async {
    file.parent.createSync(recursive: true);
    final tmp = File('${file.path}.tmp');
    tmp.openSync(mode: FileMode.write)
      ..writeStringSync(
        jsonEncode({
          'version': 1,
          'accounts': [for (final a in accounts) a.toJson()],
          if (recovery != null) 'recovery': recovery.toJson(),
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
    this.acknowledged = const [],
  });

  factory DeviceAccount.fromJson(Map<String, dynamic> json) => DeviceAccount(
    id: json['id'] as String,
    name: json['name'] as String,
    practitionerId: json['practitionerId'] as String,
    salt: base64Decode(json['salt'] as String),
    kdf: KdfParams.fromJson(json['kdf'] as Map<String, dynamic>),
    failures: json['failures'] as int,
    disabled: json['disabled'] as bool,
    acknowledged: [
      for (final id in json['acknowledged'] as List<dynamic>? ?? const [])
        id as String,
    ],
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

  /// Ids of the recovery AuditEvents this person has been shown.
  final List<String> acknowledged;

  /// Where this account's locked store key is kept in the vault.
  String get vaultName => 'account-$id';

  DeviceAccount copyWith({
    int? failures,
    bool? disabled,
    List<int>? salt,
    KdfParams? kdf,
    List<String>? acknowledged,
  }) => DeviceAccount(
    id: id,
    name: name,
    practitionerId: practitionerId,
    salt: salt ?? this.salt,
    kdf: kdf ?? this.kdf,
    failures: failures ?? this.failures,
    disabled: disabled ?? this.disabled,
    acknowledged: acknowledged ?? this.acknowledged,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'practitionerId': practitionerId,
    'salt': base64Encode(salt),
    'kdf': kdf.toJson(),
    'failures': failures,
    'disabled': disabled,
    'acknowledged': acknowledged,
  };
}

/// The saved recovery code's record. Like an account's, it holds no
/// secret: the salt, the Argon2id settings and the count of wrong codes.
/// The store key locked under the code is in the vault as [vaultName].
class RecoveryRecord {
  const RecoveryRecord({
    required this.salt,
    required this.kdf,
    this.failures = 0,
    this.disabled = false,
    this.recorded = false,
  });

  factory RecoveryRecord.fromJson(Map<String, dynamic> json) => RecoveryRecord(
    salt: base64Decode(json['salt'] as String),
    kdf: KdfParams.fromJson(json['kdf'] as Map<String, dynamic>),
    failures: json['failures'] as int,
    disabled: json['disabled'] as bool,
    recorded: json['recorded'] as bool,
  );

  /// The vault entry, and the name bound into its encryption.
  static const vaultName = 'recovery';

  final List<int> salt;
  final KdfParams kdf;

  /// Wrong codes since the last right one.
  final int failures;

  /// Stopped after too many wrong codes; its locked key is deleted.
  final bool disabled;

  /// Someone typed its last characters back when it was shown. False when
  /// the app closed while it was on screen: nobody may have it.
  final bool recorded;

  RecoveryRecord copyWith({int? failures, bool? disabled, bool? recorded}) =>
      RecoveryRecord(
        salt: salt,
        kdf: kdf,
        failures: failures ?? this.failures,
        disabled: disabled ?? this.disabled,
        recorded: recorded ?? this.recorded,
      );

  Map<String, dynamic> toJson() => {
    'salt': base64Encode(salt),
    'kdf': kdf.toJson(),
    'failures': failures,
    'disabled': disabled,
    'recorded': recorded,
  };
}
