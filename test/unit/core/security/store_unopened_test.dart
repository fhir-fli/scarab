import 'dart:io';
import 'dart:math';

import 'package:fhir_r4/fhir_r4.dart';
import 'package:fhirant_db/fhirant_db.dart' show FhirAntDb, openStoreFileRawKey;
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scarab/core/fhir/fhir_store.dart';
import 'package:scarab/core/security/recovery_audit.dart';
import 'package:scarab/core/security/session.dart';

import '../../../helpers/helpers.dart';

/// A store that opens and reads, but whose every save fails.
class _NoSaves extends DeviceStore {
  _NoSaves(super.db);

  @override
  Future<Resource> create(Resource resource) =>
      Future.error(StateError('save refused (test)'));
}

/// Opens the rig's store as [_NoSaves].
Future<DeviceStore> Function(Uint8List, StoreOpener) _noSavesAt(
  SessionRig rig,
) => (key, _) async {
  final db = FhirAntDb(openStoreFileRawKey(rig.storeFile, key));
  await db.initialize();
  return _NoSaves(db);
};

/// How many uses of the recovery code the store holds, read signed in.
Future<int> _usesRecorded(ProviderContainer c, String id) async {
  await c.read(sessionProvider.notifier).lock();
  await c.read(sessionProvider.notifier).unlock(accountId: id, pin: goodPin);
  final events = await (c.read(sessionProvider) as SessionUnlocked).deviceStore
      .search(
        resourceType: 'AuditEvent',
        parameters: const {
          'type': [RecoveryAudit.typeSearch],
        },
      );
  return events
      .whereType<AuditEvent>()
      .where(
        (e) => e.subtype?.any((c) => c.code?.valueString == '110127') ?? false,
      )
      .length;
}

// A right PIN, fingerprint or recovery code whose store will not open.
// On a Pixel 7 (2026-12-24) the open threw from FhirAntDb.initialize,
// unhandled: the sign-in screen stayed disabled with no message until the
// app was killed. Here the store file is damaged the way a real one can
// be, so the real opener fails as it would on the phone.

SessionController _ctl(ProviderContainer c) => c.read(sessionProvider.notifier);

SessionState _state(ProviderContainer c) => c.read(sessionProvider);

/// Replaces the store's files with random bytes: a damaged file.
void _damage(SessionRig rig) {
  final dir = rig.storeFile.parent;
  for (final f in dir.listSync().whereType<File>()) {
    f.deleteSync();
  }
  final random = Random(7);
  rig.storeFile.writeAsBytesSync(
    Uint8List.fromList(List.generate(64 * 1024, (_) => random.nextInt(256))),
  );
}

/// The errors reported while the test runs.
List<FlutterErrorDetails> _reported() {
  final seen = <FlutterErrorDetails>[];
  final before = FlutterError.onError;
  FlutterError.onError = seen.add;
  addTearDown(() => FlutterError.onError = before);
  return seen;
}

/// Achieng's account made, with the recovery code written down and
/// fingerprint sign-in on; locked. Returns the recovery code.
Future<(ProviderContainer, String)> _setUp(SessionRig rig) async {
  final c = rig.container();
  await _ctl(c).start();
  await _ctl(
    c,
  ).createFirstAccount(work: clinicianWork, name: 'Achieng', pin: goodPin);
  final code = (_state(c) as SessionUnlocked).recoveryCode!;
  await _ctl(c).recoveryCodeRecorded();
  await _ctl(c).enableBiometric(confirmPin: goodPin);
  await _ctl(c).lock();
  return (c, code);
}

void _expectUnopened(ProviderContainer c, List<FlutterErrorDetails> seen) {
  final s = _state(c);
  expect(s, isA<SessionLocked>());
  expect((s as SessionLocked).message, isA<StoreUnopened>());
  expect(
    englishText(s.message),
    'The records on this phone could not be opened. This is not because '
    'of a wrong try. Try again. If it happens again, ask whoever looks '
    'after this phone for help.',
  );
  expect(seen, isNotEmpty, reason: 'the failure is reported');
  expect(seen.last.library, 'scarab sign-in');
}

