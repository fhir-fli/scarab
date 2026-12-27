// A take-off fhirant leaves waiting on the store's sync lease is cancelled
// when the store closes (FhirStore close, MainServerSync
// cancelWaitingTakeOffs, fhirant #219), so it never runs against the
// closed store. Against a real fhirant main server in this process: the
// person is deactivated there, and another process's sync holds this
// phone's lease, so the take-off of what she could read waits.

import 'dart:typed_data';

import 'package:fhirant_db/fhirant_db.dart' show FhirAntDb, openStoreFileRawKey;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:logging/logging.dart';
import 'package:scarab/core/fhir/fhir_store.dart';
import 'package:scarab/core/security/session.dart';

import '../../../helpers/helpers.dart';

SessionController _ctl(ProviderContainer c) => c.read(sessionProvider.notifier);

SessionUnlocked _in(ProviderContainer c) =>
    c.read(sessionProvider) as SessionUnlocked;

/// How long the phone's sync lease stands unrenewed in this test.
const _stale = Duration(seconds: 1);

void main() {
  late MainServerRig main;

  setUp(() async => main = await MainServerRig.start());
  tearDown(() => main.stop());

  test('a take-off waiting on the lease does not run after the store '
      'closes', () async {
    DeviceStore.syncLeaseStaleAfter = _stale;
    addTearDown(() => DeviceStore.syncLeaseStaleAfter = null);
    final warnings = <String>[];
    final logged = Logger.root.onRecord.listen((r) {
      if (r.level >= Level.WARNING) warnings.add('${r.message} ${r.error}');
    });
    addTearDown(logged.cancel);

    // Live updates hold the lease while open; this test's other process
    // needs it.
    final rig = await SessionRig.create()
      ..liveUpdates = false;
    late Uint8List storeKey;
    rig.openStore = (key, real) {
      storeKey = key;
      return real.open(key);
    };
    final c = rig.container();
    await _ctl(c).start();
    await _ctl(
      c,
    ).createFirstAccount(work: clinicianWork, name: 'Achieng', pin: goodPin);
    await _ctl(c).recoveryCodeRecorded();
    await _ctl(c).joinMainServer(confirmPin: goodPin, await main.invitation());
    await _ctl(c).syncIdle();
    final personId = _in(c).account.personId;
    await main.approve(personId);
    await _ctl(c).syncNow();
    await _ctl(c).syncIdle();
    expect(_ctl(c).syncStatus!.value.awaitingApproval, isFalse);

    // Deactivated at the main server; another process's sync holds this
    // phone's lease, as a second store connection to the same file.
    final user = await main.db.getUserByPersonId(personId);
    await main.db.deactivateUser(user!.id);
    // Signed out and in again: the sign-in kept from before goes with the
    // session, so the next sync signs her in afresh.
    final account = _in(c).account;
    await _ctl(c).lock();
    await _ctl(c).unlock(accountId: account.id, pin: goodPin);
    await _ctl(c).syncIdle();
    final other = FhirAntDb(openStoreFileRawKey(rig.storeFile, storeKey));
    addTearDown(other.close);
    expect(
      await other.claimSyncLease('other', main.base, staleAfter: _stale),
      isTrue,
    );
    await _ctl(c).syncNow();
    await _ctl(c).syncIdle();
    // The sign-in was refused, and the take-off is waiting on the lease.
    expect(_ctl(c).syncStatus!.value.problem, contains('deactivated'));
    await _ctl(c).lock();

    // Well past the lease going stale: the waiting take-off would have run
    // against the closed store, and fhirant logs it as not made.
    await Future<void>.delayed(_stale * 3);
    expect(
      warnings.where((w) => w.contains('take-off')),
      isEmpty,
      reason: 'a take-off ran after the store closed',
    );
  });
}
