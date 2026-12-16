import 'dart:convert';
import 'dart:io';

import 'package:scarab/core/security/person_id.dart';
import 'package:scarab/core/security/pin_rules.dart';
import 'package:scarab/core/security/pin_wrap.dart';
import 'package:scarab/core/security/roles.dart';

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

  /// Each read and change of the file waits for the one before. A change
  /// reads the file, changes it and writes it back, and reading waits on
  /// the disk: two at once both read the old file, and the second write
  /// lost the first (a wrong-PIN count, say). Review of #27. One app has
  /// one registry (accountRegistryProvider).
  Future<void> _last = Future.value();

  Future<T> _inTurn<T>(Future<T> Function() work) {
    final run = _last.then((_) => work());
    _last = run.then<void>((_) {}, onError: (Object _) {});
    return run;
  }

  /// Every account, in the order they were made.
  Future<List<DeviceAccount>> read() =>
      _inTurn(() async => (await _readAll()).accounts);

  /// The saved recovery code's record, or null when none was made (a
  /// device set up before recovery codes existed).
  Future<RecoveryRecord?> readRecovery() =>
      _inTurn(() async => (await _readAll()).recovery);

  /// Replaces the whole account list, keeping everything else.
  Future<void> write(List<DeviceAccount> accounts) => _inTurn(
    () async => _writeDoc((await _readAll()).copyWith(accounts: accounts)),
  );

  /// Adds [account] at the end of the list, in one turn: a read and a
  /// write made separately lose a change queued between them (review of
  /// #29).
  Future<void> add(DeviceAccount account) => _inTurn(() async {
    final doc = await _readAll();
    await _writeDoc(doc.copyWith(accounts: [...doc.accounts, account]));
  });

  /// Replaces the recovery record, keeping everything else.
  Future<void> writeRecovery(RecoveryRecord? recovery) => _inTurn(
    () async =>
        _writeDoc((await _readAll()).copyWith(recovery: () => recovery)),
  );

  /// Replaces the accounts and the recovery record in one write.
  Future<void> writeAll(
    List<DeviceAccount> accounts,
    RecoveryRecord? recovery,
  ) => _inTurn(
    () async => _writeDoc(
      (await _readAll()).copyWith(accounts: accounts, recovery: () => recovery),
    ),
  );

  /// Sign-in events that happened while the store was locked (a wrong PIN,
  /// a PIN stopped), oldest first. They wait here until the next time the
  /// store is open, and are then written to it as AuditEvents (HL7 EHR-S FM
  /// TI.2.1.2.2, TI.2.1.2.7: every logon attempt is audited). They hold no
  /// secret: what happened, to which account, when.
  Future<List<PendingSignInEvent>> readPending() =>
      _inTurn(() async => (await _readAll()).pending);

  /// Adds [event] to the waiting list.
  Future<void> addPending(PendingSignInEvent event) => _inTurn(() async {
    final doc = await _readAll();
    await _writeDoc(doc.copyWith(pending: [...doc.pending, event]));
  });

  /// Empties the waiting list, once its events are in the store.
  Future<void> clearPending() => _inTurn(
    () async => _writeDoc((await _readAll()).copyWith(pending: const [])),
  );

  /// The session that is open now, written at sign-in and cleared at
  /// sign-out. Still set at the next start means the app was closed or
  /// failed with someone signed in, so that session's end was never
  /// recorded (HL7 TI.2.1.2.5-08: how the session ended).
  Future<OpenSession?> readOpenSession() =>
      _inTurn(() async => (await _readAll()).openSession);

  Future<void> writeOpenSession(OpenSession? session) => _inTurn(
    () async =>
        _writeDoc((await _readAll()).copyWith(openSession: () => session)),
  );

  /// This phone's own id, made the first time the account file is read and
  /// kept. Every log entry names the phone it was written on by it, in
  /// `source.observer`, whose definition is "Identifier of the source where
  /// the event was detected" (R4B AuditEvent.source.observer,
  /// `hl7.fhir.r4b.core#4.3.0`, read 2026-12-05), so a log gathered from
  /// several phones says which phone saw what (ACCESS-ROLES.md, "How it
  /// should leave the phone"). A `urn:uuid` like [PersonId]; not a secret.
  ///
  /// Made when first asked for, not when the file is first read, so a
  /// phone where setting up failed is left with no file at all.
  Future<String> deviceId() => _inTurn(() async {
    final doc = await _readAll();
    final kept = doc.deviceId;
    if (kept != null) return kept;
    final made = PersonId.generate();
    await _writeDoc(doc.copyWith(deviceId: made));
    return made;
  });

  Future<_Doc> _readAll() async {
    if (!file.existsSync()) return const _Doc();
    final json = jsonDecode(await file.readAsString()) as Map<String, dynamic>;
    final recovery = json['recovery'] as Map<String, dynamic>?;
    final open = json['openSession'] as Map<String, dynamic>?;
    // A person from before person ids existed gets one now, written back
    // at once so it never changes. The person's Practitioner
    // record is given theirs the next time the store opens
    // (SessionController).
    var made = false;
    final accounts = <DeviceAccount>[];
    for (final raw in json['accounts'] as List<dynamic>) {
      final a = raw as Map<String, dynamic>;
      if (a['personId'] == null) made = true;
      accounts.add(
        DeviceAccount.fromJson({
          ...a,
          'personId': a['personId'] ?? PersonId.generate(),
        }),
      );
    }
    final doc = _Doc(
      accounts: _withSomeoneWhoAddsPeople(accounts),
      recovery: recovery == null ? null : RecoveryRecord.fromJson(recovery),
      pending: [
        for (final e in json['pending'] as List<dynamic>? ?? const [])
          PendingSignInEvent.fromJson(e as Map<String, dynamic>),
      ],
      openSession: open == null ? null : OpenSession.fromJson(open),
      deviceId: json['deviceId'] as String?,
    );
    if (made) await _writeDoc(doc);
    return doc;
  }

  /// A device set up before this ability existed has nobody with it; its
  /// first account, the one who set the device up, gets it (Grey,
  /// 2026-11-25: whoever sets up the device can add people).
  static List<DeviceAccount> _withSomeoneWhoAddsPeople(
    List<DeviceAccount> accounts,
  ) => accounts.isEmpty || accounts.any((a) => a.addsPeople)
      ? accounts
      : [accounts.first.copyWith(addsPeople: true), ...accounts.skip(1)];

  /// Written to a new file then renamed over the old, so a crash mid-write
  /// leaves the old list, never half of one; a wrong-PIN count must never
  /// be lost that way.
  Future<void> _writeDoc(_Doc doc) async {
    file.parent.createSync(recursive: true);
    final tmp = File('${file.path}.tmp');
    tmp.openSync(mode: FileMode.write)
      ..writeStringSync(
        jsonEncode({
          'version': 1,
          'accounts': [for (final a in doc.accounts) a.toJson()],
          if (doc.recovery != null) 'recovery': doc.recovery!.toJson(),
          if (doc.pending.isNotEmpty)
            'pending': [for (final e in doc.pending) e.toJson()],
          if (doc.openSession != null) 'openSession': doc.openSession!.toJson(),
          if (doc.deviceId != null) 'deviceId': doc.deviceId,
        }),
      )
      ..flushSync()
      ..closeSync();
    tmp.renameSync(file.path);
  }

  /// Applies [change] to the account with [id] and writes the list.
  /// [check] sees the whole list first, in the same turn, and may throw to
  /// leave it unchanged: a rule over everyone (someone must still be able
  /// to add people) holds only if no change comes between it and the write.
  Future<DeviceAccount> update(
    String id,
    DeviceAccount Function(DeviceAccount) change, {
    void Function(List<DeviceAccount> accounts)? check,
  }) => _inTurn(() async {
    final doc = await _readAll();
    check?.call(doc.accounts);
    final accounts = [...doc.accounts];
    final i = accounts.indexWhere((a) => a.id == id);
    if (i < 0) throw StateError('No account $id');
    final changed = change(accounts[i]);
    accounts[i] = changed;
    await _writeDoc(doc.copyWith(accounts: accounts));
    return changed;
  });
}

