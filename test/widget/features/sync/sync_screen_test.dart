// The sync words, the refused banner and the Sync page (UI-EVIDENCE §16,
// §16a), in the whole app against a real fhirant main server in this
// process: no words before the phone joins one; "Not synced" with why
// while a change waits; a refused change gets the banner, our words for
// why, the main server's own answer only under Details, and Try again;
// "Synced" once everything is up; each page shown names its patients in
// the log.

import 'dart:async';
import 'dart:io';

import 'package:fhir_r4/fhir_r4.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scarab/app.dart';
import 'package:scarab/core/security/chart_audit.dart';
import 'package:scarab/core/security/session.dart';
import 'package:scarab/features/patient_list_hub/screens/patient_list_hub_screen.dart';
import 'package:scarab/features/sync/screens/sync_screen.dart';

import '../../../helpers/helpers.dart';

Future<void> _until(WidgetTester tester, Finder finder) async {
  for (var i = 0; i < 1500; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump(const Duration(milliseconds: 20));
    if (finder.evaluate().isNotEmpty) return;
  }
  fail('Never showed: $finder');
}

/// Lets a page transition finish: a tap during one lands on the page
/// going away.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 40; i++) {
    await tester.pump(const Duration(milliseconds: 20));
  }
}

Future<T> _wait<T>(WidgetTester tester, Future<T> future) async {
  var done = false;
  late T value;
  Object? error;
  unawaited(
    future.then(
      (v) {
        value = v;
        done = true;
      },
      onError: (Object e) {
        error = e;
        done = true;
      },
    ),
  );
  for (var i = 0; i < 3000 && !done; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump(const Duration(milliseconds: 20));
  }
  if (!done) fail('Never finished');
  // ignore: only_throw_errors
  if (error != null) throw error!;
  return value;
}

Future<void> _typePin(WidgetTester tester, String pin) async {
  for (final d in [...pin.split(''), 'OK']) {
    final key = find.byKey(ValueKey('pin-key-$d'));
    await tester.ensureVisible(key);
    await tester.tap(key);
    await tester.pump();
  }
}

Patient _patient(String id) => Patient(
  id: FhirString(id),
  name: [HumanName(family: FhirString('Akello'))],
);

