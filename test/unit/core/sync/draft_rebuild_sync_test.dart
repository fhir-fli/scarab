// A draft note saved on this phone while its main server is out of reach,
// and saved later on another device: at the next sync the later save takes
// the whole record (the settled rule for any record), and this phone's
// words are put back by parts (draft_rebuild.dart; hipaa-program
// REQUEST-scarab item 17 d; Grey 2026-12-31). Through a real fhirant main
// server in this process; the other device is a new version saved at the
// main server.
@Timeout(Duration(minutes: 2))
library;

import 'dart:async';
import 'dart:io';

import 'package:fhir_r4/fhir_r4.dart';
import 'package:fhirant_server/fhirant_server.dart' show DeviceInvitation;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scarab/core/fhir/fhir_store.dart';
import 'package:scarab/core/security/session.dart';
import 'package:scarab/core/security/sign_in_audit.dart';
import 'package:scarab/features/chart/chart_data.dart';
import 'package:scarab/features/chart/draft_rebuild.dart';
import 'package:scarab/features/chart/note_writer.dart';

import '../../../helpers/helpers.dart';

const _names = ['Interval history', 'Physical exam', 'Assessment & plan'];

SessionController _ctl(ProviderContainer c) => c.read(sessionProvider.notifier);
SessionUnlocked _in(ProviderContainer c) =>
    c.read(sessionProvider) as SessionUnlocked;

List<String> _parts(Resource? r) => r is DocumentReference
    ? ProgressNote.partsOf(noteText(r)?.text ?? '', _names)
    : const ['<no record>'];

class _Away {
  bool held = false;
}

/// A phone joined to [main] through a road that can stop answering, its
/// person approved, with a draft note "Afebrile overnight" on the phone
/// and on the main server.
class _Rig {
  _Rig(this.main, this.c, this.me, this.id, this._away);
  final MainServerRig main;
  final ProviderContainer c;
  final AuditPerson me;
  final String id;

  final _Away _away;

  /// While true the main server answers nothing: a sync ends unreached.
  bool get away => _away.held;
  set away(bool v) => _away.held = v;

  FhirStore get store => _in(c).store;

  static Future<_Rig> start(MainServerRig main, {bool rebuilds = true}) async {
    final rig = await SessionRig.create();
    final c = rig.container();
    await _ctl(c).start();
    await _ctl(c).createFirstAccount(
      work: clinicianWork,
      name: 'Achieng',
      pin: goodPin,
    );
    await _ctl(c).recoveryCodeRecorded();
    // As the app's root keeps it (app.dart).
    if (rebuilds) c.listen(draftRebuildProvider, (_, _) {});
    final account = _in(c).account;
    final away = _Away();
    final me = AuditPerson.of(account);
    // The phone reaches the main server only by this road, which closes
    // each new connection at once while the main server is away.
    final road = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(road.close);
    road.listen((phone) async {
      unawaited(phone.done.then((_) {}, onError: (_) {}));
      if (away.held) return phone.destroy();
      final to = await Socket.connect(
        InternetAddress.loopbackIPv4,
        main.server.port!,
      );
      unawaited(to.done.then((_) {}, onError: (_) {}));
      phone.listen(to.add, onDone: to.destroy, onError: (_) => to.destroy());
      to.listen(
        phone.add,
        onDone: phone.destroy,
        onError: (_) => phone.destroy(),
      );
    });
    final base = 'https://127.0.0.1:${road.port}';
    main.server.baseUrl = base;
    final code = await main.invitation();
    await _ctl(c).joinMainServer(
      confirmPin: goodPin,
      DeviceInvitation(
        mainServer: base,
        code: code.code,
        certificate: code.certificate,
      ),
    );
    final store = _in(c).store;
    final id = newRecordId();
    final r = _Rig(main, c, me, id, away);
    await _ctl(c).syncIdle();
    await main.approve(account.personId);
    await store.createAll([
      Patient(
        id: FhirId('p1'),
        name: [HumanName(family: FhirString('Akello'))],
      ),
    ]);
    await store.create(
      r
          ._note(['Afebrile overnight', '', ''])
          .record(
            DateTime.now(),
          ),
    );
    await _ctl(c).syncNow();
    await _ctl(c).syncIdle();
    await eventually(
      () async => await r.above() != null,
      reason: 'the draft never reached the main server',
    );
    return r;
  }

  ProgressNote _note(List<String> parts) => ProgressNote(
    id: id,
    patientId: 'p1',
    author: me,
    names: _names,
    parts: parts,
    language: 'en',
  );

  Future<Resource?> here() =>
      store.read(resourceType: 'DocumentReference', id: id);
  Future<Resource?> above() =>
      main.db.getResource(R4ResourceType.DocumentReference, id);