/// One person who can sign in.
class DeviceAccount {
  const DeviceAccount({
    required this.id,
    required this.name,
    required this.practitionerId,
    required this.personId,
    required this.salt,
    required this.kdf,
    required this.roles,
    required this.occupation,
    this.failures = 0,
    this.disabled = false,
    this.acknowledged = const [],
    this.addsPeople = false,
    this.mustChangePin = false,
    this.secretKind = SecretKind.pin,
    this.biometric = false,
    this.biometricFailures = 0,
  });

  factory DeviceAccount.fromJson(Map<String, dynamic> json) => DeviceAccount(
    id: json['id'] as String,
    name: json['name'] as String,
    practitionerId: json['practitionerId'] as String,
    personId: json['personId'] as String,
    salt: base64Decode(json['salt'] as String),
    kdf: KdfParams.fromJson(json['kdf'] as Map<String, dynamic>),
    roles: {
      for (final r in json['roles'] as List<dynamic>)
        ScarabRole.values.byName(r as String),
    },
    occupation: Occupation.fromJson(
      json['occupation'] as Map<String, dynamic>,
    ),
    failures: json['failures'] as int,
    disabled: json['disabled'] as bool,
    acknowledged: [
      for (final id in json['acknowledged'] as List<dynamic>? ?? const [])
        id as String,
    ],
    addsPeople: json['addsPeople'] as bool? ?? false,
    mustChangePin: json['mustChangePin'] as bool? ?? false,
    // Accounts made before passwords and biometrics existed: a PIN, off.
    secretKind: SecretKind.values.byName(
      json['secretKind'] as String? ?? SecretKind.pin.name,
    ),
    biometric: json['biometric'] as bool? ?? false,
    biometricFailures: json['biometricFailures'] as int? ?? 0,
  );