void main() {
  // flutter_test answers every HTTP request 400 without sending it; this
  // test talks to a real main server in this process.
  TestWidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = null;

  late SessionRig rig;
  late MainServerRig main;

  /// Achieng signed in on a new phone; nothing joined yet.
  Future<ProviderContainer> setUpPhone(WidgetTester tester) async {
    rig = (await tester.runAsync(SessionRig.create))!;
    main = (await tester.runAsync(MainServerRig.start))!;
    addTearDown(() => tester.runAsync(main.stop));
    await tester.pumpWidget(
      ProviderScope(
        overrides: rig.overrides().cast(),
        child: const ScarabApp(),
      ),
    );
    await _until(tester, find.text('Set up this device'));
    await enterName(tester, 'Achieng');
    await _typePin(tester, goodPin);
    await _typePin(tester, goodPin);
    await recordRecoveryCode(tester);
    await _until(tester, find.byType(PatientListHubScreen));
    return ProviderScope.containerOf(
      tester.element(find.byType(PatientListHubScreen)),
    );
  }

  SessionController ctl(ProviderContainer c) =>
      c.read(sessionProvider.notifier);
  SessionUnlocked open(ProviderContainer c) =>
      c.read(sessionProvider) as SessionUnlocked;

  testWidgets('waiting, refused, then synced: the words, the banner and '
      'the page each say it', (tester) async {
    final c = await setUpPhone(tester);
    // Joined to no main server: nothing synced, nothing said.
    expect(find.byKey(const ValueKey('sync-line')), findsNothing);
    expect(find.byKey(const ValueKey('refused-banner')), findsNothing);

    final code = (await tester.runAsync(main.invitation))!;
    await _wait(tester, ctl(c).joinMainServer(code));
    await _wait(tester, ctl(c).syncIdle());
    await _wait(tester, open(c).store.create(_patient('p1')));
    await _wait(tester, ctl(c).syncIdle());

    // Not approved there: it waits, and the words say not synced.
    await _until(tester, find.byKey(const ValueKey('sync-line')));
    expect(find.textContaining('Not synced'), findsOneWidget);
    expect(find.byKey(const ValueKey('refused-banner')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('sync-line')));
    await tester.pump();
    await _until(tester, find.byType(SyncScreen));
    await _settle(tester);
    await _until(tester, find.text('Registration, Akello'));
    expect(
      find.textContaining('The main server has not approved you yet.'),
      findsOneWidget,
    );
    expect(find.textContaining('Saved'), findsWidgets);
    expect(find.textContaining('by you'), findsWidgets);
    expect(find.textContaining('Refused by'), findsNothing);
    await tester.pageBack();
    await _until(tester, find.byType(PatientListHubScreen));
    await _settle(tester);

    // Approved with a role that may not save it: refused.
    final me = open(c).account.personId;
    await tester.runAsync(() => main.approve(me, role: 'readonly'));
    await tester.tap(find.byKey(const ValueKey('sync-line')));
    await tester.pump();
    await _until(tester, find.byType(SyncScreen));
    await _settle(tester);
    await tester.tap(find.byKey(const ValueKey('sync-now')));
    await tester.pump();
    await _wait(tester, ctl(c).syncIdle());
    await _until(tester, find.textContaining('Refused by the main server'));
    // Hers: the patient, and her own Practitioner record.
    final refused = ctl(c).syncStatus!.value.refused;
    expect(refused, hasLength(2));
    final refusal = refused.singleWhere((r) => r.key == 'Patient/p1');
    final card = find.byKey(
      ValueKey('refused-Patient/p1/${refusal.versionId}'),
    );
    expect(card, findsOneWidget);
    expect(
      find.descendant(of: card, matching: find.text('Registration, Akello')),
      findsOneWidget,
    );
    // Listed once, as refused: not again among the waiting.
    expect(find.text('Registration, Akello'), findsOneWidget);
    expect(
      find.descendant(
        of: card,
        matching: find.text(
          refusal.status == 403
              ? 'The main server does not let the person who saved it '
                    'make this change.'
              : 'The main server did not take it.',
        ),
      ),
      findsOneWidget,
      reason: 'status ${refusal.status}',
    );
    // The main server's own answer only under Details.
    final answer = find.textContaining("The main server's answer");
    expect(answer, findsNothing);
    await tester.tap(find.descendant(of: card, matching: find.text('Details')));
    await tester.pump();
    expect(answer, findsOneWidget);
    expect(
      find.textContaining('(${refusal.status}): ${refusal.answer}'),
      findsOneWidget,
    );

    // The banner on Patients says it too, and Review opens the page.
    await tester.pageBack();
    await _until(tester, find.byType(PatientListHubScreen));
    await _settle(tester);
    await _until(tester, find.byKey(const ValueKey('refused-banner')));
    expect(
      find.textContaining('The main server refused 2 changes.'),
      findsOneWidget,
    );
    await tester.tap(find.text('Review'));
    await tester.pump();
    await _until(tester, find.byType(SyncScreen));
    await _settle(tester);

    // Approved to save it: Try again sends it, and all is synced.
    await _until(tester, card);
    await tester.runAsync(() => main.setRole(me, 'clinician'));
    await tester.tap(
      find.descendant(of: card, matching: find.text('Try again')),
    );
    await tester.pump();
    await _wait(tester, ctl(c).syncIdle());
    await _until(tester, find.textContaining('Synced'));
    expect(find.text('Nothing waiting to send.'), findsOneWidget);
    final above = await tester.runAsync(
      () => main.db.getResource(R4ResourceType.Patient, 'p1'),
    );
    expect(above, isNotNull);
    await tester.pageBack();
    await _until(tester, find.byType(PatientListHubScreen));
    await _until(tester, find.textContaining('Synced'));
    expect(find.byKey(const ValueKey('refused-banner')), findsNothing);

    // Each page shown that named Akello is in the log, as the Sync page.
    final log = (await tester.runAsync(
      () => open(c).deviceStore.search(resourceType: 'AuditEvent'),
    ))!.cast<AuditEvent>();
    final syncViews = [
      for (final e in log)
        for (final en in e.entity ?? <AuditEventEntity>[])
          if ((en.detail ?? []).any(
                (d) =>
                    d.type.valueString == ChartAudit.pageDetailType &&
                    (d.valueX as FhirString).valueString == ChartAudit.syncPage,
              ) &&
              en.what?.reference?.valueString == 'Patient/p1')
            e,
    ];
    expect(syncViews.length, greaterThanOrEqualTo(2));
  });
}
