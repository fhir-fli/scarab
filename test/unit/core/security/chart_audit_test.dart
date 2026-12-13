import 'dart:convert';

import 'package:fhir_r4/fhir_r4.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scarab/core/security/chart_audit.dart';
import 'package:scarab/core/security/session.dart';
import 'package:scarab/shared/providers/patient_list_providers.dart';

import '../../../helpers/helpers.dart';

// The log of who looked (ACCESS-ROLES.md, "The log of who looked"): every
// chart page shown and every search, written to the store by the session.
// The codes and their sources are in ChartAudit's class comment (DICOM
// PS3.15 A.5.3.14 and the R4B audit-event-type value set, both read
// 2026-12-10).

SessionController _ctl(ProviderContainer c) => c.read(sessionProvider.notifier);

SessionUnlocked _unlocked(ProviderContainer c) =>
    c.read(sessionProvider) as SessionUnlocked;

Future<ProviderContainer> _signedIn(SessionRig rig) async {
  final c = rig.container();
  await _ctl(c).start();
  await _ctl(c)
      .createFirstAccount(work: clinicianWork, name: 'Achieng', pin: goodPin);
  return c;
}

/// Every AuditEvent in the open store, in the order stored.
Future<List<AuditEvent>> _all(ProviderContainer c) async =>
    (await _unlocked(c).store.search(resourceType: 'AuditEvent'))
        .cast<AuditEvent>()
        .toList()
      ..sort(
        (a, b) => a.meta!.lastUpdated!.valueDateTime!.compareTo(
          b.meta!.lastUpdated!.valueDateTime!,
        ),
      );

/// Every AuditEvent of [type] (a DICOM code), in the order stored.
Future<List<AuditEvent>> _entries(ProviderContainer c, String type) async => [
  for (final e in await _all(c))
    if (e.type.code?.valueString == type) e,
];

String? _detail(AuditEvent e, String type) => e.entity!.first.detail
    ?.where((d) => d.type.valueString == type)
    .map((d) => (d.valueX as FhirString).valueString)
    .firstOrNull;

/// (page, opened or closed) for each chart entry, in order.
Future<List<(String?, String?)>> _views(ProviderContainer c) async => [
  for (final e in await _entries(c, '110110'))
    (
      _detail(e, ChartAudit.pageDetailType),
      _detail(e, ChartAudit.viewDetailType),
    ),
];

const _patient = ChartPatient(id: 'p1', name: 'Ramírez, Jefferson');

