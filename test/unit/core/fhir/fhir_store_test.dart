import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/drift.dart'
    show QueryRow, ResultSetImplementation, Selectable, Variable;
import 'package:drift/native.dart';
import 'package:fhir_r4/fhir_r4.dart';
import 'package:fhirant_db/fhirant_db.dart' show AuditForwarding, FhirAntDb;
import 'package:flutter_test/flutter_test.dart';
import 'package:scarab/core/fhir/fhir_store.dart';
import 'package:scarab/core/security/access.dart';
import 'package:scarab/core/security/roles.dart';

import '../../../helpers/helpers.dart';

// The check in FhirStore (ACCESS-ROLES.md, "Enforced"): each call is
// checked before it reaches the record, every resource returned is
// checked, and each refusal is reported so it is logged. The method is the
// MITRE FHIR Access Control IG's, as ACCESS-ROLES cites it: each person
// asks for records they must not get, and gets nothing.

Observation _bp(String id) => Observation(
  id: FhirId(id),
  status: ObservationStatus.final_,
  code: CodeableConcept(text: 'Blood pressure'.toFhirString),
  subject: Reference(reference: 'Patient/p1'.toFhirString),
);

final _registration = Access.of({ScarabRole.registration});

/// A record store whose search answers [answer], whatever was asked, and
/// which counts the calls that reach it.
class _ScriptedDevice extends DeviceStore {
  _ScriptedDevice(super.db);

  List<Resource> answer = [];
  int calls = 0;

  @override
  Future<List<Resource>> search({
    required String resourceType,
    Map<String, List<String>> parameters = const {},
    List<String>? sort,
    int? count,
  }) async {
    calls++;
    return answer;
  }

  @override
  Future<List<String>> searchText(String resourceType) async {
    calls++;
    return const [];
  }

  @override
  Future<Resource?> read({required String resourceType, required String id}) {
    calls++;
    return super.read(resourceType: resourceType, id: id);
  }
}

