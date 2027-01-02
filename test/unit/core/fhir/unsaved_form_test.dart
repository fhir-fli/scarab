import 'dart:io';

import 'package:drift/native.dart';
import 'package:fhir_r4/fhir_r4.dart';
import 'package:fhirant_db/fhirant_db.dart' show FhirAntDb;
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scarab/core/fhir/fhir_store.dart';
import 'package:scarab/core/security/access.dart';
import 'package:scarab/core/security/roles.dart';
import 'package:scarab/core/security/session.dart';

import '../../../helpers/helpers.dart';

// What a person typed in a form and has not saved (FhirStore.saveUnsaved):
// kept on this phone through a lock, for them alone, and never a record.

const _otherPerson = 'urn:uuid:00000000-0000-4000-8000-000000000002';
const _type = 'AllergyIntolerance';

typedef _Kept = ({Map<String, dynamic> json, DateTime typedAt});

Future<void> _save(
  FhirStore s,
  String words, {
  String patient = 'p1',
  String kind = 'allergy',
}) => s.saveUnsaved(
  patientId: patient,
  kind: kind,
  resourceType: _type,
  json: {
    'substance': words,
    'signs': ['hives', 1],
  },
);

Future<_Kept?> _read(
  FhirStore s, {
  String patient = 'p1',
  String kind = 'allergy',
}) => s.readUnsaved(patientId: patient, kind: kind, resourceType: _type);

Future<Object?> _words(
  FhirStore s, {
  String patient = 'p1',
  String kind = 'allergy',
}) async => (await _read(s, patient: patient, kind: kind))?.json['substance'];

