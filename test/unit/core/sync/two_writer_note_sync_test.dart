import 'package:fhir_r4/fhir_r4.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scarab/core/security/session.dart';
import 'package:scarab/core/security/sign_in_audit.dart';
import 'package:scarab/features/chart/note_writer.dart';

import '../../../helpers/helpers.dart';

SessionController _ctl(ProviderContainer c) => c.read(sessionProvider.notifier);

SessionUnlocked _in(ProviderContainer c) =>
    c.read(sessionProvider) as SessionUnlocked;

ProgressNote _pane(AuditPerson author, String id, String words) => ProgressNote(
  id: id,
  patientId: 'p1',
  author: author,
  names: const ['Interval history', 'Physical exam', 'Assessment & plan'],
  parts: [words, '', ''],
  language: 'en',
);

List<String> _authors(Resource? r) => [
  for (final a in (r! as DocumentReference).author ?? const <Reference>[])
    a.reference?.valueString ?? '',
];

/// A draft two people on one phone both write (hipaa-program
/// REQUEST-scarab items 16 and 17; first measured by the HIPAA session
/// 2026-12-28). Each save is made as the note pane makes it: the stored
/// draft read, ProgressNote.record over it, the store's update.
void main() {
  late MainServerRig main;

  setUp(() async => main = await MainServerRig.start(authMaxRequests: 1000));
  tearDown(() => main.stop());

  Future<DocumentReference?> onMain() async =>
      await main.db.getResource(R4ResourceType.DocumentReference, 'shared')
          as DocumentReference?;

  test('each keeps the other named and can still open it; a change by the '
      'one not yet approved holds the signed note and its copied-from '
      'record back until they are, then all of it goes up', () async {
    final rig = await SessionRig.create();
    final c = rig.container();
    await _ctl(c).start();
    await _ctl(c).createFirstAccount(
      work: clinicianWork,
      name: 'Achieng',
      pin: goodPin,
    );
    await _ctl(c).recoveryCodeRecorded();
    await _ctl(c).joinMainServer(confirmPin: goodPin, await main.invitation());
    await _ctl(c).syncIdle();
    final achieng = _in(c).account;
    final okello = await _ctl(c).addAccount(
      confirmPin: goodPin,
      work: clinicianWork,
      name: 'Okello',
      pin: otherPin,
    );
    await main.approve(achieng.personId, canAddPeople: true);
    final her = AuditPerson.of(achieng);
    final his = AuditPerson.of(okello);
    final both = [
      'Practitioner/${achieng.practitionerId}',
      'Practitioner/${okello.practitionerId}',
    ];
    final at = DateTime.now();
    var store = _in(c).store;
    await store.createAll([
      Patient(
        id: FhirId('p1'),
        name: [HumanName(family: FhirString('A'))],
      ),
      _pane(her, 'source', 'An older note.').record(at, signed: true),
      _pane(
        her,
        'shared',
        'Achieng wrote this.',
      ).record(at).copyWith(author: [her.reference, his.reference]),
    ]);
    await _ctl(c).syncIdle();
    expect(_authors(await onMain()), both);
    await _ctl(c).lock();

    // Okello, not yet approved at the main server, opens it and saves.
    await _ctl(c).unlock(accountId: okello.id, pin: otherPin);
    await _ctl(c).changeOwnPin(confirmPin: otherPin, '630174');
    store = _in(c).store;
    final found = await findDraft(store, 'p1', his);
    expect(found?.id?.valueString, 'shared');
    final saved = await store.update(
      _pane(his, 'shared', 'Okello added this.').record(at, held: found),
    );
    expect(_authors(saved), both);
    await _ctl(c).syncIdle();
    expect(_ctl(c).syncStatus!.value.toSend.map((v) => v.key), [
      'DocumentReference/shared',
    ]);
    await _ctl(c).lock();

    // Achieng still finds it, and signs it with words copied from the
    // older note.
    await _ctl(c).unlock(accountId: achieng.id, pin: goodPin);
    store = _in(c).store;
    final hers = await findDraft(store, 'p1', her);
    expect(hers?.id?.valueString, 'shared');
    final signing = _pane(her, 'shared', 'Okello added this. Agreed.');
    expect(
      await store.writeTogether(
        update: [signing.record(at, signed: true, held: hers)],
        create: [
          signing.copiedFrom(at, provenanceId: 'copied', sources: ['source']),
        ],
      ),
      isTrue,
    );
    await _ctl(c).syncNow();
    // Her signed version waits behind his; the record went first and the
    // main server refused it. Both are still on the phone to send.
    var status = _ctl(c).syncStatus!.value;
    expect(status.refused.map((r) => (r.key, r.status)), [
      ('Provenance/copied', 403),
    ]);
    expect(status.toSend.map((v) => v.key), [
      'DocumentReference/shared',
      'DocumentReference/shared',
      'Provenance/copied',
    ]);
    expect((await onMain())!.docStatus?.valueString, 'preliminary');
    expect(
      await main.db.getResource(R4ResourceType.Provenance, 'copied'),
      isNull,
    );
    await _ctl(c).lock();

    // He is approved and syncs; then she does.
    await _ctl(c).unlock(accountId: okello.id, pin: '630174');
    await _ctl(c).syncIdle();
    await main.approve(okello.personId);
    await _ctl(c).syncNow();
    await _ctl(c).lock();
    await _ctl(c).unlock(accountId: achieng.id, pin: goodPin);
    await _ctl(c).syncIdle();
    await _ctl(c).syncNow();

    status = _ctl(c).syncStatus!.value;
    expect(status.refused, isEmpty);
    expect(status.toSend, isEmpty);
    final up = (await onMain())!;
    expect(up.docStatus?.valueString, 'final');
    expect(_authors(up), both);
    expect(up.authenticator?.reference?.valueString, both.first);
    expect(
      await main.db.getResource(R4ResourceType.Provenance, 'copied'),
      isNotNull,
    );
    expect(
      (await main.savers('DocumentReference/shared')).values.toList(),
      [achieng.personId, okello.personId, achieng.personId],
    );
  });
}