  final String id;

  /// The name shown on the sign-in screen.
  final String name;

  /// The id of this person's Practitioner resource in the store.
  final String practitionerId;

  /// The person's one id on every phone they sign in on ([PersonId]); on
  /// their Practitioner record and in every log entry about them.
  final String personId;

  final List<int> salt;
  final KdfParams kdf;

  /// What they do here (ACCESS-ROLES "Roles"); the sum of these is what
  /// they may see and do. [addsPeople] is separate.
  final Set<ScarabRole> roles;

  /// Their occupation, named in every log entry about what they did.
  final Occupation occupation;

  /// Wrong PINs since the last right one.
  final int failures;

  /// The PIN stopped working after too many wrong ones; a colleague must
  /// set a new one.
  final bool disabled;

  /// Ids of the recovery AuditEvents this person has been shown.
  final List<String> acknowledged;

  /// May add people, give and take roles, and reset PINs (HL7 EHR-S FM
  /// TI.1.1-08: "manage password reset as an administrative function";
  /// TI.1.2-03: roles, "clinician versus administrator"). Grey,
  /// 2026-11-25: whoever sets up the device can; they can give it to
  /// others; only they add people or reset PINs. It can be taken away,
  /// except from the last who can (people-v1, accepted 2026-12-13). It
  /// opens no chart. Grey, 2026-12-14: no title ("lead" was confusing); on
  /// screen it is "Can add people and set PINs" (people-v2).
  final bool addsPeople;

  /// Someone else set this PIN, so it is known to them: the person must
  /// choose a new one when they next sign in (HL7 TI.1.1-09).
  final bool mustChangePin;

  /// A PIN on the keypad, or a password on the keyboard.
  final SecretKind secretKind;

  /// Signs in with the phone's fingerprint or face, the PIN or password
  /// kept as the other way in (Grey, 2026-11-29). A copy of the store key
  /// sits in the vault under [biometricVaultName], usable only after a
  /// strong (Class 3) fingerprint or face match.
  final bool biometric;

  /// Fingerprints or faces not matched since the last sign-in. At
  /// SessionController.maxBiometricFailures the PIN or password is needed.
  final int biometricFailures;

  /// Where this account's locked store key is kept in the vault.
  String get vaultName => 'account-$id';

  /// Where the copy of the store key opened by fingerprint or face is kept.
  String get biometricVaultName => 'biometric-$id';