void main() {
  test('a page shown writes one Patient Record read naming who, whom, '
      'which page, which phone and why', () async {
    final rig = await SessionRig.create();
    final c = await _signedIn(rig);
    _ctl(c).pageShown(_patient, 'overview');
    await _ctl(c).logged;

    final e = (await _entries(c, '110110')).single;
    final me = _unlocked(c).account;
    expect(
      e.type.system?.valueString,
      'http://dicom.nema.org/resources/ontology/DCM',
    );
    expect(e.action, AuditEventAction.r);
    expect(e.outcome?.valueString, '0');
    expect(e.period?.start?.valueDateTime, rig.clock.now);
    expect(e.period?.end, isNull);

    expect(e.agent, hasLength(2));
    final agent = e.agent.first;
    expect(
      agent.who?.reference?.valueString,
      'Practitioner/${me.practitionerId}',
    );
    expect(agent.who?.identifier?.value?.valueString, contains(me.personId));
    expect(agent.requestor.valueBoolean, isTrue);
    expect(
      agent.purposeOfUse?.single.coding?.single.code?.valueString,
      'TREAT',
    );

    expect(e.source.observer.identifier?.value?.valueString, isNotEmpty);
    // The process too (DICOM A.5.3.14: "both the person and the process").
    final app = e.agent[1];
    expect(app.type?.coding?.single.code?.valueString, '110150');
    expect(app.requestor.valueBoolean, isFalse);
    expect(
      app.who?.identifier?.value?.valueString,
      e.source.observer.identifier?.value?.valueString,
    );

    final patient = e.entity!.single;
    expect(patient.what?.reference?.valueString, 'Patient/p1');
    expect(patient.type?.code?.valueString, '1');
    expect(patient.role?.code?.valueString, '1');
    expect(patient.name?.valueString, 'Ramírez, Jefferson');
    expect(_detail(e, ChartAudit.pageDetailType), 'overview');
    expect(_detail(e, ChartAudit.viewDetailType), ChartAudit.opened);
    expect(_detail(e, 'authentication-method'), 'pin+device-screen-lock');
  });

  test('moving to another page closes the first, with how long it was open; '
      'the same page again writes nothing', () async {
    final rig = await SessionRig.create();
    final c = await _signedIn(rig);
    _ctl(c).pageShown(_patient, 'overview');
    rig.clock.advance(const Duration(seconds: 40));
    _ctl(c)
      ..pageShown(_patient, 'overview')
      ..pageShown(_patient, 'meds');
    await _ctl(c).logged;

    expect(await _views(c), [
      ('overview', 'opened'),
      ('overview', 'closed'),
      ('meds', 'opened'),
    ]);
    final closed = (await _entries(c, '110110'))[1];
    expect(
      closed.period!.end!.valueDateTime!.difference(
        closed.period!.start!.valueDateTime!,
      ),
      const Duration(seconds: 40),
    );
  });

  test('another patient is a new opening', () async {
    final rig = await SessionRig.create();
    final c = await _signedIn(rig);
    _ctl(c)
      ..pageShown(_patient, 'overview')
      ..pageShown(const ChartPatient(id: 'p2'), 'overview');
    await _ctl(c).logged;
    final whom = [
      for (final e in await _entries(c, '110110'))
        e.entity!.single.what?.reference?.valueString,
    ];
    expect(whom, ['Patient/p1', 'Patient/p1', 'Patient/p2']);
  });

  test('leaving the chart closes its page, once', () async {
    final rig = await SessionRig.create();
    final c = await _signedIn(rig);
    _ctl(c)
      ..pageShown(_patient, 'notes')
      ..chartClosed('p1')
      ..chartClosed('p1');
    await _ctl(c).logged;
    expect(await _views(c), [('notes', 'opened'), ('notes', 'closed')]);
  });

  test(
    "an old chart leaving late does not close another patient's page",
    () async {
      final rig = await SessionRig.create();
      final c = await _signedIn(rig);
      _ctl(c)
        ..pageShown(_patient, 'notes')
        ..pageShown(const ChartPatient(id: 'p2'), 'overview')
        ..chartClosed('p1');
      await _ctl(c).logged;
      expect(await _views(c), [
        ('notes', 'opened'),
        ('notes', 'closed'),
        ('overview', 'opened'),
      ]);
    },
  );

  test('a page opened while the app is locking is not logged after the '
      'Logout', () async {
    final rig = await SessionRig.create();
    final c = await _signedIn(rig);
    final id = _unlocked(c).account.id;
    _ctl(c).pageShown(_patient, 'orders');
    final locking = _ctl(c).lock();
    _ctl(c)
      ..pageShown(_patient, 'meds')
      ..searched('Patient', {
        'name': ['ok'],
      });
    await locking;
    await _ctl(c).unlock(accountId: id, pin: goodPin);
    expect(await _views(c), [('orders', 'opened'), ('orders', 'closed')]);
    expect(await _entries(c, '110112'), isEmpty);
  });

  test("one person's search is gone when the next signs in", () async {
    final rig = await SessionRig.create();
    final c = await _signedIn(rig);
    final id = _unlocked(c).account.id;
    c.read(patientSearchQueryProvider.notifier).update('ok');
    await _ctl(c).lock();
    expect(c.read(patientSearchQueryProvider), '');
    await _ctl(c).unlock(accountId: id, pin: goodPin);
    expect(c.read(patientSearchQueryProvider), '');
  });

  test('locking with a chart open closes its page before the Logout', () async {
    final rig = await SessionRig.create();
    final c = await _signedIn(rig);
    final id = _unlocked(c).account.id;
    _ctl(c).pageShown(_patient, 'orders');
    await _ctl(c).lock();
    await _ctl(c).unlock(accountId: id, pin: goodPin);

    final order = [
      for (final e in await _all(c))
        if (e.type.code?.valueString == '110110')
          _detail(e, ChartAudit.viewDetailType)
        else if (e.subtype?.any((s) => s.code?.valueString == '110123') ??
            false)
          'logout',
    ];
    expect(order, ['opened', 'closed', 'logout']);
  });

  test('a search is logged by what was searched for, with no names it '
      'found', () async {
    final rig = await SessionRig.create();
    final c = await _signedIn(rig);
    _ctl(c).searched('Patient', {
      'name': ['ok'],
    });
    await _ctl(c).logged;

    final e = (await _entries(c, '110112')).single;
    expect(e.action, AuditEventAction.e);
    // DICOM A.5.3.10: the process issuing the query, the one answering
    // it, and the person who asked.
    expect(
      [for (final a in e.agent) a.type?.coding?.single.code?.valueString],
      ['110153', '110152', 'humanuser'],
    );
    expect(
      [for (final a in e.agent) a.requestor.valueBoolean],
      [false, false, true],
    );
    final entity = e.entity!.single;
    expect(entity.type?.code?.valueString, '2');
    expect(entity.role?.code?.valueString, '3');
    expect(entity.name, isNull);
    expect(entity.what, isNull);
    expect(
      utf8.decode(base64.decode(entity.query!.valueString!)),
      'Patient?name=ok',
    );
    expect(e.agent.last.who?.reference?.valueString, isNotNull);
  });

  test('a search with characters that need escaping is written as a FHIR '
      'query would be', () {
    expect(
      ChartAudit.queryText('Patient', {
        'name': ['Ramírez & co'],
        'birthdate': ['ge1990', 'le2000'],
      }),
      'Patient?name=Ram%C3%ADrez+%26+co&birthdate=ge1990&birthdate=le2000',
    );
    expect(ChartAudit.queryText('Patient', {}), 'Patient');
  });

  test('nothing is written while nobody is signed in', () async {
    final rig = await SessionRig.create();
    final c = await _signedIn(rig);
    final id = _unlocked(c).account.id;
    await _ctl(c).lock();
    _ctl(c)
      ..pageShown(_patient, 'overview')
      ..searched('Patient', {
        'name': ['ok'],
      })
      ..chartClosed('p1');
    await _ctl(c).unlock(accountId: id, pin: goodPin);
    expect(await _entries(c, '110110'), isEmpty);
    expect(await _entries(c, '110112'), isEmpty);
  });

  test(
    'a fingerprint sign-in is named in what that person looked at',
    () async {
      final rig = await SessionRig.create();
      final c = await _signedIn(rig);
      final me = _unlocked(c).account;
      await _ctl(c).enableBiometric();
      await _ctl(c).lock();
      await _ctl(c).unlockWithBiometric(accountId: me.id);
      _ctl(c).pageShown(_patient, 'overview');
      await _ctl(c).logged;
      expect(
        _detail((await _entries(c, '110110')).single, 'authentication-method'),
        'biometric',
      );
    },
  );

  test('a log entry cannot be changed or deleted', () async {
    final rig = await SessionRig.create();
    final c = await _signedIn(rig);
    _ctl(c).pageShown(_patient, 'overview');
    await _ctl(c).logged;
    final e = (await _entries(c, '110110')).single;
    final store = _unlocked(c).store;
    expect(() => store.update(e), throwsStateError);
    expect(
      () => store.delete(resourceType: 'AuditEvent', id: e.id!.valueString!),
      throwsStateError,
    );
  });
}
