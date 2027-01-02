import 'package:fhir_r4/fhir_r4.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scarab/core/fhir/fhir_store.dart';
import 'package:scarab/core/security/person_id.dart';
import 'package:scarab/core/security/session.dart';
import 'package:scarab/core/security/sign_in_audit.dart';

import '../../../helpers/helpers.dart';

SessionController _ctl(ProviderContainer c) => c.read(sessionProvider.notifier);

SessionUnlocked _in(ProviderContainer c) =>
    c.read(sessionProvider) as SessionUnlocked;

DeviceStore _store(ProviderContainer c) => _in(c).deviceStore;

/// A phone with its first person signed in.
Future<ProviderContainer> _phone(
  SessionRig rig, {
  String name = 'Achieng',
  String? personId,
}) async {
  final c = rig.container();
  await _ctl(c).start();
  await _ctl(
    c,
  ).createFirstAccount(
    work: clinicianWork,
    name: name,
    pin: goodPin,
    personId: personId,
  );
  return c;
}

Future<Practitioner> _practitioner(ProviderContainer c, String id) async =>
    (await _store(c).read(resourceType: 'Practitioner', id: id))!
        as Practitioner;

Future<List<AuditEvent>> _events(ProviderContainer c) async =>
    (await _store(c).search(resourceType: 'AuditEvent')).cast<AuditEvent>();

const _known = 'urn:uuid:3f2a9c1e-5b7d-4e8f-9a0b-1c2d3e4f5a6b';

