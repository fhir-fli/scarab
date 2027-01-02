import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/drift.dart' show TableUpdateQuery;
import 'package:fhir_r4/fhir_r4.dart';
import 'package:fhirant_db/fhirant_db.dart'
    show FhirAntDb, VersionConflict, openStoreFileRawKey, savedByZoneKey;

import 'package:fhirant_server/fhirant_server.dart'
    show
        AuditForwarder,
        DeviceInvitation,
        FhirAntServer,
        LiveEvent,
        MainServerSync,
        NudgeEvent,
        PhonePerson,
        SyncJob,
        SyncJobs;
import 'package:flutter/foundation.dart'
    show FlutterError, FlutterErrorDetails, visibleForTesting;
import 'package:http/http.dart' as http;
import 'package:scarab/core/fhir/copied_from_rule.dart';
import 'package:scarab/core/fhir/signed_note_rule.dart';
import 'package:scarab/core/fhir/store_watch.dart'
    show foundLine, noteFound, noteFoundLines, noteRead;
import 'package:scarab/core/security/access.dart';
import 'package:scarab/core/security/person_id.dart';
import 'package:scarab/core/sync/records_sync.dart'
    show RefusedChange, WaitingChange;

// What a save or delete against an old version throws ([DeviceStore.update]):
// a screen that saves this way catches it.
export 'package:fhirant_db/fhirant_db.dart' show VersionConflict;

export 'package:scarab/core/security/access.dart' show AccessRefused;

/// The device's FHIR record, as the app itself uses it: the sign-in log,
/// the people on the phone, the demo patient. Only the session and the
/// opener hold one; screens get a [FhirStore], which checks each call
/// against the person signed in.
///
/// The store on the device is the record (bumblebee ARCHITECTURE §1: "the
/// device is a complete system"; §2: the local store is `fhir_r4_db` with
/// SQLCipher, as in fhirant). Scarab reads and writes it in the same
/// process, with no HTTP between the screens and the data, so a visit works
/// with no network at all. A server and other devices are reached later, by
/// sync, never on the path of a screen.
///
/// The store is fhirant's own (`FhirAntDb`), so its schema, search index and
/// history are the ones the fhirant server runs on, and the server can be
/// switched on over the same file.
class DeviceStore {
  DeviceStore(FhirAntDb db) : _db = db {
    if (++openNow > mostOpenAtOnce) mostOpenAtOnce = openNow;
  }

  /// Opens the encrypted store [file] under [key]: SQLCipher through
  /// sqlite3mc, opened by fhirant_db's `openStoreFileRawKey`, the one place
  /// a store's cipher, journal and sync level are set, with SQLite on its
  /// own isolate. A wrong key fails here.
  ///
  /// The key is the store's 32 random bytes, used as they are, with no key
  /// derivation: SQLCipher's PBKDF2 (256,000 rounds) is there to slow the
  /// guessing of a passphrase a person chose, and 256 random bits leave
  /// nothing to guess (SQLCipher API, "Raw Key Data (Without Key
  /// Derivation)"). On the Android emulator (Pixel 3a, API 36, debug
  /// build), reopening a store took a median 145 ms under a passphrase made
  /// of the key and 9 ms under the raw key, ten opens each
  /// (integration_test/store_open_time_test.dart; results in
  /// tool/timing/store_open_emulator_2026-12-20.tsv).
  static Future<DeviceStore> openFile(File file, Uint8List key) async {
    final db = FhirAntDb(openStoreFileRawKey(file, key));
    try {
      // The first statement reads the file: a wrong key fails here.
      await db.initialize();
    } catch (_) {
      await db.close();
      rethrow;
    }
    return DeviceStore(db);
  }

  /// How many stores are open now, and the most ever open at once: a test
  /// checks a session never opens the store while the last session still
  /// has it open (review of #27).
  @visibleForTesting
  static int openNow = 0;
  @visibleForTesting
  static int mostOpenAtOnce = 0;

  /// Private, so nothing outside this file reaches the database around the
  /// checks in [FhirStore] (ACCESS-ROLES "Enforced": "A test fails if any
  /// file outside it reaches the database").
  final FhirAntDb _db;

  /// The resource types whose records changed, once after each committed
  /// write that changed any, whoever made it: a save here, or a record
  /// sync or live updates brought in.
  ///
  /// Drift tells of writes made through this database (`tableUpdates`), and
  /// fhirant's sync writes through it too (measured 2026-12-23: one event
  /// for a record live updates brought in, one for a save here). Its raw
  /// deletes, records a sync takes off the phone among them, tell the
  /// tables they emptied from fhirant #222 (test/unit/core/fhir/
  /// store_watch_test.dart: before it, a taken-off patient stayed listed).
  /// Drift tells of tables, not rows ("we can't filter for updates on
  /// specific rows only", drift.simonbinder.eu/dart_api/streams, read
  /// 2026-12-23),
  /// and every record sits in one table. So after each event the store
  /// counts, by type, the current versions (`resources`: a new record adds
  /// one, a delete takes one away) and the superseded versions and
  /// tombstones (`resources_history`: an update or a delete adds one), and
  /// tells of the types whose counts moved. A save time is not used: a
  /// record sync brings in keeps the time it was saved, which can be older
  /// than others here.
  ///
  /// Writes that are only to the log (AuditEvent) are told as that type
  /// alone, so a screen that never reads the log is not woken by its own
  /// reads being logged.
  Stream<Set<String>> get changes => _changes.stream;

  late final StreamController<Set<String>> _changes =
      StreamController<Set<String>>.broadcast(
        onListen: _watchStart,
        onCancel: _watchStop,
      );
  StreamSubscription<void>? _watching;
  Map<String, String>? _counted;

  void _watchStart() {
    _counted = null;
    // The first count is the baseline. It is asked for here, as the first
    // listener subscribes and before that listener reads, so the store
    // (one connection, which answers in the order asked) counts before it
    // reads: a write the count missed is in the read.
    // One that fails leaves no baseline: the next write is told as a
    // change of every type.
    var counting = _finishes(
      _countTypes(),
    ).then<void>((c) => _counted = c).catchError((Object _) {});
    _watching = _db
        .tableUpdates(
          const TableUpdateQuery.allOf([
            TableUpdateQuery.onTableName('resources'),
            TableUpdateQuery.onTableName('resources_history'),
          ]),
        )
        .listen((_) {
          // One count at a time, in order: a burst of writes counts again
          // after each, and tells only of what moved since the last.
          counting = counting
              .then((_) async {
                if (_closed) return;
                final now = await _finishes(_countTypes());
                final before = _counted ?? const {};
                _counted = now;
                final moved = {
                  for (final t in {...before.keys, ...now.keys})
                    if (before[t] != now[t]) t,
                };
                if (moved.isNotEmpty && !_changes.isClosed) _changes.add(moved);
              })
              .catchError((Object _) {});
        });
  }

  Future<void> _watchStop() async {
    // Let go of first: a listener that comes back during the cancel starts
    // a new one, which is not this one's to clear.
    final stopped = _watching?.cancel();
    _watching = null;
    await stopped;
  }

