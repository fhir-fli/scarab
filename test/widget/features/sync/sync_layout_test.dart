// The Sync page and the hub's sync words and banner laid out with real
// fonts, on a phone, at 100% and 200% text, in English and Arabic: each
// state draws with nothing cut off (an overflow fails the test). With
// SCARAB_SHOTS set to a folder, each is also saved there as a picture.
// The app's theme names no Arabic face (Android adds one), so here Arabic
// letters draw as boxes: the Arabic runs check right-to-left order and
// room, not the letters' own widths (the Lock dialog test draws real
// Arabic).

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:fhir_r4/fhir_r4.dart';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/services.dart' show FontLoader;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scarab/app.dart';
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

/// Saves what is on the screen as SCARAB_SHOTS/[name].png, when set.
Future<void> _shot(WidgetTester tester, String name) async {
  final dir = Platform.environment['SCARAB_SHOTS'];
  if (dir == null) return;
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byType(RepaintBoundary).first,
  );
  final bytes = (await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 2);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    return data!.buffer.asUint8List();
  }))!;
  File('$dir/$name.png').writeAsBytesSync(bytes);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = null;

  setUpAll(() async {
    final fonts =
        '${Platform.environment['FLUTTER_ROOT']}'
        '/bin/cache/artifacts/material_fonts';
    final roboto = FontLoader('Roboto');
    for (final w in ['Regular', 'Medium', 'Bold']) {
      roboto.addFont(
        File('$fonts/Roboto-$w.ttf').readAsBytes().then(ByteData.sublistView),
      );
    }
    await roboto.load();
    final arabic = FontLoader('Noto Naskh Arabic');
    for (final w in ['Regular', 'Bold']) {
      arabic.addFont(
        File(
          'test/fonts/noto_naskh_arabic/NotoNaskhArabic-$w.ttf',
        ).readAsBytes().then(ByteData.sublistView),
      );
    }
    await arabic.load();
  });

  for (final (lang, scale) in [
    for (final lang in ['en', 'es', 'fr', 'it', 'pt', 'ar', 'ht'])
      for (final scale in [1.0, 2.0]) (lang, scale),
  ]) {
    testWidgets('$lang at ${(scale * 100).round()}% text: waiting, refused, '
        'details open, synced', (tester) async {
      tester.view.physicalSize = const Size(412, 915) * 2.625;
      tester.view.devicePixelRatio = 2.625;
      // Set up in English at 100%, as the helpers tap it; then the
      // phone's language and text size are changed to the ones shown.
      tester.platformDispatcher.localesTestValue = const [Locale('en')];
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearAllTestValues);

      // This screen's test, on the fake clock: live updates (their socket
      // and timers) are tested in session_sync_test.dart.
      final rig = (await tester.runAsync(SessionRig.create))!
        ..liveUpdates = false;
      final main = (await tester.runAsync(MainServerRig.start))!;
      addTearDown(() => tester.runAsync(main.stop));
      await tester.pumpWidget(
        ProviderScope(
          overrides: rig.overrides().cast(),
          child: const ScarabApp(),
        ),
      );
      await _until(tester, find.byKey(const ValueKey('person-name')));
      await enterName(tester, 'Achieng');
      await _typePin(tester, goodPin);
      await _typePin(tester, goodPin);
      await recordRecoveryCode(tester);
      await _until(tester, find.byType(PatientListHubScreen));
      final c = ProviderScope.containerOf(
        tester.element(find.byType(PatientListHubScreen)),
      );
      final ctl = c.read(sessionProvider.notifier);
      final code = (await tester.runAsync(main.invitation))!;
      await _wait(tester, ctl.joinMainServer(confirmPin: goodPin, code));
      final store = (c.read(sessionProvider) as SessionUnlocked).store;
      await _wait(
        tester,
        store.create(
          Patient(
            id: FhirString('p1'),
            name: [
              HumanName(
                given: [FhirString('Grace')],
                family: FhirString('Akello'),
              ),
            ],
          ),
        ),
      );
      await _wait(tester, ctl.syncIdle());
      tester.platformDispatcher.localesTestValue = [Locale(lang)];
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      await _settle(tester);
      final tag = '$lang-${(scale * 100).round()}';
      await _settle(tester);
      await _shot(tester, '$tag-1-hub-waiting');

      await tester.tap(find.byKey(const ValueKey('sync-line')));
      await tester.pump();
      await _until(tester, find.byType(SyncScreen));
      await _settle(tester);
      await _until(tester, find.byType(ListTile));
      await _shot(tester, '$tag-2-page-waiting');

      final me = (c.read(sessionProvider) as SessionUnlocked).account.personId;
      await tester.runAsync(() => main.approve(me, role: 'readonly'));
      await _wait(tester, ctl.syncNow());
      await _until(tester, find.byType(Card));
      await _settle(tester);
      await _shot(tester, '$tag-3-page-refused');
      final details = find
          .descendant(
            of: find.byType(Card).first,
            matching: find.byType(TextButton),
          )
          .last;
      await tester.ensureVisible(details);
      await tester.tap(details);
      await _settle(tester);
      await _shot(tester, '$tag-4-page-details');

      // Back, as the app bar's back button does (its label differs by
      // language).
      Navigator.of(tester.element(find.byType(SyncScreen))).pop();
      await _until(tester, find.byType(PatientListHubScreen));
      await _settle(tester);
      await _shot(tester, '$tag-5-hub-refused');
      // The Messages list carries the banner too.
      await tester.tap(find.byType(NavigationDestination).at(2));
      await _settle(tester);
      expect(find.byKey(const ValueKey('refused-banner')), findsOneWidget);
      await _shot(tester, '$tag-5b-messages-refused');
      await tester.tap(find.byType(NavigationDestination).at(0));
      await _settle(tester);

      await tester.runAsync(() => main.setRole(me, 'clinician'));
      await _wait(tester, ctl.syncNow());
      await _settle(tester);
      await _shot(tester, '$tag-6-hub-synced');
      expect(ctl.syncStatus!.value.synced, isTrue);
    });
  }
}