void main() {
  test(
    'a right PIN whose store will not open says so, and counts no wrong try',
    () async {
      final rig = await SessionRig.create();
      final (c, _) = await _setUp(rig);
      final id = (_state(c) as SessionLocked).accounts.single.id;
      _damage(rig);
      final seen = _reported();

      await _ctl(c).unlock(accountId: id, pin: goodPin);
      _expectUnopened(c, seen);
      expect((await rig.registry.read()).single.failures, 0);

      // Asked again, it answers again: nothing is left waiting.
      await _ctl(c).unlock(accountId: id, pin: goodPin);
      _expectUnopened(c, seen);
      expect(seen, hasLength(2));
    },
  );

  test('a fingerprint whose store will not open says so', () async {
    final rig = await SessionRig.create();
    final (c, _) = await _setUp(rig);
    final id = (_state(c) as SessionLocked).accounts.single.id;
    _damage(rig);
    final seen = _reported();

    await _ctl(c).unlockWithBiometric(accountId: id);
    _expectUnopened(c, seen);
    expect((await rig.registry.read()).single.biometricFailures, 0);
  });

  test('a recovery code whose store will not open says so', () async {
    final rig = await SessionRig.create();
    final (c, code) = await _setUp(rig);
    final before = (await rig.registry.readRecovery())!.failures;
    _damage(rig);
    final seen = _reported();

    await _ctl(c).recover(code);
    _expectUnopened(c, seen);
    expect((await rig.registry.readRecovery())!.failures, before);
  });

  test('the store that failed is not left open', () async {
    // After the failure the store file can be put back and opened: a
    // connection left open from the failed try would hold it.
    final rig = await SessionRig.create();
    final (c, _) = await _setUp(rig);
    final id = (_state(c) as SessionLocked).accounts.single.id;
    final dir = rig.storeFile.parent;
    final saved = Directory('${rig.dir.path}/saved')..createSync();
    for (final f in dir.listSync().whereType<File>()) {
      f.copySync('${saved.path}/${f.uri.pathSegments.last}');
    }
    _damage(rig);
    _reported();

    await _ctl(c).unlock(accountId: id, pin: goodPin);
    expect((_state(c) as SessionLocked).message, isA<StoreUnopened>());

    for (final f in dir.listSync().whereType<File>()) {
      f.deleteSync();
    }
    for (final f in saved.listSync().whereType<File>()) {
      f.copySync('${dir.path}/${f.uri.pathSegments.last}');
    }
    await _ctl(c).unlock(accountId: id, pin: goodPin);
    expect(_state(c), isA<SessionUnlocked>());
  });

  group('the store opens, then the sign-in fails', () {
    /// Opens the real store and closes it before handing it over: every
    /// write the sign-in makes to it then fails.
    Future<DeviceStore> closedStore(Uint8List key, StoreOpener real) async {
      final store = await real.open(key);
      await store.close();
      return store;
    }

    test('a right PIN says so, counts no try, and holds nothing', () async {
      final rig = await SessionRig.create();
      final (c, _) = await _setUp(rig);
      final id = (_state(c) as SessionLocked).accounts.single.id;
      rig.openStore = closedStore;
      final seen = _reported();

      await _ctl(c).unlock(accountId: id, pin: goodPin);
      _expectUnopened(c, seen);
      expect((await rig.registry.read()).single.failures, 0);

      rig.openStore = null;
      await _ctl(c).unlock(accountId: id, pin: goodPin);
      expect(_state(c), isA<SessionUnlocked>());
    });

    test(
      'a right recovery code says so, counts no try, and still works',
      () async {
        final rig = await SessionRig.create();
        final (c, code) = await _setUp(rig);
        final before = (await rig.registry.readRecovery())!.failures;
        rig.openStore = closedStore;
        final seen = _reported();

        await _ctl(c).recover(code);
        _expectUnopened(c, seen);
        expect((await rig.registry.readRecovery())!.failures, before);

        rig.openStore = null;
        await _ctl(c).recover(code);
        expect(_state(c), isA<SessionRecovering>());
      },
    );

    test('a code replaced just before the failure is put back', () async {
      // The new code went into the vault, then saving its record failed:
      // it was never shown, so the old one must open the vault again.
      final rig = await SessionRig.create();
      final (c, code) = await _setUp(rig);
      final old = (await rig.registry.readRecovery())!;
      rig.failRecoveryWrite = (r) => !listEquals(r.salt, old.salt);
      final seen = _reported();

      await _ctl(c).recover(code);
      _expectUnopened(c, seen);
      expect((await rig.registry.readRecovery())!.failures, old.failures);

      rig.failRecoveryWrite = null;
      await _ctl(c).recover(code);
      expect(_state(c), isA<SessionRecovering>());
      // The use that failed is not recorded: only the one that opened.
      final id = (await rig.registry.read()).single.id;
      expect(await _usesRecorded(c, id), 1);
    });

    test(
      'a sign-in whose record fails takes its open-session mark back',
      () async {
        // Otherwise the next sign-in records the end of a session that never
        // opened.
        final rig = await SessionRig.create();
        final (c, _) = await _setUp(rig);
        final id = (_state(c) as SessionLocked).accounts.single.id;
        rig.openStore = _noSavesAt(rig);
        final seen = _reported();

        await _ctl(c).unlock(accountId: id, pin: goodPin);
        _expectUnopened(c, seen);
        expect(await rig.registry.readOpenSession(), isNull);
      },
    );

    test('a recovery code whose use cannot be recorded still works', () async {
      final rig = await SessionRig.create();
      final (c, code) = await _setUp(rig);
      final before = (await rig.registry.readRecovery())!.failures;
      rig.openStore = _noSavesAt(rig);
      final seen = _reported();

      await _ctl(c).recover(code);
      _expectUnopened(c, seen);
      expect((await rig.registry.readRecovery())!.failures, before);

      rig.openStore = null;
      await _ctl(c).recover(code);
      expect(_state(c), isA<SessionRecovering>());
    });

    test(
      'an account list that cannot be read still shows the message',
      () async {
        final rig = await SessionRig.create();
        final (c, _) = await _setUp(rig);
        final id = (_state(c) as SessionLocked).accounts.single.id;
        rig.openStore = (key, real) async {
          rig.failAccountReads = true;
          return real.open(key);
        };
        _damage(rig);
        final seen = _reported();

        await _ctl(c).unlock(accountId: id, pin: goodPin);
        rig.failAccountReads = false;
        expect((_state(c) as SessionLocked).message, isA<StoreUnopened>());
        expect((_state(c) as SessionLocked).accounts.single.id, id);
        expect(seen, isNotEmpty);
      },
    );
  });

  test('a sign-in that opened and then locked out of sight is not called '
      'unopened', () async {
    // Finished while the app was out of sight, the sign-in locks at once.
    // That lock failing (here: the account list unreadable) is the
    // session's failure, thrown as before, not a store that would not open.
    final rig = await SessionRig.create();
    final (c, _) = await _setUp(rig);
    final id = (_state(c) as SessionLocked).accounts.single.id;
    await _ctl(c).lockInBackground();
    final sub = c.listen<SessionState>(sessionProvider, (_, next) {
      if (next is SessionUnlocked) rig.failAccountReads = true;
    });
    addTearDown(sub.close);
    final seen = _reported();

    await expectLater(
      _ctl(c).unlock(accountId: id, pin: goodPin),
      throwsA(isA<FileSystemException>()),
    );
    rig.failAccountReads = false;
    expect(
      seen.where((d) => d.library == 'scarab sign-in'),
      isEmpty,
      reason: 'not reported as a store that would not open',
    );
    final s = _state(c);
    expect(s is SessionLocked && s.message is StoreUnopened, isFalse);
  });
}