  /// Per resource type: how many current versions, and how many earlier
  /// versions and tombstones, as one string.
  Future<Map<String, String>> _countTypes() async {
    final counts = <String, String>{};
    for (final row
        in await _db
            .customSelect(
              'SELECT resource_type AS t, COUNT(*) AS n FROM resources '
              'GROUP BY resource_type',
            )
            .get()) {
      counts[row.read<String>('t')] = '${row.read<int>('n')}';
    }
    for (final row
        in await _db
            .customSelect(
              'SELECT resource_type AS t, COUNT(*) AS n FROM resources_history '
              'GROUP BY resource_type',
            )
            .get()) {
      final t = row.read<String>('t');
      counts[t] = '${counts[t] ?? 0}/${row.read<int>('n')}';
    }
    return counts;
  }

  /// The resource of [resourceType] with [id], or null when there is none.
  Future<Resource?> read({
    required String resourceType,
    required String id,
  }) => _db.getResource(_type(resourceType), id);

  /// Every version of the record of [resourceType] with [id] that is a
  /// resource, oldest first; empty when there is none.
  Future<List<Resource>> history({
    required String resourceType,
    required String id,
  }) async =>
      (await _db.getResourceHistory(_type(resourceType), id)).reversed.toList();

  /// The resources of [resourceType] matching [parameters].
  ///
  /// [parameters] are FHIR search parameters as a client would send them,
  /// name to values (R4B search.html): repeated names AND, a comma inside a
  /// value ORs. [sort] takes `_sort` keys (`-date`); [count] is `_count`.
  Future<List<Resource>> search({
    required String resourceType,
    Map<String, List<String>> parameters = const {},
    List<String>? sort,
    int? count,
  }) => _db.search(
    resourceType: _type(resourceType),
    searchParameters: parameters,
    sort: sort,
    count: count,
  );

  /// The stored JSON of every current [resourceType] resource, one string
  /// each, never decoded here (fhirant_db `exportJson`). Whole type only,
  /// in no set order: the same records [search] returns with no
  /// parameters. See [FhirStore.searchText].
  ///
  /// `exportJson` reads in pages, 500 by default, each its own query,
  /// ordered by save time. Between pages a record saved again moves to a
  /// later page and would be read twice, and one synced in with an earlier
  /// save time would be missed (Scarab security's review of scarab #85).
  /// So it is asked for one page as large as any type can be: one query,
  /// which SQLite answers from one view of the store, as [search]'s single
  /// query is. Every row is kept in memory either way (the list). Wrapping
  /// the pages in a transaction instead left widget tests that join a main
  /// server hung (join_main_server_test, 2026-12-25).
  Future<List<String>> searchText(String resourceType) =>
      _db.exportJson(_type(resourceType), pageSize: _wholeType).toList();

  /// Larger than any type's count: SQLite's LIMIT takes a 64-bit integer.
  static const int _wholeType = 1 << 62;

  /// Stores [resource] as a new record and returns it as stored.
  ///
  /// The id is made here, on the device, when the resource has none: a
  /// random UUID that never changes, so there is no temporary id to rewrite
  /// at sync (bumblebee ARCHITECTURE §3 item 1, ADR-004). The store assigns the
  /// version and `meta.lastUpdated`.
  Future<Resource> create(Resource resource) => _db.saveResource(resource);

  /// Stores [resource] as the next version of the record with its id.
  ///
  /// An AuditEvent is never changed or deleted: HL7 EHR-S FM TI.2.2.1-01,
  /// "manage each Audit Log entry as a persistent, indelible (unalterable)
  /// data object including all metadata" (package read 2026-11-25).
  ///
  /// With [ifVersion], the version the caller read and changed
  /// (`meta.versionId`), the save is made only if that is still the
  /// stored version: otherwise nothing is stored and a [VersionConflict]
  /// is thrown, naming the version held (none when the record is gone).
  /// FHIR's own rule for a change made to an old copy: "If the version id
  /// given in the If-Match header does not match, the server returns a
  /// 412 Precondition Failed status code instead of updating the
  /// resource" (FHIR R4B http.html 3.1.0.5 Managing Resource Contention,
  /// read 2026-12-30). The check and the save are one transaction
  /// (fhir_db `saveResource` `ifMatchVersion`).
  Future<Resource> update(Resource resource, {String? ifVersion}) {
    _refuseAudit(resource.resourceType.toString());
    if (resource.id?.valueString == null) {
      throw ArgumentError.value(resource, 'resource', 'has no id to update');
    }
    return _db.saveResource(resource, ifMatchVersion: ifVersion);
  }

  /// Deletes the record; its versions stay in history. False when there was
  /// nothing to delete.
  ///
  /// With [ifVersion], only if that is still the stored version, as for
  /// [update]: otherwise nothing is deleted and a [VersionConflict] is
  /// thrown.
  Future<bool> delete({
    required String resourceType,
    required String id,
    String? ifVersion,
  }) {
    _refuseAudit(resourceType);
    return _db.deleteResource(
      _type(resourceType),
      id,
      ifMatchVersion: ifVersion,
    );
  }

  /// Runs [write] as saved by the person [personId]: each version it saves
  /// or deletes is recorded as theirs, in the same transaction
  /// (fhirant `savedByZoneKey`, `FhirAntDb.versionSavers`). A phone's sync
  /// sends each version up as the person who saved it
  /// (`MainServerSync.startAsPeople`), and holds back one with no person:
  /// "who saved it is not recorded on this phone". The fhirant server
  /// records each request's writes the same way (auth_middleware.dart).
  Future<T> savedBy<T>(String personId, Future<T> Function() write) =>
      runZoned(write, zoneValues: {savedByZoneKey: personId});

  /// The person recorded as saving each version of each of [resourceKeys]
  /// (`Type/id`): key to version id to person id. A version nobody is
  /// recorded as saving (one a sync brought in) is left out. Unchecked,
  /// as everything here is: a screen asks [FhirStore.savers].
  Future<Map<String, Map<String, String>>> versionSavers(
    List<String> resourceKeys,
  ) => _db.versionSavers(resourceKeys);

  /// [versionSavers], under the name tests have called it by.
  @visibleForTesting
  Future<Map<String, Map<String, String>>> saversForTest(
    List<String> resourceKeys,
  ) => versionSavers(resourceKeys);

  static void _refuseAudit(String resourceType) {
    if (resourceType == 'AuditEvent' ||
        resourceType == R4ResourceType.AuditEvent.toString()) {
      throw StateError('An AuditEvent is never changed or deleted');
    }
  }

  static R4ResourceType _type(String name) =>
      R4ResourceType.fromString(name) ??
      (throw ArgumentError.value(name, 'resourceType', 'not an R4 type'));

