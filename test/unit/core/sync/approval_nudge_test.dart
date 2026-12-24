// A person waiting for the main server's approval on this phone is synced
// the moment an administrator approves them there, with nobody tapping
// Sync now (Grey 2026-12-24; fhirant MainServerSync.watchApprovals, #208).
// Before, the phone stayed "waiting for approval" until the next save or
// tap: on the emulator, still waiting 60 s after an approval made 1 s
// after the join. Against a real fhirant main server in this process.

import 'package:fhir_r4/fhir_r4.dart';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scarab/core/security/session.dart';

import '../../../helpers/helpers.dart';

SessionController _ctl(ProviderContainer c) => c.read(sessionProvider.notifier);

SessionUnlocked _in(ProviderContainer c) =>
    c.read(sessionProvider) as SessionUnlocked;

void main() {
  late MainServerRig main;

  setUp(() async => main = await MainServerRig.start());
  tearDown(() => main.stop());

  test('approved at the main server, the phone syncs with no tap', () async {
    final rig = await SessionRig.create();
    final c = rig.container();
    await _ctl(c).start();
    await _ctl(
      c,
    ).createFirstAccount(work: clinicianWork, name: 'Achieng', pin: goodPin);
    await _ctl(c).recoveryCodeRecorded();
    await _ctl(c).joinMainServer(confirmPin: goodPin, await main.invitation());
    await _ctl(c).syncIdle();
    expect(_ctl(c).syncStatus!.value.awaitingApproval, isTrue);
    await _in(c).store.create(
      Patient(
        id: 'p1'.toFhirString,
        name: [HumanName(family: 'Akello'.toFhirString)],
      ),
    );
    await _ctl(c).syncIdle();
    expect(
      await main.db.getResource(R4ResourceType.Patient, 'p1'),
      isNull,
      reason: 'not approved yet: it waits on the phone',
    );

    final approved = Stopwatch()..start();
    await main.approve(_in(c).account.personId);
    await eventually(
      () async =>
          await main.db.getResource(R4ResourceType.Patient, 'p1') != null,
      within: const Duration(seconds: 20),
      reason: 'the phone never synced after the approval',
    );
    debugPrint(
      'approval to the save at the main server: '
      '${approved.elapsedMilliseconds} ms',
    );
    await eventually(
      () => !_ctl(c).syncStatus!.value.awaitingApproval,
      reason: 'still shown as waiting for approval',
    );
  });
}