  /// Saved on this phone with the main server out of reach: the sync the
  /// save starts ends unreached, and the version waits.
  Future<void> savedHereAway(List<String> parts) async {
    away = true;
    final held = (await here())! as DocumentReference;
    await store.update(_note(parts).record(DateTime.now(), held: held));
    await _ctl(c).syncIdle().timeout(const Duration(seconds: 20));
    expect(_ctl(c).syncStatus!.value.toSend, isNotEmpty);
    expect(_parts(await above()), ['Afebrile overnight', '', '']);
  }

  /// Another device's save, later than this phone's: the main server's
  /// copy with [parts] as its words, or [signed] with them.
  Future<void> savedThere(List<String> parts, {bool signed = false}) async {
    final held = (await above())! as DocumentReference;
    await main.db.saveResource(
      _note(parts).record(DateTime.now(), held: held, signed: signed),
    );
  }

  /// The main server is back, and the phone syncs until nothing is due.
  Future<void> back() async {
    away = false;
    await _ctl(c).syncNow();
    await _ctl(c).syncIdle();
  }

  /// The phone and the main server both hold [parts] as the draft.
  Future<void> bothHold(List<String> parts) async {
    Object? seen;
    await eventually(
      () async {
        final h = _parts(await here());
        final a = _parts(await above());
        seen = 'here $h, above $a';
        return '$h' == '$parts' && '$a' == '$parts';
      },
      within: const Duration(seconds: 20),
      reason: 'never both $parts',
    ).catchError((Object e) => fail('never both $parts: last $seen'));
  }
}

void main() {
  late MainServerRig main;
  setUp(() async => main = await MainServerRig.start());
  tearDown(() => main.stop());

  test('a part saved here and another saved there: both kept, here and at '
      'the main server', () async {
    final r = await _Rig.start(main);
    await r.savedHereAway(['Afebrile overnight', '', 'Continue ceftriaxone']);
    await r.savedThere(['Afebrile overnight', 'Chest clear', '']);
    await r.back();
    await r.bothHold([
      'Afebrile overnight',
      'Chest clear',
      'Continue ceftriaxone',
    ]);
    final now = (await r.here())! as DocumentReference;
    expect(now.docStatus?.valueString, 'preliminary');
    expect(_ctl(r.c).lostDrafts!.value, isEmpty);
    // The main server still lists the clash it settled, for review.
    // (Its words, once: the two saves' dates clash too when they fall in
    // different seconds, 1 run of 8 under load, 2026-12-31.)
    expect(
      [
        for (final x in await main.db.syncClashes())
          if (x.field == 'content') x.keptFromBelow,
      ],
      [false],
    );
    // One more sync changes nothing.
    final version = now.meta?.versionId?.valueString;
    await r.back();
    expect((await r.here())!.meta?.versionId?.valueString, version);
  });

  test('without the rebuild the words saved here are in no current record '
      '(what was measured before it)', () async {
    final r = await _Rig.start(main, rebuilds: false);
    await r.savedHereAway(['Afebrile overnight', '', 'Continue ceftriaxone']);
    await r.savedThere(['Afebrile overnight', 'Chest clear', '']);
    await r.back();
    await r.bothHold(['Afebrile overnight', 'Chest clear', '']);
    // Told once, and kept until dealt with, whatever syncs follow.
    expect(_ctl(r.c).lostDrafts!.value, hasLength(1));
    await r.back();
    expect(_ctl(r.c).lostDrafts!.value, hasLength(1));
    expect(_ctl(r.c).syncStatus!.value.settled, isEmpty);
  });

  test(
    "the same part saved on both: both texts kept, this phone's first",
    () async {
      final r = await _Rig.start(main);
      await r.savedHereAway(['Afebrile overnight. Eating.', '', '']);
      await r.savedThere(['Afebrile overnight. K 3.1, replaced.', '', '']);
      await r.back();
      await r.bothHold([
        'Afebrile overnight. Eating.\nAfebrile overnight. K 3.1, replaced.',
        '',
        '',
      ]);
    },
  );

  test('two saves here before the sync: the words of both are kept', () async {
    final r = await _Rig.start(main);
    await r.savedHereAway(['Afebrile overnight', '', 'Continue ceftriaxone']);
    await r.savedHereAway([
      'Afebrile overnight. Eating.',
      '',
      'Continue ceftriaxone',
    ]);
    await r.savedThere(['Afebrile overnight', 'Chest clear', '']);
    await r.back();
    // Against the version before the first of them: against the one
    // between, "Continue ceftriaxone" would read as unchanged here and go.
    await r.bothHold([
      'Afebrile overnight. Eating.',
      'Chest clear',
      'Continue ceftriaxone',
    ]);
  });
}