  /// Stores [update] as the next versions of the records with their ids,
  /// then [create] as new records, all in one transaction: every one or
  /// none. False, with nothing stored, when the store already holds one of
  /// [create]. One transaction, so a sync sees all of it or none. The
  /// main server takes a copied-from Provenance only with or after its
  /// signed note (fhirant #227); a sync sends records in key order
  /// (fhirant sync_job.dart `_keysUp`, page by page), so a
  /// `DocumentReference/` goes before a `Provenance/`. Versions go up in
  /// runs of one saver each, so a signed note would follow its Provenance
  /// behind an earlier version another person saved. Another person can
  /// save one: a draft is changed by any of its authors
  /// (signed_note_rule.dart), and anyone may send a note back unchanged,
  /// which makes a version that is never sent up
  /// (test/unit/core/sync/copied_from_sync_test.dart). A co-author's
  /// change, waiting behind their approval at the main server, puts the
  /// Provenance first: the main server refuses it, the sync keeps it, and
  /// it goes up after the note (hipaa-program REQUEST-scarab item 16,
  /// measured by the HIPAA session 2026-12-28 on a draft written straight
  /// into the store: no screen here adds a second author).
  ///
  /// [ifVersions] names, by `Type/id`, the version a record in [update]
  /// must still be at, as [DeviceStore.update]'s `ifVersion`: if one is
  /// not, nothing is stored and a [VersionConflict] is thrown. The check
  /// is in the same transaction as the writes. A key that names no
  /// record in [update] is an error, so a mistyped one never leaves a
  /// write unchecked.
  ///
  /// [forgetUnsaved] names the unsaved form these records came from
  /// ([saveUnsaved]): forgotten in the same transaction, and only if they
  /// are stored, so the phone never holds both the record and its form. In
  /// its turn among the calls on forms: one kept before this is forgotten
  /// too.
  Future<bool> writeTogether({
    required List<Resource> update,
    required List<Resource> create,
    Map<String, String> ifVersions = const {},
    ({String personId, String patientId, String kind})? forgetUnsaved,
  }) async {
    if (forgetUnsaved case (:final personId, :final patientId, :final kind)) {
      return _inOrder(
        () => _db.transaction(() async {
          final stored = await writeTogether(
            update: update,
            create: create,
            ifVersions: ifVersions,
          );
          if (stored) {
            await _deleteUnsaved(_unsavedKey(personId, patientId, kind));
          }
          return stored;
        }),
      );
    }
    for (final r in update) {
      _refuseAudit(r.resourceType.toString());
      if (r.id?.valueString == null) {
        throw ArgumentError.value(r, 'update', 'has no id to update');
      }
    }
    Future<bool> write() async {
      if ((await _db.heldKeys(create)).isNotEmpty) return false;
      await _db.saveResourceList([...update, ...create]);
      return true;
    }

    // In a transaction with no version to check too: two saves at once
    // that make the same new record must not both find it missing.
    if (ifVersions.isEmpty) return _db.transaction(write);
    final named = {
      for (final r in update) '${r.resourceType}/${r.id!.valueString}',
    };
    for (final key in ifVersions.keys) {
      if (!named.contains(key)) {
        throw ArgumentError.value(key, 'ifVersions', 'is not in update');
      }
    }
    return _db.transaction(() async {
      for (final r in update) {
        final id = r.id!.valueString!;
        final expected = ifVersions['${r.resourceType}/$id'];
        if (expected == null) continue;
        final held = (await _db.getResource(
          r.resourceType,
          id,
        ))?.meta?.versionId?.valueString;
        if (held != expected) {
          throw VersionConflict(expected: expected, actual: held);
        }
      }
      return write();
    });
  }

  /// Stores [records] under their own ids, all in one transaction, unless
  /// the store already holds any of them. False when it held one.
  /// The check is in the same transaction as the write: of two overlapping
  /// calls with the same record, one stores it and the other is false.
  Future<bool> addAllUnlessHeld(List<Resource> records) =>
      _db.transaction(() async {
        if ((await _db.heldKeys(records)).isNotEmpty) return false;
        await _db.saveResourceList(records);
        return true;
      });

  /// Registers this phone at the main server [invitation] names, with the
  /// one-time code in it, by fhirant's own join (`MainServerSync.join`:
  /// the phone's client_id and public key, kept in this store), then keeps
  /// the main server's address and certificate fingerprint where fhirant
  /// keeps the server a device sends its log to (`audit_forwarding`), as
  /// fhirant's own main server keeps the cloud server. Throws what the join
  /// throws: `DeviceJoinFailure` when the main server refuses, an I/O error
  /// when it cannot be reached or its certificate is not the one named.
  ///
  /// Each request is called off at [deadline] once its connection is open
  /// (package:http listens for the call-off only then); opening the
  /// connection has fhirant's own 20 s limit. Called off, not just stopped
  /// waiting for: a join the main server answered after the phone gave up
  /// would otherwise go on to keep the main server while the phone said it
  /// had failed (review of #27).
  Future<void> joinMainServer(
    DeviceInvitation invitation, {
    required Duration deadline,
  }) async {
    final calledOff = Completer<void>();
    final timer = Timer(deadline, calledOff.complete);
    try {
      await _join(invitation, calledOff.future);
    } finally {
      timer.cancel();
    }
    await _db.setAuditForwardingReceiver(
      invitation.mainServer,
      certificate: invitation.certificate,
    );
  }

  Future<void> _join(DeviceInvitation invitation, Future<void> trigger) =>
      MainServerSync(
        _db,
        // The join sends nothing to this phone's own request handling; the
        // records sync, built next, gives it fhirant's router over this store.
        router: (_) => throw StateError('the join uses no local requests'),
        localBase: Uri.parse('http://127.0.0.1'),
        client: (certificate) =>
            _Deadline(AuditForwarder.pinnedClient(certificate), trigger),
      ).join(invitation);

  /// Forgets the main server this phone joined, as a phone whose join
  /// answer was lost on the way: registered there, and not knowing it.
  @visibleForTesting
  Future<void> forgetMainServerForTest() =>
      _db.setAuditForwardingReceiver(null);

  /// The main server this phone has joined, or null when none. [close]
  /// waits for a read already sent.
  Future<String?> mainServer() =>
      _finishes(_db.auditForwarding().then((f) => f?.receiver));

  /// [read] (or a write of an unsaved form), which [close] waits for.
  Future<T> _finishes<T>(Future<T> read) {
    final done = read.then<void>((_) {}, onError: (Object _) {});
    _unanswered.add(done);
    unawaited(done.whenComplete(() => _unanswered.remove(done)));
    return read;
  }

  /// What [close] waits for, not yet answered.
  final _unanswered = <Future<void>>{};

  /// What the person [personId] typed in a form and has not saved, kept in
  /// place of what was kept before: one per person, [patientId] and [kind].
  ///
  /// It is no record: it is kept in the encrypted store's own key and value
  /// table (fhir_db `general_storage`), which no search reads, no sync
  /// sends ([syncWithMainServer] reads the records and their history) and
  /// [changes] does not tell of.
  Future<void> saveUnsaved({
    required String personId,
    required String patientId,
    required String kind,
    required Map<String, dynamic> json,
  }) {
    // Written out now: a form that goes on changing its map changes
    // nothing here.
    final value = jsonEncode({
      'typedAt': DateTime.now().toUtc().toIso8601String(),
      'form': json,
    });
    final key = _unsavedKey(personId, patientId, kind);
    // The key column is not unique, so the old goes as the new comes.
    return _inOrder(
      () => _db.transaction(() async {
        await _deleteUnsaved(key);
        await _db.fhirDao.saveGeneral(keyName: key, value: value);
      }),
    );
  }