void main() {
  group('PersonId', () {
    test('makes a version 4 UUID as a lowercase URN, a new one each '
        'time', () {
      final a = PersonId.generate();
      final b = PersonId.generate();
      expect(
        a,
        matches(
          RegExp(
            '^urn:uuid:[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-'
            r'[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
          ),
        ),
      );
      expect(a, isNot(b));
    });

    test('reads a code scanned or typed in any of its written forms', () {
      expect(PersonId.parse(_known), _known);
      expect(PersonId.parse(_known.substring(9)), _known);
      expect(PersonId.parse('  ${_known.toUpperCase()} '), _known);
    });

    test('refuses what is not a UUID', () {
      expect(PersonId.parse(''), isNull);
      expect(PersonId.parse('urn:uuid:'), isNull);
      expect(PersonId.parse('Achieng'), isNull);
      expect(PersonId.parse(_known.substring(0, 30)), isNull);
      expect(PersonId.parse('urn:oid:1.2.3'), isNull);
    });

    test('refuses a UUID Scarab does not make', () {
      // Nil and Max UUIDs (RFC 9562 §5.9, §5.10).
      expect(PersonId.parse('00000000-0000-0000-0000-000000000000'), isNull);
      expect(PersonId.parse('ffffffff-ffff-ffff-ffff-ffffffffffff'), isNull);
      // Version 1, RFC 9562 Figure 4's example.
      expect(
        PersonId.parse('urn:uuid:f81d4fae-7dec-11d0-a765-00a0c91e6bf6'),
        isNull,
      );
      // Version 4 with a variant other than the RFC's (first digit c).
      expect(PersonId.parse('3f2a9c1e-5b7d-4e8f-ca0b-1c2d3e4f5a6b'), isNull);
      // What generate makes is always taken back.
      for (var i = 0; i < 200; i++) {
        final id = PersonId.generate();
        expect(PersonId.parse(id), id);
      }
    });

    test("gives the person's one Practitioner id: the UUID, a FHIR id", () {
      final id = PersonId.generate();
      final p = PersonId.practitionerId(id);
      expect('urn:uuid:$p', id);
      expect(RegExp(r'^[A-Za-z0-9\-\.]{1,64}$').hasMatch(p), isTrue);
    });

    test('is written as FHIR asks for a URI identifier', () {
      final i = PersonId.identifier(_known).toJson();
      expect(i, {'system': 'urn:ietf:rfc:3986', 'value': _known});
    });
  });

  group('one person, one id', () {
    test('a new person gets an id, on their account and their Practitioner '
        'record', () async {
      final rig = await SessionRig.create();
      final c = await _phone(rig);
      final me = _in(c).account;
      expect(PersonId.parse(me.personId), me.personId);
      final p = await _practitioner(c, me.practitionerId);
      expect(PersonId.find(p.identifier), me.personId);
    });

    test(
      'the same person on a second phone keeps the id from the first',
      () async {
        final phoneA = await SessionRig.create();
        final a = await _phone(phoneA);
        final id = _in(a).account.personId;

        final phoneB = await SessionRig.create();
        final b = await _phone(phoneB, personId: id.toUpperCase());
        final onB = _in(b).account;
        expect(onB.personId, id);
        final p = await _practitioner(b, onB.practitionerId);
        expect(PersonId.find(p.identifier), id);
        // One record for the person on both phones: the main server takes
        // one Practitioner per person id and refuses a second.
        expect(onB.practitionerId, _in(a).account.practitionerId);
      },
    );

    test(
      'someone who can add people adds a colleague who already signs in on '
      'another phone',
      () async {
        final rig = await SessionRig.create();
        final c = await _phone(rig);
        final added =
            await _ctl(
              c,
            ).addAccount(
              confirmPin: goodPin,
              work: clinicianWork,
              name: 'Okello',
              pin: otherPin,
              personId: _known,
            );
        expect(added.personId, _known);
        final p = await _practitioner(c, added.practitionerId);
        expect(PersonId.find(p.identifier), _known);
        expect(added.practitionerId, '3f2a9c1e-5b7d-4e8f-9a0b-1c2d3e4f5a6b');
      },
    );

    test('nobody gets a second account on the same phone', () async {
      final rig = await SessionRig.create();
      final c = await _phone(rig);
      final mine = _in(c).account.personId;
      await expectLater(
        () =>
            _ctl(
              c,
            ).addAccount(
              confirmPin: goodPin,
              work: clinicianWork,
              name: 'Achieng again',
              pin: otherPin,
              personId: mine,
            ),
        throwsA(
          isA<PersonAlreadyHere>().having((e) => e.name, 'name', 'Achieng'),
        ),
      );
      expect(await rig.registry.read(), hasLength(1));
    });

    test('a code that is not a person id adds nobody', () async {
      final rig = await SessionRig.create();
      final c = await _phone(rig);
      await expectLater(
        () =>
            _ctl(
              c,
            ).addAccount(
              confirmPin: goodPin,
              work: clinicianWork,
              name: 'Okello',
              pin: otherPin,
              personId: 'not a code',
            ),
        throwsArgumentError,
      );
      expect(await rig.registry.read(), hasLength(1));
    });

    test('a record for the person already on the phone is used, not '
        'copied', () async {
      final rig = await SessionRig.create();
      final c = await _phone(rig);
      // As if another phone's records had reached this one.
      final existing = await _store(c).create(
        Practitioner(
          id: FhirId(PersonId.practitionerId(_known)),
          identifier: [PersonId.identifier(_known)],
          name: [HumanName(text: FhirString('Okello'))],
        ),
      );
      final added =
          await _ctl(
            c,
          ).addAccount(
            confirmPin: goodPin,
            work: clinicianWork,
            name: 'Okello',
            pin: otherPin,
            personId: _known,
          );
      expect(added.practitionerId, existing.id!.valueString);
      final all = await _store(c).search(
        resourceType: 'Practitioner',
        parameters: {
          'identifier': [PersonId.token(_known)],
        },
      );
      expect(all, hasLength(1));
      expect(
        await _store(c).history(
          resourceType: 'Practitioner',
          id: added.practitionerId,
        ),
        hasLength(1),
        reason: 'it carried the person id already',
      );
    });

    test('a record carrying the code without urn:uuid: gets it as the main '
        'server reads it', () async {
      final rig = await SessionRig.create();
      final c = await _phone(rig);
      await _store(c).create(
        Practitioner(
          id: FhirId(PersonId.practitionerId(_known)),
          identifier: [PersonId.identifier(PersonId.practitionerId(_known))],
        ),
      );
      final added =
          await _ctl(
            c,
          ).addAccount(
            confirmPin: goodPin,
            work: clinicianWork,
            name: 'Okello',
            pin: otherPin,
            personId: _known,
          );
      final p = await _practitioner(c, added.practitionerId);
      expect(
        [for (final i in p.identifier!) i.value?.valueString],
        [PersonId.practitionerId(_known), _known],
      );
    });

    test('a record an administrator made at their id without it gets the '
        'person id, the rest kept', () async {
      final rig = await SessionRig.create();
      final c = await _phone(rig);
      final badge = Identifier(
        system: FhirUri('http://example.org/badge'),
        value: FhirString('77'),
      );
      await _store(c).create(
        Practitioner(
          id: FhirId(PersonId.practitionerId(_known)),
          identifier: [badge],
          name: [HumanName(text: FhirString('Okello, James'))],
        ),
      );
      final added =
          await _ctl(
            c,
          ).addAccount(
            confirmPin: goodPin,
            work: clinicianWork,
            name: 'Okello',
            pin: otherPin,
            personId: _known,
          );
      final p = await _practitioner(c, added.practitionerId);
      expect(added.practitionerId, PersonId.practitionerId(_known));
      expect(PersonId.find(p.identifier), _known);
      expect(p.identifier, hasLength(2));
      expect(p.identifier!.first.value?.valueString, '77');
      expect(p.name!.single.text?.valueString, 'Okello, James');
    });
  });

  group('the log names the person and the phone', () {
    test('every entry names the person by their id and the phone by its '
        'own', () async {
      final rig = await SessionRig.create();
      final c = await _phone(rig);
      final me = _in(c).account;
      await _ctl(c).addAccount(
        confirmPin: goodPin,
        work: clinicianWork,
        name: 'Okello',
        pin: otherPin,
      );
      final device = await rig.registry.deviceId();
      expect(PersonId.parse(device), device);

      final events = await _events(c);
      expect(events, isNotEmpty);
      for (final e in events) {
        final observer = e.source.observer;
        expect(observer.type?.valueString, 'Device');
        expect(observer.identifier?.value?.valueString, device);
        expect(
          observer.identifier?.system?.valueString,
          'urn:ietf:rfc:3986',
        );
      }
      final login = events.firstWhere(
        (e) => e.subtype?.any((s) => s.code?.valueString == '110122') ?? false,
      );
      final who = login.agent.single.who!;
      expect(who.reference?.valueString, 'Practitioner/${me.practitionerId}');
      expect(who.identifier?.value?.valueString, me.personId);
      expect(who.identifier?.system?.valueString, 'urn:ietf:rfc:3986');
    });

    test("the phone's id stays the same from one start to the next", () async {
      final rig = await SessionRig.create();
      final first = await rig.registry.deviceId();
      expect(await rig.registry.deviceId(), first);
      final c = await _phone(rig);
      await _ctl(c).lock();
      expect(await rig.registry.deviceId(), first);
    });

    test('two phones have two ids', () async {
      final a = await SessionRig.create();
      final b = await SessionRig.create();
      expect(await a.registry.deviceId(), isNot(await b.registry.deviceId()));
    });

    test("one search finds a person's entries under every record they "
        "have, and nobody else's", () async {
      final rig = await SessionRig.create();
      final c = await _phone(rig);
      final device = await rig.registry.deviceId();
      final at = DateTime.utc(2026, 12, 5, 8);
      // As a site server holds them: the same person under two phones'
      // records, and someone else.
      for (final (practitionerId, personId) in [
        ('on-phone-a', _known),
        ('on-phone-b', _known),
        ('someone-else', PersonId.generate()),
      ]) {
        await _store(c).create(
          SignInAudit.signIn(
            at: at,
            person: AuditPerson(
              practitionerId: practitionerId,
              personId: personId,
              name: 'x',
            ),
            deviceId: device,
            outcome: SignInOutcome.success,
          ),
        );
      }
      final found =
          (await _store(
                c,
              ).search(
                resourceType: 'AuditEvent',
                parameters: SignInAudit.byPerson(_known),
              ))
              .cast<AuditEvent>();
      expect(
        found.map((e) => e.agent.single.who!.reference!.valueString).toSet(),
        {'Practitioner/on-phone-a', 'Practitioner/on-phone-b'},
      );
    });
  });
}