void main() {
  group('registration', () {
    late DeviceStore device;
    late FhirStore store;
    late List<AccessRefused> refused;

    setUp(() async {
      device = await memoryDevice();
      await device.create(buildPatient(id: 'p1', family: 'Okello'));
      await device.create(_bp('o1'));
      await device.create(
        DocumentReference(
          id: 'd1'.toFhirId,
          status: DocumentReferenceStatus.current,
          content: [
            DocumentReferenceContent(
              attachment: Attachment(title: 'Note'.toFhirString),
            ),
          ],
        ),
      );
      refused = [];
      store = await memoryStore(
        device: device,
        access: _registration,
        refusals: refused,
      );
    });

    test('reads and finds patients', () async {
      expect(await store.read(resourceType: 'Patient', id: 'p1'), isNotNull);
      expect(await store.search(resourceType: 'Patient'), hasLength(1));
      expect(refused, isEmpty);
    });

    test('keeps patient lists', () async {
      final list = await store.create(
        FhirList(
          status: ListStatus.current,
          mode: ListMode.working,
          title: 'Ward'.toFhirString,
        ),
      );
      expect(
        await store.delete(resourceType: 'List', id: list.id!.valueString!),
        isTrue,
      );
      expect(refused, isEmpty);
    });

    test('is refused a vital sign, and told so', () async {
      await expectLater(
        store.read(resourceType: 'Observation', id: 'o1'),
        throwsA(
          isA<AccessRefused>()
              .having((r) => r.interaction, 'interaction', Interaction.read)
              .having((r) => r.resourceType, 'type', 'Observation')
              .having((r) => r.id, 'id', 'o1'),
        ),
      );
      expect(refused.single.id, 'o1');
    });

    test('is refused a search of their care, with the search kept for '
        'the log', () async {
      final parameters = {
        'patient': ['p1'],
      };
      await expectLater(
        store.search(resourceType: 'Condition', parameters: parameters),
        throwsA(isA<AccessRefused>()),
      );
      expect(refused.single.interaction, Interaction.search);
      expect(refused.single.parameters, parameters);
    });

    test('cannot write care: nothing is stored', () async {
      await expectLater(
        store.create(_bp('o2')),
        throwsA(isA<AccessRefused>()),
      );
      expect(await device.read(resourceType: 'Observation', id: 'o2'), isNull);
    });

    test('cannot change care: the record is as it was', () async {
      final changed = _bp('o1').copyWith(
        code: CodeableConcept(text: 'Changed'.toFhirString),
      );
      await expectLater(store.update(changed), throwsA(isA<AccessRefused>()));
      final kept =
          (await device.read(
                resourceType: 'Observation',
                id: 'o1',
              ))!
              as Observation;
      expect(kept.code.text?.valueString, 'Blood pressure');
    });

    test('cannot delete a note: it is still there', () async {
      await expectLater(
        store.delete(resourceType: 'DocumentReference', id: 'd1'),
        throwsA(isA<AccessRefused>()),
      );
      expect(
        await device.read(resourceType: 'DocumentReference', id: 'd1'),
        isNotNull,
      );
    });

    test('cannot delete a patient', () async {
      await expectLater(
        store.delete(resourceType: 'Patient', id: 'p1'),
        throwsA(isA<AccessRefused>()),
      );
      expect(await device.read(resourceType: 'Patient', id: 'p1'), isNotNull);
    });

    test('is refused a type no role names', () async {
      await expectLater(
        store.search(resourceType: 'Practitioner'),
        throwsA(isA<AccessRefused>()),
      );
    });
  });

  test('a refused call never reaches the record', () async {
    final db = FhirAntDb(NativeDatabase.memory());
    await db.initialize();
    final device = _ScriptedDevice(db);
    addTearDown(device.close);
    final store = FhirStore(
      device: device,
      personId: testPersonId,
      access: _registration,
      onRefused: (_) {},
    );

    await expectLater(
      store.read(resourceType: 'Observation', id: 'o1'),
      throwsA(isA<AccessRefused>()),
    );
    await expectLater(
      store.search(resourceType: 'Observation'),
      throwsA(isA<AccessRefused>()),
    );
    await expectLater(
      store.searchText('Observation'),
      throwsA(isA<AccessRefused>()),
    );
    expect(device.calls, 0);
  });

  // A search can bring back other types than the one asked for
  // (`_include`, `_revinclude`); the store's own search does not today, so
  // a stand-in answers with them.
  test('every resource a search returns is checked: one it may not see is '
      'left out, and reported', () async {
    final db = FhirAntDb(NativeDatabase.memory());
    await db.initialize();
    final device = _ScriptedDevice(db);
    addTearDown(device.close);
    final refused = <AccessRefused>[];
    final store = FhirStore(
      device: device,
      personId: testPersonId,
      access: _registration,
      onRefused: refused.add,
    );
    final patient = buildPatient(id: 'p1', family: 'Okello');
    device.answer = [patient, _bp('o1'), _bp('o2')];

    final shown = await store.search(resourceType: 'Patient');

    expect(shown, [patient]);
    expect(
      [for (final r in refused) '${r.resourceType}/${r.id}'],
      [
        'Observation/o1',
        'Observation/o2',
      ],
    );
  });

  // The Patients screen reads every patient as stored text and decodes it
  // on another isolate (FhirStore.searchText): it must be the same records
  // a search with no parameters returns, current versions only, and be
  // refused as that search is.
  group('every record of a type as stored text', () {
    Set<String> asText(Iterable<Resource> rs) => {
      for (final r in rs) jsonEncode(r.toJson()),
    };

    test('the same records as a search: a new version, not the old; a '
        'deleted one gone; no other type', () async {
      final device = await memoryDevice();
      final store = await memoryStore(device: device);
      for (final (id, family) in [
        ('p1', 'Okello'),
        ('p2', 'Akello'),
        ('p3', 'Opio'),
      ]) {
        await store.create(buildPatient(id: id, family: family));
      }
      await store.create(_bp('o1'));
      await store.update(buildPatient(id: 'p2', family: 'Akello-Okot'));
      // Deleted on the phone's store itself: no person on a phone deletes
      // a patient (fhirant #214); a sync from the main server can.
      await device.delete(resourceType: 'Patient', id: 'p3');

      final searched = await store.search(resourceType: 'Patient');
      final text = await store.searchText('Patient');
      final decoded = [for (final t in text) Resource.fromJsonString(t)];

      // In whatever order each comes: compared as sets.
      expect(asText(decoded), asText(searched));
      expect(text, hasLength(2));
      expect(
        {for (final r in decoded) r.id?.valueString},
        {'p1', 'p2'},
      );
      final p2 = decoded.whereType<Patient>().singleWhere(
        (p) => p.id?.valueString == 'p2',
      );
      expect(p2.name?.first.family?.valueString, 'Akello-Okot');
      expect(p2.meta?.versionId?.valueString, '2');
    });

    // Scarab security's review of #85: fhirant_db reads a type in pages
    // of 500, each its own query. A patient saved again between pages
    // moved to a later page and was read twice; one synced in with an
    // earlier save time than the page reached was not read at all. The
    // read is one query, so it sees the store at one moment.
    test('a save made while the read is under way is not seen part-way: '
        'every patient once, as the store was when the read began', () async {
      final db = _SavesAfterFirstRow(NativeDatabase.memory());
      await db.initialize();
      final device = DeviceStore(db);
      addTearDown(device.close);
      final store = await memoryStore(device: device);
      const count = 1001; // three of fhirant_db's pages of 500
      await store.createAll([
        for (var i = 0; i < count; i++) buildPatient(id: 'p$i', family: 'F$i'),
      ]);

      final text = await store.searchText('Patient');

      expect(db.savedAgain, isNotNull, reason: 'the save ran mid-read');
      final ids = [
        for (final t in text)
          (Resource.fromJsonString(t) as Patient).id!.valueString,
      ];
      expect(ids, hasLength(count));
      expect(ids.toSet(), hasLength(count));
      expect(text.where((t) => t.contains('Saved-Again')), isEmpty);
      // The next read sees the save.
      final after = await store.searchText('Patient');
      expect(after.where((t) => t.contains('Saved-Again')), hasLength(1));
    });

    test('refused as a search is, and reported', () async {
      final refused = <AccessRefused>[];
      final store = await memoryStore(
        seed: [buildPatient(id: 'p1')],
        access: Access.of({ScarabRole.protection}),
        refusals: refused,
      );
      await expectLater(
        store.searchText('Patient'),
        throwsA(isA<AccessRefused>()),
      );
      expect(
        [for (final r in refused) '${r.interaction.name} ${r.resourceType}'],
        ['search Patient'],
      );
    });
  });

  group('clinician', () {
    test('reads and writes care', () async {
      final store = await memoryStore(seed: [_bp('o1')]);
      expect(
        await store.read(resourceType: 'Observation', id: 'o1'),
        isNotNull,
      );
      await store.create(_bp('o2'));
      expect(await store.search(resourceType: 'Observation'), hasLength(2));
    });

    test('never reads the log of who looked', () async {
      final device = await memoryDevice();
      await device.create(
        AuditEvent(
          type: Coding(code: '110110'.toFhirCode),
          recorded: FhirInstant.fromDateTime(DateTime.utc(2026, 12, 13)),
          agent: [AuditEventAgent(requestor: FhirBoolean(true))],
          source: AuditEventSource(
            observer: Reference(display: 'phone'.toFhirString),
          ),
        ),
      );
      final refused = <AccessRefused>[];
      final store = await memoryStore(device: device, refusals: refused);
      await expectLater(
        store.search(resourceType: 'AuditEvent'),
        throwsA(isA<AccessRefused>()),
      );
      expect(refused, hasLength(1));
    });

    test('registers and corrects a patient but never deletes one, and '
        'writes no bill', () async {
      final refused = <AccessRefused>[];
      final store = await memoryStore(
        seed: [buildPatient(id: 'p1', family: 'Okello')],
        refusals: refused,
      );
      await store.create(buildPatient(id: 'p2', family: 'Achieng'));
      await store.update(buildPatient(id: 'p1', family: 'Okello Opio'));
      await expectLater(
        store.delete(resourceType: 'Patient', id: 'p1'),
        throwsA(isA<AccessRefused>()),
      );
      await expectLater(
        store.create(
          Invoice(id: 'i1'.toFhirId, status: InvoiceStatus.draft),
        ),
        throwsA(isA<AccessRefused>()),
      );
      expect(refused.map((r) => r.resourceType), ['Patient', 'Invoice']);
      expect(await store.read(resourceType: 'Patient', id: 'p1'), isNotNull);
    });
  });

  // A merge links two patients (Patient.link); only an administrator of
  // the main server merges or unmerges (fhirant #214, Grey 2026-12-26).
  group("a patient's links are never changed on a phone", () {
    Patient linked(String id, String to) =>
        buildPatient(id: id, family: 'Okello').copyWith(
          link: [
            PatientLink(
              other: Reference(reference: 'Patient/$to'.toFhirString),
              type: LinkType.replacedBy,
            ),
          ],
        );

    for (final (name, access) in [
      ('clinician', clinicianAccess),
      ('registration', _registration),
    ]) {
      test('$name: linking, unlinking or a new linked patient is refused; '
          'other changes keep the links', () async {
        final refused = <AccessRefused>[];
        final device = await memoryDevice();
        await device.create(buildPatient(id: 'p1', family: 'Okello'));
        await device.create(linked('p2', 'p1'));
        final store = await memoryStore(
          device: device,
          access: access,
          refusals: refused,
        );
        await expectLater(
          store.update(linked('p1', 'p2')),
          throwsA(
            isA<AccessRefused>().having(
              (r) => r.element,
              'element',
              'Patient.link',
            ),
          ),
        );
        await expectLater(
          store.update(buildPatient(id: 'p2', family: 'Okello')),
          throwsA(isA<AccessRefused>()),
        );
        await expectLater(
          store.create(linked('p3', 'p1')),
          throwsA(isA<AccessRefused>()),
        );
        await expectLater(
          store.createAll([linked('p4', 'p1')]),
          throwsA(isA<AccessRefused>()),
        );
        expect(refused, hasLength(4));
        // A change to the name keeps p2's link as stored: allowed.
        await store.update(
          linked('p2', 'p1').copyWith(
            name: [HumanName(family: 'Opio'.toFhirString)],
          ),
        );
        final p1 = await device.read(resourceType: 'Patient', id: 'p1');
        expect((p1! as Patient).link, isNull);
        expect(await device.read(resourceType: 'Patient', id: 'p3'), isNull);
      });
    }
  });

  test('protection and adding people alone open nothing', () async {
    final device = await memoryDevice();
    await device.create(buildPatient(id: 'p1', family: 'Okello'));
    for (final access in [
      Access.of({ScarabRole.protection}),
      Access.none,
    ]) {
      final store = await memoryStore(device: device, access: access);
      await expectLater(
        store.read(resourceType: 'Patient', id: 'p1'),
        throwsA(isA<AccessRefused>()),
      );
      await expectLater(
        store.search(resourceType: 'List'),
        throwsA(isA<AccessRefused>()),
      );
    }
  });

  // SessionController.mainServer is not waited for by a lock: it rests on
  // these two. A read sent before the close finishes; one sent after is
  // refused (the second shows the first is not passing by chance).
  group('the store file on its own isolate', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('store'));
    tearDown(() => dir.deleteSync(recursive: true));

    test('a read sent just before the close finishes', () async {
      final store = await DeviceStore.openFile(
        File('${dir.path}/s.db'),
        Uint8List.fromList(List.filled(32, 7)),
      );
      final reads = [for (var i = 0; i < 5; i++) store.mainServer()];
      await store.close();
      expect(await Future.wait(reads), everyElement(isNull));
    });

    // The test above passed 99 times in 100 with a close that did not wait.
    test('the close waits for a read already sent', () async {
      final db = _HoldsTheServerRead(NativeDatabase.memory());
      await db.initialize();
      final store = DeviceStore(db);
      final read = store.mainServer();
      var closed = false;
      final close = store.close().then((_) => closed = true);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(closed, isFalse);
      db.release.complete();
      expect(await read, isNull);
      await close;
    });

    // The first count behind `changes`: before, a close straight after the
    // first listener failed it, caught by nobody.
    test('the close waits for the count of a listener just begun', () async {
      final store = await DeviceStore.openFile(
        File('${dir.path}/s.db'),
        Uint8List.fromList(List.filled(32, 7)),
      );
      store.changes.listen((_) {});
      await store.close();
      await pumpEventQueue();
    });

    test('the close waits for a count that has not been answered', () async {
      final db = _HoldsCounts(NativeDatabase.memory());
      await db.initialize();
      final store = DeviceStore(db);
      store.changes.listen((_) {});
      var closed = false;
      final close = store.close().then((_) => closed = true);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(closed, isFalse);
      db.release.complete();
      await close;
    });

    test('a listener that comes back at once leaves no second count '
        'behind', () async {
      final db = _HoldsCounts(NativeDatabase.memory())..release.complete();
      await db.initialize();
      final store = DeviceStore(db);
      addTearDown(store.close);
      unawaited(store.changes.listen((_) {}).cancel());
      final back = store.changes.listen((_) {});
      await pumpEventQueue(times: 200);
      await back.cancel();
      db.counts = 0;
      await store.create(buildPatient(id: 'p1'));
      await pumpEventQueue(times: 200);
      expect(db.counts, 0);
    });

    test('a read sent after the close is refused', () async {
      final store = await DeviceStore.openFile(
        File('${dir.path}/s.db'),
        Uint8List.fromList(List.filled(32, 7)),
      );
      await store.close();
      await expectLater(store.mainServer(), throwsStateError);
    });
  });
}

