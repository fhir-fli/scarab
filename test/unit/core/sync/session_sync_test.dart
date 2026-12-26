// The session's records sync against a real fhirant main server in this
// process (Scarab SYNC-PLAN.md S3): it runs at sign-in, after each save
// and after a join, as the person signed in alone (Grey 2026-12-18), each
// of their versions going up as them once the main server's administrator
// approved them (fhirant MainServerSync.startAsPeople). The lock calls
// off a sync under way and closes the store only once it has ended (NIST
// SP 800-63B-4 session management: an ended session "SHALL be
// terminated").

import 'dart:async';

import 'package:fhir_r4/fhir_r4.dart';
import 'package:fhirant_db/fhirant_db.dart' show localSavedByUrl;
import 'package:fhirant_server/fhirant_server.dart' show DeviceInvitation;
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scarab/core/fhir/fhir_store.dart';
import 'package:scarab/core/fhir/specialty.dart';
import 'package:scarab/core/security/roles.dart';
import 'package:scarab/core/security/session.dart';

import '../../../helpers/helpers.dart';

SessionController _ctl(ProviderContainer c) => c.read(sessionProvider.notifier);

SessionUnlocked _in(ProviderContainer c) =>
    c.read(sessionProvider) as SessionUnlocked;

Patient _patient(String id) => Patient(
  id: FhirId(id),
  name: [HumanName(family: FhirString('Akello'))],
);

/// A phone with its first person, Achieng, signed in.
Future<ProviderContainer> _phone(SessionRig rig) async {
  final c = rig.container();
  await _ctl(c).start();
  await _ctl(c).createFirstAccount(
    work: clinicianWork,
    name: 'Achieng',
    pin: goodPin,
  );
  await _ctl(c).recoveryCodeRecorded();
  return c;
}

/// Joins the phone in [c] to the main server [main], through [address]
/// when given, and lets its first sync ask for the person signed in.
Future<void> _join(
  ProviderContainer c,
  MainServerRig main, {
  String? address,
}) async {
  final code = await main.invitation();
  await _ctl(c).joinMainServer(
    confirmPin: goodPin,
    address == null
        ? code
        : DeviceInvitation(
            mainServer: address,
            code: code.code,
            certificate: code.certificate,
          ),
  );
  await _ctl(c).syncIdle();
}

/// Waits until [done] answers true, up to 20 s.
Future<void> _until(FutureOr<bool> Function() done, String what) async {
  final end = DateTime.now().add(const Duration(seconds: 20));
  while (!await done()) {
    if (DateTime.now().isAfter(end)) fail('Never: $what');
    await Future<void>.delayed(const Duration(milliseconds: 50));
  }
}

Future<Resource?> _above(MainServerRig main, String id) =>
    main.db.getResource(R4ResourceType.Patient, id);