  /// What [saveUnsaved] last kept and when, or null.
  Future<({Map<String, dynamic> json, DateTime typedAt})?> readUnsaved({
    required String personId,
    required String patientId,
    required String kind,
  }) => _inOrder(() async {
    final row =
        await (_db.select(_db.generalStorage)..where(
              (t) => t.key.equals(_unsavedKey(personId, patientId, kind)),
            ))
            .getSingleOrNull();
    if (row == null) return null;
    final kept = jsonDecode(row.value) as Map<String, dynamic>;
    return (
      json: kept['form'] as Map<String, dynamic>,
      typedAt: DateTime.parse(kept['typedAt'] as String),
    );
  });

  /// Forgets what [saveUnsaved] kept, if anything.
  Future<void> deleteUnsaved({
    required String personId,
    required String patientId,
    required String kind,
  }) => _inOrder(() => _deleteUnsaved(_unsavedKey(personId, patientId, kind)));

  /// Forgets the unsaved forms of patients no longer on this phone: a
  /// sync takes a patient off it when nobody here may read them any more,
  /// and what was typed about them goes too. Who lost only some access
  /// keeps what they typed themselves, encrypted, as the sync leaves them
  /// their unsent saves (fhirant `_takeOffUnreadable`); [FhirStore] does not
  /// read it to them if they may no longer record it.
  Future<void> _deleteUnsavedOfTheGone() => _inOrder(() async {
    final kept = {
      for (final row in await _db.select(_db.generalStorage).get())
        if (row.key case final key? when key.startsWith(_unsavedStart))
          key: (jsonDecode(key) as List<dynamic>)[2] as String,
    };
    if (kept.isEmpty) return;
    // Asked by id, no record read: one that cannot be read is still held.
    final held = await _db.heldKeys([
      for (final id in {...kept.values}) Patient(id: FhirId(id)),
    ]);
    for (final MapEntry(:key, value: id) in kept.entries) {
      if (!held.contains('Patient/$id')) await _deleteUnsaved(key);
    }
  });

  Future<void> _deleteUnsaved(String key) => (_db.delete(
    _db.generalStorage,
  )..where((t) => t.key.equals(key))).go();

  static const _unsavedStart = '["unsaved-form",';

  /// A list as JSON, so no id or kind can run into the next.
  static String _unsavedKey(String personId, String patientId, String kind) =>
      jsonEncode(['unsaved-form', personId, patientId, kind]);

  /// [call], once those made before it have ended, however they ended: a
  /// form thrown away just after it was kept is gone. [close] waits for
  /// it. Fails once the store is closed.
  Future<T> _inOrder<T>(Future<T> Function() call) {
    if (_closed) return Future.error(StateError('The store is closed'));
    final done = _finishes(_lastUnsaved.then((_) => call()));
    _lastUnsaved = done.then<void>((_) {}, onError: (Object _) {});
    return done;
  }

  Future<void> _lastUnsaved = Future.value();

  /// When a sync with this phone's main server last completed, when a
  /// sync was last tried, and why that try failed; null when it has joined
  /// none. All kept in the store, so they outlast the session and the app.
  /// The first is fhirant's own (`MainServerSync.lastCompleted`, #193:
  /// the run's cursor moved, an idle run included): a change the main
  /// server refused does not hold it back, so it says when the phone last
  /// heard from the main server while the refusal is listed beside it
  /// (Grey 2026-12-19). The other two are kept as fhirant keeps them for a
  /// ground server's upload to its cloud server (`recordRecordsUpload`).
  Future<
    ({
      String mainServer,
      DateTime? lastReached,
      DateTime? lastTried,
      String? lastError,
    })?
  >
  syncState() async {
    final joined = await _db.auditForwarding();
    if (joined == null) return null;
    return (
      mainServer: joined.receiver,
      lastReached: await _sync.lastCompleted(mainServer: joined.receiver),
      lastTried: joined.recordsLastAttempt,
      lastError: joined.recordsLastError,
    );
  }

  /// Starts a sync of this store's records with the main server this phone
  /// joined, as [person], the one signed in now (fhirant
  /// `MainServerSync.startAsPeople`; Grey 2026-12-18: the phone syncs a
  /// person only while they are signed in, and what others saved waits here
  /// for them). [person]'s saves go up as them ([savedBy]) and records come
  /// down as them. Returns the job, or null when a sync already runs on
  /// this store. Throws [StateError] when the phone has joined no main
  /// server, and otherwise what `startAsPeople` throws:
  /// `PersonSignInFailure` when [person] cannot sign in there, an
  /// `http.ClientException` or I/O error when the main server cannot be
  /// reached.
  ///
  /// [shouldStop] is asked before each write, and the run ends when it
  /// answers true (job error: fhirant's `SyncStopped`); what went through
  /// stays done. [person]'s sign-in at the main server is kept in memory
  /// and used again by the next sync until near its end, so a phone saving
  /// often stays under the main server's 10 sign-ins a minute
  /// (`FhirAntServer.authMaxRequests`); [close] drops it.
  ///
  /// Every request to the main server is called off when [callOff]
  /// completes (the phone locked: the session the sync runs for has ended,
  /// NIST SP 800-63B-4 section 5, "When either timeout expires, the session
  /// SHALL be terminated"), and when it stalls for [stall]. A request called
  /// off ends the run; what it wrote stays written, and the next run carries
  /// on. The worst case from the call-off to the run's end: a
  /// connection still opening, which only fhirant's 20 s connection limit
  /// ends (measured 2026-12-17: it covers the TLS handshake too); and a
  /// 429 from the main server, after which fhirant waits 5 s before trying
  /// again whatever the call-off (sync_endpoint.dart, read, not run).
  Future<SyncJob?> syncWithMainServer({
    required PhonePerson person,
    required Future<void> callOff,
    required Duration stall,
    required bool Function() shouldStop,
  }) async {
    final joined = await _db.auditForwarding();
    if (joined == null) {
      throw StateError('This phone has joined no main server');
    }
    // The client is made with the limits of the run starting now. Only
    // the session's one RecordsSync calls this, one run at a time, and a
    // store is opened for one session; fhirant's SyncJobs does not guard
    // this (startAsPeople makes the client before it takes the lease), so
    // a second caller would need its own guard (review 2026-12-18).
    _runLimits = (callOff: callOff, stall: stall);
    _runClient = null;
    // Run in a zone of its own, so the client it makes is the one
    // [lastSyncUnreached] reads, and not one live updates make (review of
    // the live-updates change, 2026-12-22).
    return runZoned(
      () => _sync.startAsPeople(
        mainServer: joined.receiver,
        certificate: joined.receiverCertificate,
        people: [person],
        shouldStop: shouldStop,
      ),
      zoneValues: {_syncRun: true},
    );
  }

  /// Live updates for [person], the one signed in now, from the main server
  /// this phone joined (fhirant `MainServerSync.live`, #203): each record
  /// they may read there, written, changed or deleted, taken into this
  /// store as it happens, after one sync as them. Null when the phone has
  /// joined none. Cancelling the stream closes the socket; its cancel
  /// completes once nothing of it is writing. Its requests (sign-in,
  /// Subscription, binding token) are called off when [callOff] completes
  /// and stall-limited by [stall], as a sync's are; the socket itself ends
  /// with the cancel. [close] ends it too (LiveClosed).
  Future<Stream<LiveEvent>?> live({
    required PhonePerson person,
    required Future<void> callOff,
    required Duration stall,
  }) async {
    final joined = await _db.auditForwarding();
    if (joined == null) return null;
    // The client fhirant makes for live updates takes the limits of the
    // session's runs: the same call-off (the lock) and stall limit.
    _runLimits ??= (callOff: callOff, stall: stall);
    return _sync.live(
      mainServer: joined.receiver,
      certificate: joined.receiverCertificate,
      person: person,
    );
  }