/// A store whose counts by type wait for [release], and are counted.
class _HoldsCounts extends FhirAntDb {
  _HoldsCounts(super.e);

  final release = Completer<void>();
  int counts = 0;

  @override
  Selectable<QueryRow> customSelect(
    String query, {
    List<Variable> variables = const [],
    Set<ResultSetImplementation<dynamic, dynamic>> readsFrom = const {},
  }) {
    final rows = super.customSelect(
      query,
      variables: variables,
      readsFrom: readsFrom,
    );
    if (!query.contains('GROUP BY resource_type')) return rows;
    counts++;
    return _Held(rows, release.future);
  }
}

class _Held extends Selectable<QueryRow> {
  _Held(this.rows, this.until);

  final Selectable<QueryRow> rows;
  final Future<void> until;

  @override
  Future<List<QueryRow>> get() => until.then((_) => rows.get());

  @override
  Stream<List<QueryRow>> watch() => rows.watch();
}

/// A store whose read of the main server's address waits for [release].
class _HoldsTheServerRead extends FhirAntDb {
  _HoldsTheServerRead(super.e);

  final release = Completer<void>();

  @override
  Future<AuditForwarding?> auditForwarding() async {
    await release.future;
    return super.auditForwarding();
  }
}

/// A store that, as the first row of an `exportJson` read reaches the
/// reader, saves that patient again: a sync landing mid-read.
class _SavesAfterFirstRow extends FhirAntDb {
  _SavesAfterFirstRow(super.e);

  String? savedAgain;

  @override
  Stream<String> exportJson(
    R4ResourceType resourceType, {
    DateTime? since,
    Iterable<String>? ids,
    Coding? withoutTag,
    int pageSize = 500,
  }) async* {
    await for (final t in super.exportJson(
      resourceType,
      since: since,
      ids: ids,
      withoutTag: withoutTag,
      pageSize: pageSize,
    )) {
      yield t;
      if (savedAgain == null) {
        final id = (Resource.fromJsonString(t) as Patient).id!.valueString!;
        savedAgain = id;
        // So the new version's save time is later than the old one's.
        await Future<void>.delayed(const Duration(milliseconds: 2));
        await saveResource(buildPatient(id: id, family: 'Saved-Again'));
      }
    }
  }
}