void main() {
  late MainServerRig main;

  setUp(() async => main = await MainServerRig.start());
  tearDown(() => main.stop());

  test('a save goes up as the person who saved it, once the main server '
      'has approved them; when it went through outlasts the session', () async {
    final rig = await SessionRig.create();
    final c = await _phone(rig);
    final achieng = _in(c).account;
    await _join(c, main);
    // The join's sync asked for Achieng; nobody approved her yet.
    expect(await main.asks(), {achieng.personId: 'waiting'});
    expect(_ctl(c).syncStatus!.value.problem, isNotNull);
    expect(_ctl(c).syncStatus!.value.lastReached, isNull);

    await main.approve(achieng.personId);
    await _in(c).store.create(_patient('p1'));
    await _ctl(c).syncIdle();
    final above = await _above(main, 'p1');
    expect(await main.savers('Patient/p1'), {'1': achieng.personId});
    // Kept as a real main server keeps it (fhirant bin/server.dart,
    // savesSaverInVersion): in the version itself, with no version_savers
    // row.
    expect(
      [
        for (final e in above!.meta?.extension_ ?? <FhirExtension>[])
          if (e.url.valueString == localSavedByUrl) e.valueX?.toString(),
      ],
      [achieng.personId],
    );
    final rows = await main.db
        .customSelect('SELECT COUNT(*) AS n FROM version_savers')
        .getSingle();
    expect(rows.read<int>('n'), 0);
    final status = _ctl(c).syncStatus!.value;
    expect(status.problem, isNull);
    expect(status.mainServer, main.base);
    final reached = status.lastReached;
    expect(reached, isNotNull);

    await _ctl(c).lock();
    await _ctl(c).unlock(accountId: achieng.id, pin: goodPin);
    await _ctl(c).syncIdle();
    expect(
      _ctl(c).syncStatus!.value.lastReached!.isBefore(reached!),
      isFalse,
    );
  });

  test('a person added with a specialty: their Practitioner and '
      'PractitionerRole go up as whoever added them, and nothing is '
      'refused', () async {
    final rig = await SessionRig.create();
    final c = await _phone(rig);
    final achieng = _in(c).account;
    await _join(c, main);
    await main.approve(achieng.personId, canAddPeople: true);
    final okello = await _ctl(c).addAccount(
      confirmPin: goodPin,
      work: Work(
        roles: const {ScarabRole.clinician},
        occupation: const Occupation.isco('2221', 'Nursing Professionals'),
        specialty: Specialty.byCode('394579002'),
      ),
      name: 'Okello',
      pin: otherPin,
    );
    // No syncNow: adding a person and changing their specialty each
    // start a sync, as a save does.
    await _ctl(c).setSpecialty(okello.id, Specialty.byCode('394537008'));
    await _ctl(c).syncIdle();
    final status = _ctl(c).syncStatus!.value;
    expect(status.refused, isEmpty);
    expect(status.problem, isNull);
    final here = (await _in(c).deviceStore.search(
      resourceType: 'PractitionerRole',
      parameters: {
        'practitioner': ['Practitioner/${okello.practitionerId}'],
      },
    )).single;
    final role = await main.db.getResource(
      R4ResourceType.PractitionerRole,
      here.id!.valueString!,
    ) as PractitionerRole?;
    expect(role, isNotNull);
    expect(
      role!.specialty!.single.coding!.single.code!.valueString,
      '394537008',
    );
    expect(
      (await main.savers('PractitionerRole/${role.id!.valueString}')).values,
      everyElement(achieng.personId),
    );
  });

  test('live updates: a record written at the main server reaches the '
      'phone with nothing saved on the phone', () async {
    final rig = await SessionRig.create();
    final c = await _phone(rig);
    final achieng = _in(c).account;
    await _join(c, main);
    await main.approve(achieng.personId);
    // Approved: the next sync reaches the main server and opens them.
    await _ctl(c).syncNow();
    await _ctl(c).syncIdle();
    await _until(() => _ctl(c).syncStatus!.value.live, 'live updates bound');
    await main.putPatient('from-above', 'Okot');
    await _until(
      () async =>
          await _in(c).deviceStore.read(
            resourceType: 'Patient',
            id: 'from-above',
          ) !=
          null,
      'the record from the main server here',
    );
  });

  test('live updates for a read-only person too (fhirant #204)', () async {
    final rig = await SessionRig.create();
    final c = await _phone(rig);
    final achieng = _in(c).account;
    await _join(c, main);
    await main.approve(achieng.personId, role: 'readonly');
    await _ctl(c).syncNow();
    await _ctl(c).syncIdle();
    await _until(() => _ctl(c).syncStatus!.value.live, 'live updates bound');
    await main.putPatient('read-only-sees', 'Okot');
    await _until(
      () async =>
          await _in(c).deviceStore.read(
            resourceType: 'Patient',
            id: 'read-only-sees',
          ) !=
          null,
      'the record from the main server here',
    );
  });

  test('live updates end with the lock, before the store closes: nothing '
      'fails after', () async {
    final errors = <FlutterErrorDetails>[];
    final before = FlutterError.onError;
    FlutterError.onError = errors.add;
    addTearDown(() => FlutterError.onError = before);
    final rig = await SessionRig.create();
    final c = await _phone(rig);
    final achieng = _in(c).account;
    await _join(c, main);
    await main.approve(achieng.personId);
    await _ctl(c).syncNow();
    await _ctl(c).syncIdle();
    await _until(() => _ctl(c).syncStatus!.value.live, 'live updates bound');
    await _ctl(c).lock();
    expect(_ctl(c).syncStatus, isNull);
    // Written after the lock: nothing takes it (the store is closed, and
    // taking it would throw on a closed store).
    await main.putPatient('after-lock', 'Okot');
    await Future<void>.delayed(const Duration(milliseconds: 500));
    expect(errors, isEmpty);
  });

  test('a person added, with nothing else saved: their Practitioner goes '
      'up by itself', () async {
    final rig = await SessionRig.create();
    final c = await _phone(rig);
    final achieng = _in(c).account;
    await _join(c, main);
    await main.approve(achieng.personId, canAddPeople: true);
    final okello = await _ctl(c).addAccount(
      confirmPin: goodPin,
      work: clinicianWork,
      name: 'Okello',
      pin: otherPin,
    );
    await _ctl(c).syncIdle();
    expect(
      await main.db.getResource(
        R4ResourceType.Practitioner,
        okello.practitionerId,
      ),
      isNotNull,
    );
  });

  test('approved there without "can add people": a colleague she adds is '
      'refused there, kept on the phone and listed as refused', () async {
    // fhirant #215: only an account that may add people writes another
    // person's Practitioner; the main server's administrator grants it.
    final rig = await SessionRig.create();
    final c = await _phone(rig);
    final achieng = _in(c).account;
    await _join(c, main);
    await main.approve(achieng.personId);
    final okello = await _ctl(c).addAccount(
      confirmPin: goodPin,
      work: clinicianWork,
      name: 'Okello',
      pin: otherPin,
    );
    await _ctl(c).syncIdle();
    final key = 'Practitioner/${okello.practitionerId}';
    expect(
      await main.db.getResource(
        R4ResourceType.Practitioner,
        okello.practitionerId,
      ),
      isNull,
    );
    final status = _ctl(c).syncStatus!.value;
    expect([for (final r in status.refused) r.key], contains(key));
    expect(
      await _in(c).deviceStore.read(
        resourceType: 'Practitioner',
        id: okello.practitionerId,
      ),
      isNotNull,
    );
  });

  test(
    'a changed occupation goes up by itself, with nothing else saved',
    () async {
      final rig = await SessionRig.create();
      final c = await _phone(rig);
      final achieng = _in(c).account;
      await _join(c, main);
      await main.approve(achieng.personId, canAddPeople: true);
      final okello = await _ctl(c).addAccount(
        confirmPin: goodPin,
        work: clinicianWork,
        name: 'Okello',
        pin: otherPin,
      );
      await _ctl(c).syncIdle();
      await _ctl(c).setOccupation(
        okello.id,
        const Occupation.isco('2221', 'Nursing Professionals'),
      );
      await _ctl(c).syncIdle();
      final here = (await _in(c).deviceStore.search(
        resourceType: 'PractitionerRole',
        parameters: {
          'practitioner': ['Practitioner/${okello.practitionerId}'],
        },
      )).single;
      final role = await main.db.getResource(
        R4ResourceType.PractitionerRole,
        here.id!.valueString!,
      ) as PractitionerRole?;
      expect(
        [
          for (final c in role!.code!)
            ...?c.coding?.map((x) => x.code?.valueString),
        ],
        contains('2221'),
      );
    },
  );

  test('only the person signed in is synced: what another saved waits on '
      'the phone, shown with who saved it, until they sign in', () async {
    // Grey 2026-12-18: the phone syncs each person only while that person
    // is signed in on it.
    final rig = await SessionRig.create();
    final c = await _phone(rig);
    final achieng = _in(c).account;
    final okello = await _ctl(c).addAccount(
      confirmPin: goodPin,
      work: clinicianWork,
      name: 'Okello',
      pin: otherPin,
    );
    await _join(c, main);
    await main.approve(achieng.personId, canAddPeople: true);
    await _ctl(c).lock();
    await _ctl(c).unlock(accountId: okello.id, pin: otherPin);
    await _ctl(c).changeOwnPin(confirmPin: otherPin, '630174');
    await _in(c).store.create(_patient('by-okello'));
    await _ctl(c).syncIdle();
    // Not approved there yet: his save waits, and his sync says why.
    expect(await _above(main, 'by-okello'), isNull);
    expect((await main.asks())[okello.personId], 'waiting');
    expect(_ctl(c).syncStatus!.value.problem, contains('Okello'));
    await _ctl(c).lock();

    await main.approve(okello.personId);
    await _ctl(c).unlock(accountId: achieng.id, pin: goodPin);
    await _in(c).store.create(_patient('by-achieng'));
    await _ctl(c).syncIdle();
    expect(await _above(main, 'by-achieng'), isNotNull);
    // Approved, but not signed in: nothing goes up as him.
    expect(await _above(main, 'by-okello'), isNull);
    final status = _ctl(c).syncStatus!.value;
    // His waiting save fails no sync of hers.
    expect(status.problem, isNull);
    expect(
      [
        for (final w in status.toSend)
          if (w.key == 'Patient/by-okello') w.savedBy,
      ],
      [okello.personId],
    );
    expect(status.toSend.where((w) => w.key == 'Patient/by-achieng'), isEmpty);
    await _ctl(c).lock();

    await _ctl(c).unlock(accountId: okello.id, pin: '630174');
    await _ctl(c).syncIdle();
    expect(await main.savers('Patient/by-okello'), {'1': okello.personId});
    expect(_ctl(c).syncStatus!.value.toSend, isEmpty);
    expect(_ctl(c).syncStatus!.value.problem, isNull);
  });

  test('a save the main server will not take from the person: the sync '
      'says so, and never reads as synced, while the time it last heard '
      'from the main server still moves', () async {
    // fhirant holds back a version whose saver's role may not write it at
    // the main server (its 403), and that run completes (fhirant #193):
    // the refusal is listed, and "Last synced" is when the phone last
    // heard from the main server (Grey 2026-12-19).
    final rig = await SessionRig.create();
    final c = await _phone(rig);
    final achieng = _in(c).account;
    await _join(c, main);
    await main.approve(achieng.personId, role: 'readonly');
    await _in(c).store.create(_patient('p1'));
    await _ctl(c).syncIdle();
    expect(await _above(main, 'p1'), isNull);
    final status = _ctl(c).syncStatus!.value;
    expect(
      status.problem,
      allOf(contains('did not go through'), contains('Patient/p1')),
    );
    expect(status.synced, isFalse);
    expect([for (final w in status.toSend) w.key], contains('Patient/p1'));
    // Her own account's record is refused too (readonly).
    expect([for (final r in status.refused) r.key], contains('Patient/p1'));
    final first = status.lastReached;
    expect(first, isNotNull);
    // fhirant keeps whole seconds: the next sync is in a later one.
    await Future<void>.delayed(const Duration(milliseconds: 1100));
    await _ctl(c).syncNow();
    await _ctl(c).syncIdle();
    final again = _ctl(c).syncStatus!.value;
    expect(again.lastReached!.isAfter(first!), isTrue);
    expect(again.synced, isFalse);
    expect([for (final r in again.refused) r.key], contains('Patient/p1'));
  });

  test('a phone saving often signs nobody in again for each sync', () async {
    // The main server lets an address sign in 10 times a minute (fhirant
    // authMaxRequests), and a sync runs after each save.
    final rig = await SessionRig.create();
    final c = await _phone(rig);
    final achieng = _in(c).account;
    await _join(c, main);
    await main.approve(achieng.personId);
    for (var i = 0; i < 12; i++) {
      await _in(c).store.create(_patient('p$i'));
      await _ctl(c).syncIdle();
      expect(_ctl(c).syncStatus!.value.problem, isNull, reason: 'save $i');
    }
    expect(await _above(main, 'p11'), isNotNull);
  });

  test('with no main server joined, a save stays on the phone and nothing '
      'fails', () async {
    final rig = await SessionRig.create();
    final c = await _phone(rig);
    await _in(c).store.create(_patient('p1'));
    await _ctl(c).syncIdle();
    final status = _ctl(c).syncStatus!.value;
    expect(status.mainServer, isNull);
    expect(status.problem, isNull);
    expect(status.running, isFalse);
  });

  test('a main server that cannot be reached: the sync says so, and saving '
      'goes on', () async {
    final rig = await SessionRig.create();
    final c = await _phone(rig);
    final achieng = _in(c).account;
    await _join(c, main);
    await main.approve(achieng.personId);
    final triedBefore = _ctl(c).syncStatus!.value.lastTried!;
    await main.stop();
    // The store keeps whole seconds.
    await Future<void>.delayed(const Duration(milliseconds: 1100));
    await _in(c).store.create(_patient('p1'));
    await _ctl(c).syncIdle();
    final status = _ctl(c).syncStatus!.value;
    expect(status.problem, isNotNull);
    expect(status.lastReached, isNull);
    expect(status.lastTried!.isAfter(triedBefore), isTrue);
    expect(
      await _in(c).store.read(resourceType: 'Patient', id: 'p1'),
      isNotNull,
    );
  });

  test('the lock calls off a sync under way and closes the store at once; '
      'the next sign-in sends what it had not, once', () async {
    final rig = await SessionRig.create();
    final c = await _phone(rig);
    final achieng = _in(c).account;
    var holding = false;
    final road = await SlowRoad.start(
      main,
      const Duration(seconds: 30),
      holding: () => holding,
    );
    addTearDown(road.stop);
    // The phone reaches the main server only by the road, so the main
    // server's own address, which a sign-in is addressed to, is the road's.
    main.server.baseUrl = road.base;
    await _join(c, main, address: road.base);
    await main.approve(achieng.personId);

    holding = true;
    final held = road.nextHold();
    await _in(c).store.create(_patient('p1'));
    await held;
    final status = _ctl(c).syncStatus!;
    final watch = Stopwatch()..start();
    await _ctl(c).lock().timeout(
      const Duration(seconds: 10),
      onTimeout: () => fail('the lock waited for the held answer'),
    );
    expect(watch.elapsed, lessThan(const Duration(seconds: 10)));
    expect(DeviceStore.openNow, 0);
    // The sync had ended, and kept why, before the store closed.
    expect(status.value.running, isFalse);
    expect(status.value.problem, startsWith('Stopped when the phone locked'));
    expect(await _above(main, 'p1'), isNull);

    holding = false;
    await _ctl(c).unlock(accountId: achieng.id, pin: goodPin);
    await _ctl(c).syncIdle();
    expect(await main.savers('Patient/p1'), {'1': achieng.personId});
  });

  test(
    'a lock while the sync is still connecting closes the store only '
    'once the connection gives up',
    () async {
      // package:http can call a request off only once its connection is open
      // (io_client.dart); opening one, TLS handshake included, has fhirant's
      // 20 s limit (AuditForwarder.pinnedClient), measured 2026-12-17 on a
      // server that never answers the handshake.
      final rig = await SessionRig.create();
      final c = await _phone(rig);
      final achieng = _in(c).account;
      var swallowing = false;
      final road = await SlowRoad.start(
        main,
        Duration.zero,
        swallowing: () => swallowing,
      );
      addTearDown(road.stop);
      main.server.baseUrl = road.base;
      await _join(c, main, address: road.base);
      await main.approve(achieng.personId);

      swallowing = true;
      await _in(c).store.create(_patient('p1'));
      final status = _ctl(c).syncStatus!;
      await eventually(() => status.value.running);
      final watch = Stopwatch()..start();
      await _ctl(c).lock().timeout(const Duration(seconds: 40));
      expect(watch.elapsed, lessThan(const Duration(seconds: 25)));
      expect(DeviceStore.openNow, 0);
      expect(status.value.running, isFalse);
      expect(status.value.problem, startsWith('Stopped when the phone locked'));
      expect(await _above(main, 'p1'), isNull);
    },
  );

  test('a main server that stops answering: the request is called off, '
      'and the sync says why', () async {
    final rig = await SessionRig.create()
      ..syncStall = const Duration(seconds: 2);
    final c = await _phone(rig);
    final achieng = _in(c).account;
    var holding = false;
    final road = await SlowRoad.start(
      main,
      const Duration(seconds: 30),
      holding: () => holding,
    );
    addTearDown(road.stop);
    // The phone reaches the main server only by the road, so the main
    // server's own address, which a sign-in is addressed to, is the road's.
    main.server.baseUrl = road.base;
    await _join(c, main, address: road.base);
    await main.approve(achieng.personId);

    holding = true;
    final watch = Stopwatch()..start();
    await _in(c).store.create(_patient('p1'));
    await _ctl(c).syncIdle().timeout(const Duration(seconds: 15));
    expect(watch.elapsed, lessThan(const Duration(seconds: 15)));
    expect(
      _ctl(c).syncStatus!.value.problem,
      contains('The main server stopped answering (nothing for 2 s)'),
    );
    expect(await _above(main, 'p1'), isNull);
  });
}