void main() {
  test('what was left is read back, whole, with when', () async {
    final s = await memoryStore();
    expect(await _read(s), isNull);
    final before = DateTime.now().toUtc();
    await _save(s, 'Penicillin "V" – pénicilline');
    final after = DateTime.now().toUtc();
    final kept = (await _read(s))!;
    expect(kept.json, {
      'substance': 'Penicillin "V" – pénicilline',
      'signs': ['hives', 1],
    });
    expect(kept.typedAt.isUtc, isTrue);
    expect(kept.typedAt.isBefore(before), isFalse);
    expect(kept.typedAt.isAfter(after), isFalse);
  });

  test('the newest takes the place of the last, and one row is '
      'kept', () async {
    final d = await memoryDevice();
    final s = await memoryStore(device: d);
    await _save(s, 'Pen');
    await _save(s, 'Penicillin');
    expect(await _words(s), 'Penicillin');
    await s.deleteUnsaved(patientId: 'p1', kind: 'allergy');
    expect(await _read(s), isNull);
    // Deleting nothing is no fault.
    await s.deleteUnsaved(patientId: 'p1', kind: 'allergy');
  });

  test('each person, patient and form has its own', () async {
    final d = await memoryDevice();
    final mine = await memoryStore(device: d);
    final theirs = await memoryStore(device: d, personId: _otherPerson);
    await _save(mine, 'mine');
    await _save(mine, 'other patient', patient: 'p2');
    await _save(mine, 'other form', kind: 'allergy-change');
    expect(await _read(theirs), isNull);
    await _save(theirs, 'theirs');
    await theirs.deleteUnsaved(patientId: 'p2', kind: 'allergy');
    expect(await _words(mine), 'mine');
    expect(await _words(mine, patient: 'p2'), 'other patient');
    expect(await _words(mine, kind: 'allergy-change'), 'other form');
    expect(await _words(theirs), 'theirs');
    await theirs.deleteUnsaved(patientId: 'p1', kind: 'allergy');
    expect(await _words(mine), 'mine');
  });

  test('calls land in the order they are made', () async {
    final s = await memoryStore();
    final calls = <Future<void>>[
      for (var i = 0; i < 20; i++) _save(s, '$i'),
    ];
    final last = _words(s);
    calls.add(s.deleteUnsaved(patientId: 'p1', kind: 'allergy'));
    final gone = _read(s);
    await Future.wait(calls);
    expect(await last, '19');
    expect(await gone, isNull);
  });

  test('a form that goes on changing its map changes nothing kept', () async {
    final s = await memoryStore();
    final json = <String, dynamic>{'substance': 'first'};
    final saving = s.saveUnsaved(
      patientId: 'p1',
      kind: 'allergy',
      resourceType: _type,
      json: json,
    );
    json['substance'] = 'second';
    await saving;
    expect(await _words(s), 'first');
  });

  test('one that cannot be kept fails, and the next is kept', () async {
    final s = await memoryStore();
    await expectLater(
      s.saveUnsaved(
        patientId: 'p1',
        kind: 'allergy',
        resourceType: _type,
        json: {'substance': Object()},
      ),
      throwsA(isA<Error>()),
    );
    await _save(s, 'kept');
    expect(await _words(s), 'kept');
  });

  test('a person who may not create the record is refused, and may still '
      'throw theirs away', () async {
    final d = await memoryDevice();
    await _save(await memoryStore(device: d), 'typed as a clinician');
    final refused = <AccessRefused>[];
    final clerk = await memoryStore(
      device: d,
      access: Access.of({ScarabRole.registration}),
      refusals: refused,
    );
    await expectLater(_save(clerk, 'x'), throwsA(isA<AccessRefused>()));
    await expectLater(_read(clerk), throwsA(isA<AccessRefused>()));
    expect(refused, hasLength(2));
    await clerk.deleteUnsaved(patientId: 'p1', kind: 'allergy');
    expect(await _read(await memoryStore(device: d)), isNull);
  });

  test('it is no record: not found, not told of, no sync asked '
      'for', () async {
    final d = await memoryDevice();
    var asked = 0;
    final s = FhirStore(
      device: d,
      personId: testPersonId,
      access: clinicianAccess,
      onRefused: (_) {},
      afterWrite: () => asked++,
    );
    final told = <Set<String>>[];
    final listening = s.changes.listen(told.add);
    await pumpEventQueue();
    await _save(s, 'Penicillin');
    await pumpEventQueue();
    expect(await s.search(resourceType: _type), isEmpty);
    expect(asked, 0);
    expect(told, isEmpty);
    // The same listener hears a record, so it was listening.
    await s.create(Patient(id: FhirId('p9')));
    await pumpEventQueue();
    expect(asked, 1);
    expect(told, [
      {'Patient'},
    ]);
    await listening.cancel();
  });

  test('when a sync ends, those of patients no longer on the phone '
      'go', () async {
    final d = await memoryDevice();
    final s = await memoryStore(
      device: d,
      seed: [
        Patient(id: FhirId('p1')),
        Patient(id: FhirId('p2')),
      ],
    );
    await _save(s, 'stays');
    await _save(s, 'goes', patient: 'p2');
    await d.delete(resourceType: 'Patient', id: 'p2');
    await d.recordSync('https://main.example');
    expect(await _words(s), 'stays');
    expect(await _read(s, patient: 'p2'), isNull);
  });

  group('when the database refuses', () {
    late FhirAntDb db;
    late DeviceStore d;
    late FhirStore s;
    setUp(() async {
      db = FhirAntDb(NativeDatabase.memory());
      await db.initialize();
      d = DeviceStore(db);
      addTearDown(d.close);
      s = await memoryStore(device: d);
    });

    test('a read that fails stops none of the calls after it', () async {
      await _save(s, 'first');
      await db.customStatement("UPDATE general_storage SET value = '{'");
      final broken = _read(s);
      final after = _save(s, 'second');
      await expectLater(broken, throwsFormatException);
      await after;
      expect(await _words(s), 'second');
    });

    test('a save that fails leaves what was kept before', () async {
      await _save(s, 'first');
      await db.customStatement(
        'CREATE TRIGGER no BEFORE INSERT ON general_storage '
        "BEGIN SELECT RAISE(ABORT, 'full'); END",
      );
      await expectLater(_save(s, 'second'), throwsA(anything));
      expect(await _words(s), 'first');
    });

    test("a patient's record that cannot be read does not stop a sync from "
        'ending, and its form stays', () async {
      await d.create(Patient(id: FhirId('p1')));
      await _save(s, 'stays');
      await db.customStatement("UPDATE resources SET resource = '{'");
      await d.recordSync('https://main.example');
      expect(await _words(s), 'stays');
    });

    test('forms that cannot be cleared are reported, and the sync '
        'ends', () async {
      await _save(s, 'about nobody here');
      await db.customStatement(
        'CREATE TRIGGER no BEFORE DELETE ON general_storage '
        "BEGIN SELECT RAISE(ABORT, 'no'); END",
      );
      final reported = <FlutterErrorDetails>[];
      final before = FlutterError.onError;
      FlutterError.onError = reported.add;
      addTearDown(() => FlutterError.onError = before);
      await d.recordSync('https://main.example', error: 'down');
      expect(reported, hasLength(1));
    });
  });

  group('forgotten with the save of its record', () {
    late FhirAntDb db;
    late DeviceStore d;
    late FhirStore s;
    setUp(() async {
      db = FhirAntDb(NativeDatabase.memory());
      await db.initialize();
      d = DeviceStore(db);
      addTearDown(d.close);
      s = await memoryStore(device: d);
      await d.create(Patient(id: FhirId('p1')));
    });

    AllergyIntolerance allergy([String note = 'Penicillin']) =>
        AllergyIntolerance(
          id: FhirId('a1'),
          code: CodeableConcept(text: note.toFhirString),
          patient: Reference(reference: 'Patient/p1'.toFhirString),
        );
    Future<bool> save({Map<String, String>? changing}) => s.writeTogether(
      create: [if (changing == null) allergy()],
      update: [if (changing != null) allergy('changed')],
      ifVersions: changing ?? const {},
      forgetUnsaved: (patientId: 'p1', kind: 'allergy'),
    );
    Future<Resource?> held() => d.read(resourceType: _type, id: 'a1');

    test('with one kept just before it, and no other form', () async {
      await _save(s, 'another form', kind: 'visit');
      await _save(s, 'another patient', patient: 'p2');
      final theirs = await memoryStore(device: d, personId: _otherPerson);
      await _save(theirs, 'another person');
      final last = _save(s, 'Penicillin');
      expect(await save(), isTrue);
      await last;
      expect(await held(), isNotNull);
      expect(await _words(s), isNull);
      expect(await _words(s, kind: 'visit'), 'another form');
      expect(await _words(s, patient: 'p2'), 'another patient');
      expect(await _words(theirs), 'another person');
    });

    test('but kept when the save stores nothing', () async {
      await d.create(allergy());
      await _save(s, 'Penicillin');
      expect(await save(), isFalse);
      expect(await _words(s), 'Penicillin');
      await expectLater(
        save(changing: {'AllergyIntolerance/a1': 'older'}),
        throwsA(isA<VersionConflict>()),
      );
      expect(await _words(s), 'Penicillin');
      // The calls after one that failed still land.
      await s.deleteUnsaved(patientId: 'p1', kind: 'allergy');
      expect(await _words(s), isNull);
    });

    test('both or neither: no record while its form stays', () async {
      await _save(s, 'Penicillin');
      await db.customStatement(
        'CREATE TRIGGER no BEFORE DELETE ON general_storage '
        "BEGIN SELECT RAISE(ABORT, 'no'); END",
      );
      await expectLater(save(), throwsA(anything));
      expect(await held(), isNull);
      expect(await _words(s), 'Penicillin');
    });

    test('a kept form is waited for before the save', () async {
      // At the store itself, where the order is made.
      final kept = d.saveUnsaved(
        personId: 'x',
        patientId: 'p1',
        kind: 'allergy',
        json: const {'substance': 'late'},
      );
      final saved = d.writeTogether(
        update: const [],
        create: [allergy()],
        forgetUnsaved: (personId: 'x', patientId: 'p1', kind: 'allergy'),
      );
      await d.close();
      await kept;
      expect(await saved, isTrue);
    });
  });

  group('the store file', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('unsaved'));
    tearDown(() => dir.deleteSync(recursive: true));

    Future<DeviceStore> open() => DeviceStore.openFile(
      File('${dir.path}/s.db'),
      Uint8List.fromList(List.filled(32, 7)),
    );

    test('a save made just before the close is there when it opens again; '
        'one made after fails', () async {
      var d = await open();
      var s = await memoryStore(device: d);
      final saves = [for (var i = 0; i < 10; i++) _save(s, 'word $i')];
      await pumpEventQueue(times: 1);
      final closing = d.close();
      await expectLater(_save(s, 'too late'), throwsStateError);
      await closing;
      await Future.wait(saves);
      await expectLater(_read(s), throwsStateError);
      d = await open();
      s = await memoryStore(device: d);
      expect(await _words(s), 'word 9');
      await d.close();
      // Encrypted like the rest of the store.
      for (final f in dir.listSync().whereType<File>()) {
        expect(
          String.fromCharCodes(f.readAsBytesSync()),
          isNot(contains('word 9')),
        );
      }
      // Opening the file took up to 12 s on a loaded machine (2027-01-01).
    }, timeout: const Timeout(Duration(minutes: 2)));
  });

  group('through a lock', () {
    SessionUnlocked signedIn(ProviderContainer c) =>
        c.read(sessionProvider) as SessionUnlocked;

    test('it is there for the same person, and not for another', () async {
      final rig = await SessionRig.create();
      final c = rig.container();
      final ctl = c.read(sessionProvider.notifier);
      await ctl.start();
      await ctl.createFirstAccount(
        work: clinicianWork,
        name: 'Achieng',
        pin: goodPin,
      );
      await ctl.recoveryCodeRecorded();
      final achieng = signedIn(c).account;
      final okello = await ctl.addAccount(
        confirmPin: goodPin,
        work: clinicianWork,
        name: 'Okello',
        pin: otherPin,
      );
      final held = signedIn(c).store;
      // Made, and not waited for, as the phone locks.
      final saving = _save(held, 'Penicillin');
      await ctl.lock();
      await saving;
      await expectLater(_save(held, 'after'), throwsStateError);

      await ctl.unlock(accountId: okello.id, pin: otherPin);
      await ctl.changeOwnPin(confirmPin: otherPin, '630174');
      expect(await _read(signedIn(c).store), isNull);
      await ctl.lock();

      await ctl.unlock(accountId: achieng.id, pin: goodPin);
      expect(await _words(signedIn(c).store), 'Penicillin');
    });
  });
}