  /// This phone listening, as itself, for any change to who may sign in on
  /// it at the main server it joined (fhirant
  /// `MainServerSync.watchApprovals`, #208): an administrator approving,
  /// refusing, deactivating or activating a person it asked for. The
  /// events say nothing of who or what; a sync asks. Null when the phone
  /// has joined none. Cancelling the stream closes the socket. Its
  /// requests take the session's call-off and stall limit, as [live]'s do.
  Future<Stream<NudgeEvent>?> watchApprovals({
    required Future<void> callOff,
    required Duration stall,
  }) async {
    final joined = await _db.auditForwarding();
    if (joined == null) return null;
    _runLimits ??= (callOff: callOff, stall: stall);
    return _sync.watchApprovals(
      mainServer: joined.receiver,
      certificate: joined.receiverCertificate,
    );
  }

  /// The changes saved on this phone that have not gone up to the main
  /// server yet, each with who saved it and when, read from this store
  /// alone (fhirant `MainServerSync.waitingToSend`: the main server is not
  /// asked, so it answers offline). Null when the phone has joined none.
  Future<List<WaitingChange>?> waitingToSend() async {
    final joined = await _db.auditForwarding();
    if (joined == null) return null;
    final waiting = await _sync.waitingToSend(mainServer: joined.receiver);
    return [
      for (final w in waiting)
        (
          key: w.key,
          versionId: w.versionId,
          savedAt: w.savedAt,
          savedBy: w.savedBy,
        ),
    ];
  }

  /// The changes of this phone the main server refused, kept here until
  /// they go through (fhirant `MainServerSync.refusedChanges`, #185: read
  /// from this store alone, so it answers offline). Empty when the phone
  /// has joined none.
  Future<List<RefusedChange>> refusedChanges() async {
    final joined = await _db.auditForwarding();
    if (joined == null) return const [];
    return [
      for (final r in await _sync.refusedChanges(mainServer: joined.receiver))
        (
          key: r.key,
          versionId: r.versionId,
          savedBy: r.savedBy,
          status: r.status,
          answer: r.answer,
          code: r.code,
          diagnostics: r.diagnostics,
          since: r.since,
          last: r.last,
        ),
    ];
  }

  /// This store's one sync with its main server, kept for as long as the
  /// store is open: it keeps each person's sign-in there between runs,
  /// which a new one for each run would not (fhirant #183).
  bool get _syncMade => _runLimits != null;

  /// The HTTP client of the last run started, made by fhirant when it
  /// starts one.
  _CalledOff? _runClient;

  /// Whether the last run started could not reach the main server: a
  /// request failed before any answer, or stalled. fhirant reports that
  /// only as the job's error text once a run is under way.
  bool get lastSyncUnreached => _runClient?.unreached ?? false;

  /// How long a sync lease stands unrenewed, in place of fhirant's two
  /// minutes (SyncJobs.staleAfter), for stores opened while set: a test of
  /// a take-off waiting on the lease waits this long, not two minutes.
  @visibleForTesting
  static Duration? syncLeaseStaleAfter;

  late final MainServerSync _sync = MainServerSync(
    _db,
    router: _server.createRouter().call,
    localBase: Uri.parse('http://127.0.0.1'),
    jobs: switch (syncLeaseStaleAfter) {
      final d? => SyncJobs(staleAfter: d),
      null => null,
    },
    client: (certificate) {
      final limits = _runLimits!;
      final client = _CalledOff(
        AuditForwarder.pinnedClient(certificate),
        limits.callOff,
        limits.stall,
      );
      // Only [syncWithMainServer]'s run is the one whose reach is shown.
      if (Zone.current[_syncRun] == true) _runClient = client;
      return client;
    },
  );

  /// Marks the zone [syncWithMainServer] starts its run in.
  static final Object _syncRun = Object();

  /// The call-off and stall limit of the run starting now.
  ({Future<void> callOff, Duration stall})? _runLimits;

  /// Records a sync's end with [mainServer]: with no [error], or why it
  /// failed. syncState reads the try's time and error from here; when it
  /// last completed comes from fhirant itself (`lastCompleted`).
  /// The unsaved forms of patients it took off this phone go too.
  Future<void> recordSync(String mainServer, {String? error}) async {
    await _db.recordRecordsUpload(mainServer, error: error);
    try {
      await _deleteUnsavedOfTheGone();
    } on Object catch (e, s) {
      // The sync's end is told all the same: one that failed here was left
      // showing "Sending". The next sync's end tries again.
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: e,
          stack: s,
          library: 'scarab unsaved forms',
        ),
      );
    }
  }

  /// fhirant's own server over this store, whose request handling the
  /// sync's side here runs through, in this process with no port open
  /// (MainServerSync's `LocalEndpoint`). Made when first synced, and never
  /// started, so none of its timers run; its token secret is made for this
  /// process and signs nothing, since the sync's requests here carry who
  /// sends them in the request itself.
  late final FhirAntServer _server = FhirAntServer(
    _db,
    breachedPasswords: null,
    keepStorageFree: false,
  );

  /// Closes the database. Nothing can be read or written after.
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    // The sign-ins kept at the main server go with the session: a person
    // is synced only while signed in (Grey 2026-12-18). The store and its
    // sync are dropped at the lock anyway; this clears the tokens now
    // rather than whenever the memory is reused.
    if (_syncMade) {
      _sync
        ..forget()
        // A take-off fhirant could not make at once (a person who lost access
        // at the main server, while another sync held this store's lease)
        // waits on a timer that would run against the closed store; the next
        // sync of this store makes it instead (MainServerSync
        // cancelWaitingTakeOffs, fhirant #219).
        ..cancelWaitingTakeOffs();
    }
    // Nothing more to tell the screens.
    await _watchStop();
    await _changes.close();
    // drift's close ends its channel to the store's isolate without waiting
    // for what was asked through it: a read sent just before failed with
    // "Channel was closed" in 239 of 27,970 closes on a quiet machine and
    // 4,462 of 6,598 on a loaded one (2026-12-31).
    // Only the main server's address, the counts behind [changes] and the
    // unsaved forms are waited for; any other read not awaited can still
    // fail this way.
    await Future.wait(_unanswered.toList());
    // Counted as open until its close returns, so a test that sees the
    // count drop knows the close has finished (review of #27, fourth round).
    try {
      await _db.close();
    } finally {
      openNow--;
    }
  }

  bool _closed = false;
}

/// [inner], with every request called off when [trigger] completes
/// (package:http's AbortableRequest: the IO client aborts the connection
/// and throws `RequestAbortedException`, a `ClientException`).
class _Deadline extends http.BaseClient {
  _Deadline(this.inner, this.trigger);