  DeviceAccount copyWith({
    int? failures,
    bool? disabled,
    List<int>? salt,
    KdfParams? kdf,
    List<String>? acknowledged,
    Set<ScarabRole>? roles,
    Occupation? occupation,
    bool? addsPeople,
    bool? mustChangePin,
    SecretKind? secretKind,
    bool? biometric,
    int? biometricFailures,
  }) => DeviceAccount(
    id: id,
    name: name,
    practitionerId: practitionerId,
    personId: personId,
    salt: salt ?? this.salt,
    kdf: kdf ?? this.kdf,
    roles: roles ?? this.roles,
    occupation: occupation ?? this.occupation,
    failures: failures ?? this.failures,
    disabled: disabled ?? this.disabled,
    acknowledged: acknowledged ?? this.acknowledged,
    addsPeople: addsPeople ?? this.addsPeople,
    mustChangePin: mustChangePin ?? this.mustChangePin,
    secretKind: secretKind ?? this.secretKind,
    biometric: biometric ?? this.biometric,
    biometricFailures: biometricFailures ?? this.biometricFailures,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'practitionerId': practitionerId,
    'personId': personId,
    'salt': base64Encode(salt),
    'kdf': kdf.toJson(),
    'roles': [
      for (final r in ScarabRole.values)
        if (roles.contains(r)) r.name,
    ],
    'occupation': occupation.toJson(),
    'failures': failures,
    'disabled': disabled,
    'acknowledged': acknowledged,
    'addsPeople': addsPeople,
    'mustChangePin': mustChangePin,
    'secretKind': secretKind.name,
    'biometric': biometric,
    'biometricFailures': biometricFailures,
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

/// What a sign-in event waiting in the account list was.
enum PendingSignInKind {
  /// A wrong PIN.
  wrongPin,

  /// The wrong PIN that stopped the PIN.
  pinStopped,

  /// A fingerprint or face not matched.
  wrongBiometric,

  /// The unmatched fingerprint or face that reached the limit.
  biometricStopped,
}

/// A sign-in event that happened while the store was locked.
class PendingSignInEvent {
  const PendingSignInEvent({
    required this.kind,
    required this.accountId,
    required this.at,
  });

  factory PendingSignInEvent.fromJson(Map<String, dynamic> json) =>
      PendingSignInEvent(
        kind: PendingSignInKind.values.byName(json['kind'] as String),
        accountId: json['accountId'] as String,
        at: DateTime.parse(json['at'] as String),
      );

  final PendingSignInKind kind;
  final String accountId;
  final DateTime at;

  Map<String, dynamic> toJson() => {
    'kind': kind.name,
    'accountId': accountId,
    'at': at.toUtc().toIso8601String(),
  };
}

/// Who is signed in now, and since when.
class OpenSession {
  const OpenSession({required this.accountId, required this.since});

  factory OpenSession.fromJson(Map<String, dynamic> json) => OpenSession(
    accountId: json['accountId'] as String,
    since: DateTime.parse(json['since'] as String),
  );

  final String accountId;
  final DateTime since;

  Map<String, dynamic> toJson() => {
    'accountId': accountId,
    'since': since.toUtc().toIso8601String(),
  };
}

/// The whole account file.
class _Doc {
  const _Doc({
    this.accounts = const [],
    this.recovery,
    this.pending = const [],
    this.openSession,
    this.deviceId,
  });

  final List<DeviceAccount> accounts;
  final RecoveryRecord? recovery;
  final List<PendingSignInEvent> pending;
  final OpenSession? openSession;
  final String? deviceId;

  _Doc copyWith({
    List<DeviceAccount>? accounts,
    RecoveryRecord? Function()? recovery,
    List<PendingSignInEvent>? pending,
    OpenSession? Function()? openSession,
    String? deviceId,
  }) => _Doc(
    accounts: accounts ?? this.accounts,
    recovery: recovery == null ? this.recovery : recovery(),
    pending: pending ?? this.pending,
    openSession: openSession == null ? this.openSession : openSession(),
    deviceId: deviceId ?? this.deviceId,
  );
}
