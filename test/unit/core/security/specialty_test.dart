// A person's optional specialty (Grey 2026-12-18, via Tremulator: staff
// rows show "occupation · specialty"; Grey 2026-12-21: SNOMED CT medical
// specialties, Spanish names from SNOMED's Spanish edition, English for
// every other language). Kept on the account for its log entries and on
// the person's PractitionerRole (R4B PractitionerRole.specialty).

import 'dart:convert';
import 'dart:io';

import 'package:fhir_r4/fhir_r4.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scarab/core/fhir/fhir_store.dart';
import 'package:scarab/core/fhir/specialties.dart';
import 'package:scarab/core/fhir/specialty.dart';
import 'package:scarab/core/security/account_registry.dart';
import 'package:scarab/core/security/roles.dart';
import 'package:scarab/core/security/session.dart';
import 'package:scarab/core/security/sign_in_audit.dart';

import '../../../helpers/helpers.dart';

SessionController _ctl(ProviderContainer c) => c.read(sessionProvider.notifier);

DeviceStore _store(ProviderContainer c) =>
    (c.read(sessionProvider) as SessionUnlocked).deviceStore;

Future<ProviderContainer> _withFirstAccount(SessionRig rig) async {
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

final Specialty _cardiology = Specialty.byCode('394579002')!;
final Specialty _paediatrics = Specialty.byCode('394537008')!;

const _nurse = Occupation.isco('2221', 'Nursing Professionals');

Work _nurseIn(Specialty? s) =>
    Work(roles: const {ScarabRole.clinician}, occupation: _nurse, specialty: s);

Future<List<PractitionerRole>> _roles(ProviderContainer c) async =>
    (await _store(c).search(resourceType: 'PractitionerRole'))
        .cast<PractitionerRole>()
        .toList();

Future<PractitionerRole> _roleOf(ProviderContainer c, DeviceAccount a) async =>
    (await _roles(c)).singleWhere(
      (r) =>
          r.practitioner?.reference?.valueString ==
          'Practitioner/${a.practitionerId}',
    );

List<(String?, String?, String?)> _codings(List<CodeableConcept>? cs) => [
  for (final c in cs ?? const <CodeableConcept>[])
    for (final x in c.coding ?? const <Coding>[])
      (x.system?.valueString, x.code?.valueString, x.display?.valueString),
];

Future<List<AuditEvent>> _events(ProviderContainer c) async =>
    (await _store(c).search(resourceType: 'AuditEvent'))
        .cast<AuditEvent>()
        .toList()
      ..sort((a, b) {
        final t = a.recorded.valueDateTime!.compareTo(
          b.recorded.valueDateTime!,
        );
        if (t != 0) return t;
        return a.meta!.lastUpdated!.valueDateTime!.compareTo(
          b.meta!.lastUpdated!.valueDateTime!,
        );
      });

String? _detail(AuditEvent e, String type) => e.entity?.single.detail
    ?.where((d) => d.type.valueString == type)
    .map((d) => (d.valueX as FhirString).valueString)
    .singleOrNull;

void main() {
  group('the list', () {
    test('is the whole SNOMED CT "Medical specialty" branch: 267 codes, '
        'each once, the root among them', () {
      // tx.fhir.org $expand of isa/394733009, SNOMED International
      // 20260701 (tool/specialties/expansion.json): total 267.
      final expansion = jsonDecode(
        File('tool/specialties/expansion.json').readAsStringSync(),
      ) as Map<String, dynamic>;
      final total = (expansion['expansion'] as Map<String, dynamic>)['total'];
      expect(specialties, hasLength(total));
      expect({for (final s in specialties) s.code}, hasLength(267));
      expect(Specialty.byCode('394733009')?.english, 'Medical specialty');
      // HL7's own PractitionerRole example's specialty is in it.
      expect(
        Specialty.byCode('408443003')?.english,
        'General medical practice',
      );
      expect(Specialty.byCode('22298006'), isNull); // A disorder, not here.
    });

    test('Spanish from the Spanish edition where it has the code, first '
        'letter capitalised for the screen; English otherwise and in every '
        'other language', () {
      expect(specialties.where((s) => s.es != null), hasLength(262));
      expect(_cardiology.es, 'cardiología');
      expect(_cardiology.nameFor('es'), 'Cardiología');
      for (final lang in ['en', 'fr', 'pt', 'it', 'ht', 'ar']) {
        expect(_cardiology.nameFor(lang), 'Cardiology', reason: lang);
      }
      // Newer than the Spanish edition used (2025-05-10): English.
      final newer = Specialty.byCode('1365982005')!;
      expect(newer.es, isNull);
      expect(newer.nameFor('es'), 'Acute pain management specialty');
    });

    test(
      'a code not in the list, read back from a record, keeps its words',
      () {
        final s = Specialty.fromJson(const {
          'code': '1',
          'display': 'Something',
        });
        expect((s.code, s.english, s.es), ('1', 'Something', null));
        expect(Specialty.fromJson(_cardiology.toJson()).es, 'cardiología');
      },
    );
  });

  group('on the account and the PractitionerRole', () {
    test('a person added with a specialty: on their account, and their '
        'PractitionerRole names them, their ISCO-08 occupation and the '
        'SNOMED CT specialty', () async {
      final rig = await SessionRig.create();
      final c = await _withFirstAccount(rig);
      final okello = await _ctl(c).addAccount(
        confirmPin: goodPin,
        work: _nurseIn(_cardiology),
        name: 'Okello',
        pin: otherPin,
      );
      final stored = (await rig.registry.read()).firstWhere(
        (a) => a.id == okello.id,
      );
      expect(stored.specialty, _cardiology);
      final role = await _roleOf(c, okello);
      expect(role.active?.valueBoolean, isTrue);
      expect(_codings(role.code), [
        (Occupation.system, '2221', 'Nursing Professionals'),
      ]);
      expect(_codings(role.specialty), [
        ('http://snomed.info/sct', '394579002', 'Cardiology'),
      ]);
    });

    test('a person with no specialty: a PractitionerRole with no '
        'specialty, and no specialty on the account', () async {
      final rig = await SessionRig.create();
      final c = await _withFirstAccount(rig);
      final me = (c.read(sessionProvider) as SessionUnlocked).account;
      expect(me.specialty, isNull);
      final role = await _roleOf(c, me);
      expect(role.specialty, isNull);
      expect(_codings(role.code), [
        (Occupation.system, '2211', 'Generalist Medical Practitioners'),
      ]);
      expect(me.toJson().containsKey('specialty'), isFalse);
    });

    test(
      'an occupation in their own words is text on the role, no code',
      () async {
        final rig = await SessionRig.create();
        final c = await _withFirstAccount(rig);
        final okello = await _ctl(c).addAccount(
          confirmPin: goodPin,
          work: _nurseIn(null),
          name: 'Okello',
          pin: otherPin,
        );
        await _ctl(c).setOccupation(
          okello.id,
          const Occupation.other('Interpreter'),
        );
        final role = await _roleOf(c, okello);
        expect(role.code!.single.coding, isNull);
        expect(role.code!.single.text?.valueString, 'Interpreter');
      },
    );

    test('has only elements HL7 published PractitionerRole example also '
        'has, in the same shapes', () async {
      // FHIR R4B (4.3.0) examples-json.zip (fhir_generator/fhir_r4), practitionerrole-example.json.
      final example = jsonDecode(
        File(
          'test/fixtures/practitionerrole-example.json',
        ).readAsStringSync(),
      ) as Map<String, dynamic>;
      final rig = await SessionRig.create();
      final c = await _withFirstAccount(rig);
      final okello = await _ctl(c).addAccount(
        confirmPin: goodPin,
        work: _nurseIn(_cardiology),
        name: 'Okello',
        pin: otherPin,
      );
      final ours = (await _roleOf(c, okello)).toJson();
      for (final key in ours.keys) {
        expect(example.containsKey(key), isTrue, reason: key);
      }
      Set<String> keysOf(Object? v) => switch (v) {
        final Map<String, dynamic> m => m.keys.toSet(),
        final List<dynamic> l when l.isNotEmpty => keysOf(l.first),
        _ => {},
      };
      for (final key in ['practitioner', 'code', 'specialty']) {
        expect(
          keysOf(example[key]),
          containsAll(keysOf(ours[key])),
          reason: key,
        );
      }
      Set<String> codingKeys(Object? v) => keysOf(
        ((v! as List<dynamic>).first as Map<String, dynamic>)['coding'],
      );
      expect(
        codingKeys(ours['specialty']),
        codingKeys(example['specialty']),
      );
      // What the example has that a phone does not know: where they work,
      // when, how to reach them, the organization and the services.
      expect(
        example.keys.toSet().difference(ours.keys.toSet()),
        {
          'text',
          'identifier',
          'period',
          'organization',
          'location',
          'healthcareService',
          'telecom',
          'availableTime',
          'notAvailable',
          'availabilityExceptions',
          'endpoint',
        },
      );
    });
  });

  group('changing it', () {
    test('a new specialty: the account, the one PractitionerRole and a log '
        'entry naming it; taking it away writes "none"', () async {
      final rig = await SessionRig.create();
      final c = await _withFirstAccount(rig);
      final okello = await _ctl(c).addAccount(
        confirmPin: goodPin,
        work: _nurseIn(_cardiology),
        name: 'Okello',
        pin: otherPin,
      );
      final roleId = (await _roleOf(c, okello)).id;

      await _ctl(c).setSpecialty(okello.id, _paediatrics);
      var e = (await _events(c)).last;
      expect(_detail(e, SignInAudit.changeDetailType), 'specialtyChanged');
      expect(
        _detail(e, SignInAudit.specialtyDetailType),
        '394537008 ${_paediatrics.english}',
      );
      var role = await _roleOf(c, okello);
      expect(role.id, roleId);
      expect(_codings(role.specialty).single.$2, '394537008');
      expect(
        (await rig.registry.read())
            .firstWhere((a) => a.id == okello.id)
            .specialty,
        _paediatrics,
      );

      await _ctl(c).setSpecialty(okello.id, null);
      e = (await _events(c)).last;
      expect(_detail(e, SignInAudit.specialtyDetailType), 'none');
      role = await _roleOf(c, okello);
      expect(role.specialty, isNull);
      expect(_codings(role.code).single.$2, '2221');
      expect(
        (await rig.registry.read())
            .firstWhere((a) => a.id == okello.id)
            .specialty,
        isNull,
      );
      expect(await _roles(c), hasLength(2));
    });

    test('the same specialty again: no log entry and no new version of the '
        'role', () async {
      final rig = await SessionRig.create();
      final c = await _withFirstAccount(rig);
      final okello = await _ctl(c).addAccount(
        confirmPin: goodPin,
        work: _nurseIn(_cardiology),
        name: 'Okello',
        pin: otherPin,
      );
      final events = (await _events(c)).length;
      final version = (await _roleOf(c, okello)).meta?.versionId?.valueString;
      await _ctl(c).setSpecialty(okello.id, Specialty.byCode('394579002'));
      expect((await _events(c)).length, events);
      expect(
        (await _roleOf(c, okello)).meta?.versionId?.valueString,
        version,
      );
    });

    test('a new occupation changes the role and keeps the specialty', () async {
      final rig = await SessionRig.create();
      final c = await _withFirstAccount(rig);
      final okello = await _ctl(c).addAccount(
        confirmPin: goodPin,
        work: _nurseIn(_cardiology),
        name: 'Okello',
        pin: otherPin,
      );
      await _ctl(c).setOccupation(
        okello.id,
        const Occupation.isco('2212', 'Specialist Medical Practitioners'),
      );
      final role = await _roleOf(c, okello);
      expect(_codings(role.code).single.$2, '2212');
      expect(_codings(role.specialty).single.$2, '394579002');
    });

    test('someone who cannot add people cannot change it', () async {
      final rig = await SessionRig.create();
      final c = await _withFirstAccount(rig);
      final achieng = (c.read(sessionProvider) as SessionUnlocked).account;
      final okello = await _ctl(c).addAccount(
        confirmPin: goodPin,
        work: _nurseIn(null),
        name: 'Okello',
        pin: otherPin,
      );
      await _ctl(c).lock();
      await _ctl(c).unlock(accountId: okello.id, pin: otherPin);
      expect(
        () => _ctl(c).setSpecialty(achieng.id, _cardiology),
        throwsStateError,
      );
      expect(
        (await rig.registry.read())
            .firstWhere((a) => a.id == achieng.id)
            .specialty,
        isNull,
      );
    });

    test('the account keeps it across reading back', () {
      final a = DeviceAccount(
        id: 'a',
        name: 'Okello',
        practitionerId: 'p',
        personId: 'x',
        salt: const [1],
        kdf: fastKdf,
        roles: const {ScarabRole.clinician},
        occupation: _nurse,
        specialty: _cardiology,
      );
      final back = DeviceAccount.fromJson(
        jsonDecode(jsonEncode(a.toJson())) as Map<String, dynamic>,
      );
      expect(back.specialty, _cardiology);
      expect(back.copyWith(specialty: () => null).specialty, isNull);
      expect(back.copyWith(failures: 1).specialty, _cardiology);
    });
  });

  group('every way a person is added, and a lock part-way', () {
    test('the first person, setting the phone up, with a specialty: on '
        'the account, the role, and the log entry for their adding', () async {
      final rig = await SessionRig.create();
      final c = rig.container();
      await _ctl(c).start();
      await _ctl(c).createFirstAccount(
        work: _nurseIn(_cardiology),
        name: 'Achieng',
        pin: goodPin,
      );
      await _ctl(c).recoveryCodeRecorded();
      final me = (c.read(sessionProvider) as SessionUnlocked).account;
      expect(me.specialty, _cardiology);
      expect(_codings((await _roleOf(c, me)).specialty).single.$2, '394579002');
    });

    test('someone added by another: the log entry for their adding names '
        'the specialty; with none it names none', () async {
      final rig = await SessionRig.create();
      final c = await _withFirstAccount(rig);
      await _ctl(c).addAccount(
        confirmPin: goodPin,
        work: _nurseIn(_cardiology),
        name: 'Okello',
        pin: otherPin,
      );
      final added = (await _events(c)).lastWhere(
        (e) => _detail(e, SignInAudit.changeDetailType) == 'added',
      );
      expect(
        _detail(added, SignInAudit.specialtyDetailType),
        '394579002 Cardiology',
      );
      await _ctl(c).addAccount(
        confirmPin: goodPin,
        work: _nurseIn(null),
        name: 'Akello',
        pin: '630174',
      );
      final plain = (await _events(c)).lastWhere(
        (e) => _detail(e, SignInAudit.changeDetailType) == 'added',
      );
      expect(_detail(plain, SignInAudit.specialtyDetailType), isNull);
    });

    test('someone added in a recovery session keeps their specialty', () async {
      final rig = await SessionRig.create();
      final c = rig.container();
      await _ctl(c).start();
      await _ctl(c).createFirstAccount(
        work: clinicianWork,
        name: 'Achieng',
        pin: goodPin,
      );
      final code = (c.read(sessionProvider) as SessionUnlocked).recoveryCode!;
      await _ctl(c).recoveryCodeRecorded();
      await _ctl(c).lock();
      await _ctl(c).recover(code);
      await _ctl(c).recoveryCodeRecorded();
      await _ctl(c).recoveryAddAccount(
        work: _nurseIn(_cardiology),
        name: 'Okello',
        pin: otherPin,
      );
      final okello = (await rig.registry.read()).firstWhere(
        (a) => a.name == 'Okello',
      );
      expect(okello.specialty, _cardiology);
      await _ctl(c).lock();
      await _ctl(c).unlock(accountId: okello.id, pin: otherPin);
      expect(
        _codings((await _roleOf(c, okello)).specialty).single.$2,
        '394579002',
      );
    });

    test('a specialty changed as the phone locks is kept, on the role too, '
        'and logged', () async {
      final rig = await SessionRig.create();
      final c = await _withFirstAccount(rig);
      final achieng = (c.read(sessionProvider) as SessionUnlocked).account;
      final okello = await _ctl(c).addAccount(
        confirmPin: goodPin,
        work: _nurseIn(null),
        name: 'Okello',
        pin: otherPin,
      );
      await Future.wait([
        _ctl(c).setSpecialty(okello.id, _cardiology),
        _ctl(c).lock(),
      ]);
      await _ctl(c).unlock(accountId: achieng.id, pin: goodPin);
      expect(
        (await rig.registry.read())
            .firstWhere((a) => a.id == okello.id)
            .specialty,
        _cardiology,
      );
      expect(
        _codings((await _roleOf(c, okello)).specialty).single.$2,
        '394579002',
      );
      expect(
        (await _events(c)).map(
          (e) => _detail(e, SignInAudit.changeDetailType),
        ),
        contains('specialtyChanged'),
      );
    });

    test('a role already there keeps what else it holds, and no second '
        'one is made', () async {
      final rig = await SessionRig.create();
      final c = await _withFirstAccount(rig);
      final okello = await _ctl(c).addAccount(
        confirmPin: goodPin,
        work: _nurseIn(null),
        name: 'Okello',
        pin: otherPin,
      );
      // As if it came from the main server with a phone number on it.
      final before = await _roleOf(c, okello);
      await _store(c).update(
        before.copyWith(
          telecom: [
            ContactPoint(
              system: ContactPointSystem.phone,
              value: FhirString('+509 0000 0000'),
            ),
          ],
        ),
      );
      await _ctl(c).setSpecialty(okello.id, _cardiology);
      final after = await _roleOf(c, okello);
      expect(after.id, before.id);
      expect(after.telecom?.single.value?.valueString, '+509 0000 0000');
      expect(_codings(after.specialty).single.$2, '394579002');
      expect(await _roles(c), hasLength(2));
    });
  });
}