  final http.Client inner;
  final Future<void> trigger;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    if (request is! http.Request) {
      throw ArgumentError.value(request, 'request', 'only whole requests');
    }
    return inner.send(
      http.AbortableRequest(request.method, request.url, abortTrigger: trigger)
        ..headers.addAll(request.headers)
        ..followRedirects = request.followRedirects
        ..bodyBytes = request.bodyBytes,
    );
  }

  @override
  void close() => inner.close();
}

/// [inner], with each request called off when [callOff] completes, or when
/// it stalls: no answer within [stall] plus the time its body takes at
/// [_slowest] bytes a second, or no more of the answer for [stall] once it
/// has begun (package:http's AbortableRequest: the IO client aborts the
/// connection, and the answer's body too once it has begun). A request
/// made after the call-off is refused before it opens a connection. A
/// stalled request fails saying so; one called off, with
/// `RequestAbortedException`. Both are `ClientException`s.
///
/// The call-off reaches a request only once its connection is open
/// (io_client.dart); opening one, TLS handshake included, has fhirant's
/// 20 s limit (AuditForwarder.pinnedClient).
class _CalledOff extends http.BaseClient {
  _CalledOff(this.inner, Future<void> callOff, this.stall) {
    unawaited(
      callOff.then((_) {
        _calledOff = true;
        for (final end in [..._open]) {
          end();
        }
      }),
    );
  }

  final http.Client inner;
  final Duration stall;

  /// The slowest link a body is given time for: 2 KB a second (16 kbit/s).
  /// Unmeasured: the field's links have not been measured.
  static const _slowest = 2000;

  var _calledOff = false;
  final _open = <void Function()>{};

  /// Whether a request of this run failed before the main server answered
  /// it, or stalled with no more of its answer, other than by the call-off:
  /// the main server could not be reached (Lock's "The main server is not
  /// answering").
  bool unreached = false;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    if (request is! http.Request) {
      throw ArgumentError.value(request, 'request', 'only whole requests');
    }
    if (_calledOff) throw http.RequestAbortedException(request.url);
    final abort = Completer<void>();
    var stalled = false;
    Timer? timer;
    void end() {
      timer?.cancel();
      if (!abort.isCompleted) abort.complete();
    }

    void waitAtMost(Duration d) {
      timer?.cancel();
      timer = Timer(d, () {
        stalled = true;
        end();
      });
    }

    void finish() {
      timer?.cancel();
      _open.remove(end);
    }

    Object why(Object e) => stalled && e is http.RequestAbortedException
        ? http.ClientException(
            'The main server stopped answering (nothing for '
            '${stall.inSeconds} s)',
            request.url,
          )
        : e;

    _open.add(end);
    final body = request.bodyBytes;
    waitAtMost(stall + Duration(milliseconds: body.length * 1000 ~/ _slowest));
    final http.StreamedResponse response;
    try {
      response = await inner.send(
        http.AbortableRequest(
            request.method,
            request.url,
            abortTrigger: abort.future,
          )
          ..headers.addAll(request.headers)
          ..followRedirects = request.followRedirects
          ..bodyBytes = body,
      );
    } catch (e, t) {
      finish();
      if (!_calledOff || stalled) unreached = true;
      Error.throwWithStackTrace(why(e), t);
    }
    waitAtMost(stall);
    return http.StreamedResponse(
      response.stream.transform(
        StreamTransformer.fromHandlers(
          handleData: (data, sink) {
            waitAtMost(stall);
            sink.add(data);
          },
          handleError: (error, trace, sink) {
            finish();
            if (stalled) unreached = true;
            sink.addError(why(error), trace);
          },
          handleDone: (sink) {
            finish();
            sink.close();
          },
        ),
      ),
      response.statusCode,
      contentLength: response.contentLength,
      request: response.request,
      headers: response.headers,
      isRedirect: response.isRedirect,
      persistentConnection: response.persistentConnection,
      reasonPhrase: response.reasonPhrase,
    );
  }

  @override
  void close() => inner.close();
}

/// The record as the person signed in sees it: every read and write a
/// screen makes, checked against [access] (ACCESS-ROLES.md, "Enforced").
///
/// Each call is checked before it reaches the store, and every resource it
/// returns is checked too, since a search can bring back other types
/// (`_include`, `_revinclude`). A refused call throws [AccessRefused]; a
/// refused resource in a search result is left out. Either way [onRefused]
/// is told, so the refusal is logged: IHE BALP, "Authorization failures
/// should follow FHIR core Access Denied", and a failure entry "may follow
/// this pattern, but would not be a successful outcome" (`ihe.iti.balp`,
/// StructureDefinition-IHE.BasicAudit.PatientRead.json, read 2026-12-13).
class FhirStore {
  FhirStore({
    required this._device,
    required this.personId,
    required this.access,
    required this.onRefused,
    this.afterWrite,
  });

  final DeviceStore _device;

  /// The store under the checks, for a test that stands in for a sync
  /// (which writes there, unchecked): a signed note a sync takes off the
  /// phone is gone, though no person may delete one.
  @visibleForTesting
  DeviceStore get deviceForTesting => _device;

  /// Told after each write here goes through: the session sends it to the
  /// main server then (Scarab SYNC-PLAN.md S3: a sync after each save).
  final void Function()? afterWrite;

  Future<T> _write<T>(Future<T> Function() write) async {
    final done = await _device.savedBy(personId, write);
    afterWrite?.call();
    return done;
  }

  /// The person signed in (`DeviceAccount.personId`): every write here is
  /// recorded as saved by them ([DeviceStore.savedBy]).
  final String personId;

  /// What the person signed in may do. Set only where the store is made,
  /// by the session: a screen never holds the unchecked store to make
  /// another (`store_boundary_test`).
  final Access access;

  /// Told of each refusal, before the call fails or the resource is left
  /// out.
  final void Function(AccessRefused refusal) onRefused;

  /// The resource types whose records changed, after each committed write:
  /// see [DeviceStore.changes].
  Stream<Set<String>> get changes => _device.changes;

  /// The resource of [resourceType] with [id], or null when there is none.
  Future<Resource?> read({
    required String resourceType,
    required String id,
  }) async {
    _check(Interaction.read, resourceType, id);
    noteRead(resourceType, '$resourceType/$id');
    final found = await _device.read(resourceType: resourceType, id: id);
    if (found != null) _check(Interaction.read, _typeOf(found), id);
    noteFound(found == null ? const [] : [found]);
    return found;
  }

  /// Every version of the record of [resourceType] with [id], oldest
  /// first: a signed note's earlier versions stay readable. Checked as
  /// [read] is.
  Future<List<Resource>> history({
    required String resourceType,
    required String id,
  }) async {
    _check(Interaction.read, resourceType, id);
    noteRead(resourceType, '$resourceType/$id (every version)');
    final found = await _device.history(resourceType: resourceType, id: id);
    noteFound(found);
    return found;
  }

  /// Who saved each version of the record of [resourceType] with [id]:
  /// version id to person id (`DeviceAccount.personId`), for a page that
  /// says who changed an entry. Empty when there is no such record, and
  /// for a record that was deleted (whose versions [history] still
  /// gives); a version nobody is recorded as saving is left out.
  ///
  /// Checked as [read] is, by the same two checks: the person may read
  /// [resourceType], and may read the record held under that id. Who
  /// saved a record is not told to a person who may not read the record.
  /// A person id is not a name: the name shown is read from that person's
  /// Practitioner record, never made from the id.
  Future<Map<String, String>> savers({
    required String resourceType,
    required String id,
  }) async {
    _check(Interaction.read, resourceType, id);
    noteRead(resourceType, '$resourceType/$id (who saved each version)');
    final found = await _device.read(resourceType: resourceType, id: id);
    if (found == null) return const {};
    _check(Interaction.read, _typeOf(found), id);
    final key = '$resourceType/$id';
    return (await _device.versionSavers([key]))[key] ?? const {};
  }

  /// The resources of [resourceType] matching [parameters], less any the
  /// person may not see.
  ///
  /// [parameters] are FHIR search parameters as a client would send them,
  /// name to values (R4B search.html): repeated names AND, a comma inside a
  /// value ORs. [sort] takes `_sort` keys (`-date`); [count] is `_count`.
  Future<List<Resource>> search({
    required String resourceType,
    Map<String, List<String>> parameters = const {},
    List<String>? sort,
    int? count,
  }) async {
    _check(Interaction.search, resourceType, null, parameters);
    noteRead(resourceType, '$resourceType?$parameters $sort $count');
    final found = await _device.search(
      resourceType: resourceType,
      parameters: parameters,
      sort: sort,
      count: count,
    );
    final shown = <Resource>[];
    for (final r in found) {
      if (access.allows(Interaction.search, _typeOf(r))) {
        shown.add(r);
      } else {
        onRefused(
          AccessRefused(Interaction.search, _typeOf(r), id: r.id?.valueString),
        );
      }
    }
    noteFound(shown);
    return shown;
  }

  /// The stored text of every current [resourceType] resource, for a
  /// reader that decodes them away from the main thread: reading 20,000
  /// patients through [search], decoded there, took 1,847 ms, the screen
  /// frozen meanwhile (laptop, profile build,
  /// tool/timing/patient_list_scale_linux_before_2026-12-25.tsv). Whole type only: no search parameters, sort
  /// or count, so nobody takes it for filtered. In no set order.
  ///
  /// Checked as [search] is: the person may search [resourceType], or the
  /// call is refused and reported. [search] also checks each record it
  /// returns, because a search may bring back other types (`_include`);
  /// every record here is of [resourceType], so that check is this one.
  /// The reader reports what it decoded to a watched read with
  /// [noteFoundLines], line by line as [foundLine] writes them, as
  /// [search] does with [noteFound]. The text is patient data: it is
  /// never logged.
  Future<List<String>> searchText(String resourceType) async {
    _check(Interaction.search, resourceType, null, const {});
    noteRead(resourceType, '$resourceType (whole type, as text)');
    return _device.searchText(resourceType);
  }

  // Each call is async, so a refusal is a failed future, never a throw
  // before the future exists.

  /// Stores [resource] as a new record and returns it as stored. See
  /// [DeviceStore.create].
  Future<Resource> create(Resource resource) async {
    _check(Interaction.create, _typeOf(resource), resource.id?.valueString);
    await _checkLinks(Interaction.create, resource);
    await _checkContent(resource, const []);
    await _checkSigned(Interaction.create, resource, const []);
    return _write(() => _device.create(resource));
  }

  /// Stores new [records], each with its own id, all in one transaction:
  /// every one or none (a patient is never left half registered). Each is
  /// checked first; false when the store already holds one of the ids.
  Future<bool> createAll(List<Resource> records) async {
    for (final r in records) {
      if (r.id?.valueString == null) {
        throw ArgumentError.value(r, 'records', 'has no id');
      }
      _check(Interaction.create, _typeOf(r), r.id?.valueString);
      await _checkLinks(Interaction.create, r);
      await _checkContent(r, records);
      await _checkSigned(Interaction.create, r, records);
    }
    return _write(() => _device.addAllUnlessHeld(records));
  }

  /// Stores [update] as the next versions of their records and [create]
  /// as new records, all in one transaction: every one or none (a note is
  /// never signed without the record of what was copied into it). Each is
  /// checked first, a record in [create] against the others as this write
  /// leaves them; false when the store already holds one of [create].
  /// [forgetUnsaved] names the person's own unsaved form the records came
  /// from, forgotten with the save. See [DeviceStore.writeTogether].
  Future<bool> writeTogether({
    List<Resource> update = const [],
    List<Resource> create = const [],
    Map<String, String> ifVersions = const {},
    ({String patientId, String kind})? forgetUnsaved,
  }) async {
    final batch = [...update, ...create];
    for (final r in update) {
      _check(Interaction.update, _typeOf(r), r.id?.valueString);
      await _checkLinks(Interaction.update, r);
      await _checkSigned(Interaction.update, r, batch);
    }
    for (final r in create) {
      if (r.id?.valueString == null) {
        throw ArgumentError.value(r, 'create', 'has no id');
      }
      _check(Interaction.create, _typeOf(r), r.id?.valueString);
      await _checkLinks(Interaction.create, r);
      await _checkContent(r, batch);
      await _checkSigned(Interaction.create, r, batch);
    }
    return _write(
      () => _device.writeTogether(
        update: update,
        create: create,
        ifVersions: ifVersions,
        forgetUnsaved: forgetUnsaved == null
            ? null
            : (
                personId: personId,
                patientId: forgetUnsaved.patientId,
                kind: forgetUnsaved.kind,
              ),
      ),
    );
  }

  /// Stores [resource] as the next version of the record with its id. See
  /// [DeviceStore.update], and for [ifVersion].
  Future<Resource> update(Resource resource, {String? ifVersion}) async {
    _check(Interaction.update, _typeOf(resource), resource.id?.valueString);
    await _checkLinks(Interaction.update, resource);
    await _checkSigned(Interaction.update, resource, const []);
    return _write(() => _device.update(resource, ifVersion: ifVersion));
  }

  /// Deletes the record; its versions stay in history. False when there was
  /// nothing to delete. See [DeviceStore.delete] for [ifVersion].
  Future<bool> delete({
    required String resourceType,
    required String id,
    String? ifVersion,
  }) async {
    _check(Interaction.delete, resourceType, id);
    if (resourceType == 'DocumentReference') {
      await _checkSigned(Interaction.delete, null, const [], id: id);
    }
    return _write(
      () => _device.delete(
        resourceType: resourceType,
        id: id,
        ifVersion: ifVersion,
      ),
    );
  }

  /// Keeps what the person typed in a form about [patientId] and has not
  /// saved, in place of what they last left there: for a form the lock
  /// would otherwise empty. [kind] names the form, and [resourceType] the
  /// record it would save, which the person has to be allowed to create.
  ///
  /// Theirs alone, on this phone alone: kept for the person signed in, read
  /// back only for them, never synced, never a record (Grey 2027-01-01).
  /// See [DeviceStore.saveUnsaved].
  ///
  /// [patientId] is a patient on this phone: what is kept about any other
  /// goes when the next sync ends ([DeviceStore.recordSync]).
  ///
  /// Calls land in the order they are made. One made before the store
  /// closes is finished first, and the store closes a little after the
  /// session locks; one made after fails and keeps nothing. So a form
  /// keeps what is typed as it is typed: its dispose can come too late.
  Future<void> saveUnsaved({
    required String patientId,
    required String kind,
    required String resourceType,
    required Map<String, dynamic> json,
  }) async {
    _check(Interaction.create, resourceType, null);
    await _device.saveUnsaved(
      personId: personId,
      patientId: patientId,
      kind: kind,
      json: json,
    );
  }

  /// What the person last left in the form, and when; null when nothing.
  /// See [saveUnsaved].
  Future<({Map<String, dynamic> json, DateTime typedAt})?> readUnsaved({
    required String patientId,
    required String kind,
    required String resourceType,
  }) async {
    _check(Interaction.create, resourceType, null);
    return _device.readUnsaved(
      personId: personId,
      patientId: patientId,
      kind: kind,
    );
  }

  /// Forgets what the person left in the form: once it is saved as a
  /// record, or thrown away. Their own, so allowed whatever their role.
  Future<void> deleteUnsaved({
    required String patientId,
    required String kind,
  }) => _device.deleteUnsaved(
    personId: personId,
    patientId: patientId,
    kind: kind,
  );

  /// Whether the person may [interaction] on [resourceType]: for a
  /// caller that logs what is asked before asking (the patient search).
  bool allows(Interaction interaction, String resourceType) =>
      access.allows(interaction, resourceType);

  void _check(
    Interaction interaction,
    String resourceType,
    String? id, [
    Map<String, List<String>>? parameters,
  ]) {
    if (access.allows(interaction, resourceType)) return;
    final refusal = AccessRefused(
      interaction,
      resourceType,
      id: id,
      parameters: parameters,
    );
    onRefused(refusal);
    throw refusal;
  }

  /// Refuses a Patient whose links ([Patient.link]: replaced-by, replaces,
  /// refer, seealso) are not those already stored: linking or unlinking
  /// patients is a merge, done only by an administrator of the main server
  /// (fhirant #214, Grey 2026-12-26), never on a phone, whatever the role.
  Future<void> _checkLinks(Interaction interaction, Resource r) async {
    if (r is! Patient) return;
    final id = r.id?.valueString;
    final before = id == null
        ? null
        : await _device.read(resourceType: 'Patient', id: id);
    final had = before is Patient ? before.link : null;
    if (_linksOf(had) == _linksOf(r.link)) return;
    final refusal = AccessRefused(
      interaction,
      'Patient',
      id: id,
      element: 'Patient.link',
    );
    onRefused(refusal);
    throw refusal;
  }

  /// Refuses a Provenance that is not the record of the notes copied from
  /// into a note the person signed (copied_from_rule.dart), each note read
  /// as [batch] leaves it, else as stored, or one whose id is held: a
  /// store's create saves the next version of a record it holds, and the
  /// main server refuses a change to one ("made once and never changed",
  /// fhirant #227). Only a create reaches here: no role may change or
  /// delete a Provenance (access.dart).
  Future<void> _checkContent(Resource r, List<Resource> batch) async {
    if (r is! Provenance) return;
    final id = r.id?.valueString;
    final held =
        id != null &&
        await _device.read(resourceType: 'Provenance', id: id) != null;
    final reason = held
        ? 'A Provenance is made once and never changed or made again.'
        : await copiedFromRefusal(
            r,
            isOwn: await _isOwn(),
            find: (reference) => _asLeft(reference, batch),
          );
    if (reason == null) return;
    final refusal = AccessRefused(
      Interaction.create,
      'Provenance',
      id: r.id?.valueString,
      reason: reason,
    );
    onRefused(refusal);
    throw refusal;
  }

  /// Refuses a new note, a change to a stored one, or a delete ([next]
  /// null, by [id]), that signed_note_rule.dart does not allow. A create
  /// reaches here too: a store's create of a held id saves its next
  /// version. Only a DocumentReference is checked.
  Future<void> _checkSigned(
    Interaction interaction,
    Resource? next,
    List<Resource> batch, {
    String? id,
  }) async {
    if (next != null && next is! DocumentReference) return;
    final noteId = next?.id?.valueString ?? id;
    Resource? held;
    if (noteId != null) {
      held = await _device.read(resourceType: 'DocumentReference', id: noteId);
      // As the records before it in the same write leave it.
      for (final b in batch.takeWhile((b) => !identical(b, next))) {
        if (b is DocumentReference && b.id?.valueString == noteId) held = b;
      }
    }
    final reason = await signedNoteRefusal(
      held is DocumentReference ? held : null,
      next as DocumentReference?,
      isOwn: await _isOwn(),
      find: (reference) => _asLeft(reference, batch),
      versions: (id) async => [
        for (final v in await _device.history(
          resourceType: 'DocumentReference',
          id: id,
        ))
          if (v is DocumentReference) v,
      ],
      replacing: (id) async => [
        for (final n in {
          for (final n in [
            ...await _device.search(
              resourceType: 'DocumentReference',
              parameters: {
                'relatesto': ['DocumentReference/$id'],
              },
            ),
            ...batch,
          ])
            if (n is DocumentReference) n.id?.valueString: n,
        }.values)
          if ((n.relatesTo ?? const <DocumentReferenceRelatesTo>[]).any(
            (r) =>
                r.code.valueString == 'replaces' &&
                r.target.reference?.valueString == 'DocumentReference/$id',
          ))
            n,
      ],
    );
    if (reason == null) return;
    final refusal = AccessRefused(
      interaction,
      'DocumentReference',
      id: noteId,
      reason: reason,
    );
    onRefused(refusal);
    throw refusal;
  }

  /// The record [reference] (`Type/id`) names as the write of [batch]
  /// leaves it, or as stored.
  Future<Resource?> _asLeft(String reference, List<Resource> batch) async {
    for (final b in batch.reversed) {
      if ('${_typeOf(b)}/${b.id?.valueString}' == reference) return b;
    }
    final parts = reference.split('/');
    return _device.read(resourceType: parts[0], id: parts[1]);
  }

  /// Tells a reference to the person's own Practitioner: the one record
  /// kept at their person id ([PersonId.practitionerId]), on every phone
  /// and on the main server, which takes a Practitioner carrying a person
  /// id at no other (fhirant #230, `staffRecordIdRefusal`). An identifier
  /// beside the reference is their person id, which the session puts on
  /// the record when it lacks it (session.dart, `_staffRecordOf`), or
  /// another the record carries.
  Future<IsOwn> _isOwn() async {
    final id = PersonId.practitionerId(personId);
    final record = await _device.read(resourceType: 'Practitioner', id: id);
    final identifiers = {
      (PersonId.system, personId),
      if (record is Practitioner)
        for (final i in record.identifier ?? const <Identifier>[])
          (i.system?.valueString, i.value?.valueString),
    };
    bool isOwn(Reference? reference, {bool held = false}) {
      if (reference?.reference?.valueString != 'Practitioner/$id') return false;
      final beside = reference?.identifier;
      if (beside == null || held) return true;
      return beside.value?.valueString != null &&
          identifiers.contains(
            (beside.system?.valueString, beside.value?.valueString),
          );
    }

    return isOwn;
  }

  static String _linksOf(List<PatientLink>? links) =>
      (links ?? const <PatientLink>[]).map((l) => l.toJsonString()).join('\n');

  static String _typeOf(Resource r) => r.resourceType.toString();
}
