import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scarab/app.dart';
import 'package:scarab/core/security/scarab_clipboard.dart';
import 'package:scarab/features/patient_list_hub/screens/patient_list_hub_screen.dart';

import '../../../helpers/helpers.dart';

Future<void> _typePin(WidgetTester tester, String pin) async {
  for (final d in pin.split('')) {
    await tester.tap(find.byKey(ValueKey('pin-key-$d')));
    await tester.pump();
  }
  await tester.tap(find.byKey(const ValueKey('pin-key-OK')));
  await tester.pump();
}

Finder get _hub => find.byType(PatientListHubScreen);

Future<void> _tapVisible(WidgetTester tester, Finder f) async {
  await tester.ensureVisible(f);
  await tester.pump();
  await tester.tap(f);
  await tester.pump();
}

void main() {
  testWidgets(
    'locked out: the paper code, a new code, a new PIN, and the notice',
    (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.625;
      addTearDown(tester.view.reset);
      final rig = (await tester.runAsync(SessionRig.create))!;
      // What the app asks of the phone's clipboard (ScarabClipboard.kt).
      final clipCalls = <String>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        ScarabClipboard.channel,
        (call) async {
          clipCalls.add(call.method);
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          ScarabClipboard.channel,
          null,
        ),
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: rig.overrides().cast(),
          child: const ScarabApp(),
        ),
      );

      // Setup: the code must be typed back before the records show.
      await pumpUntil(tester, find.text('Set up this device'));
      await enterName(tester, 'Achieng');
      await _typePin(tester, goodPin);
      await _typePin(tester, goodPin);
      await pumpUntil(tester, find.byKey(const ValueKey('recovery-code')));
      final button = find.byKey(const ValueKey('recovery-code-recorded'));
      expect(tester.widget<FilledButton>(button).onPressed, isNull);
      expect(_hub, findsNothing);
      final paper = await recordRecoveryCode(tester);
      await pumpUntil(tester, _hub);

      // Locked out.
      await tapAccountItem(tester, 'Lock');
      await pumpUntil(tester, find.text('Achieng'));
      for (var left = 9; left > 0; left--) {
        await _typePin(tester, otherPin);
        await pumpUntil(
          tester,
          find.text('Wrong PIN. $left ${left == 1 ? 'try' : 'tries'} left.'),
        );
      }
      await _typePin(tester, otherPin);
      await pumpUntil(tester, find.textContaining('PIN has stopped working'));
      // One person on the phone: nobody else can set a new PIN, so only the
      // recovery code is offered, and the ability is not named (Grey
      // 2026-12-14, people-v2).
      expect(
        find.text(
          "Achieng's PIN has stopped working after 10 wrong tries. Use the "
          'recovery code.',
        ),
        findsOneWidget,
      );
      expect(find.textContaining('add people'), findsNothing);

      // The code from paper, after one wrong one.
      await _tapVisible(
        tester,
        find.byKey(const ValueKey('use-recovery-code')),
      );
      // The PIN pad's message stays with the PIN pad.
      expect(find.textContaining('PIN has stopped working'), findsNothing);
      await tester.enterText(
        find.byKey(const ValueKey('recovery-code-entry')),
        'AAAA-AAAA-AAAA-AAAA-AAAA-AAAA',
      );
      await _tapVisible(
        tester,
        find.byKey(const ValueKey('recovery-code-submit')),
      );
      await pumpUntil(tester, find.text('Wrong recovery code. 9 tries left.'));
      await tester.enterText(
        find.byKey(const ValueKey('recovery-code-entry')),
        paper.toLowerCase(),
      );
      await _tapVisible(
        tester,
        find.byKey(const ValueKey('recovery-code-submit')),
      );

      // A new code first, different from the paper one. Done keeps it on
      // the phone's clipboard, where it may wait for a password manager.
      clipCalls.clear();
      final next = await recordRecoveryCode(tester);
      expect(next, isNot(paper));
      await tester.pump();
      expect(clipCalls, isNot(contains('clearIfOurs')));

      // Then a new PIN for Achieng, and finish.
      await pumpUntil(tester, find.text('Recovery'));
      final setPin = find.textContaining('Set new PIN');
      await _tapVisible(tester, setPin);
      await pumpUntil(tester, find.text('New PIN or password for Achieng'));
      await _typePin(tester, otherPin);
      await _typePin(tester, otherPin);
      await pumpUntil(tester, find.text('Can sign in'));
      await _tapVisible(tester, find.byKey(const ValueKey('recovery-finish')));
      await pumpUntil(
        tester,
        find.text('Recovery finished. Sign in as usual.'),
      );
      // Recovery over: the code is cleared if still there.
      expect(clipCalls, contains('clearIfOurs'));

      // Signing in shows what happened before any record.
      await _typePin(tester, otherPin);
      await pumpUntil(tester, find.text('Changes to who can sign in'));
      expect(_hub, findsNothing);
      expect(
        find.textContaining('a new PIN or password was set for Achieng'),
        findsOneWidget,
      );
      await _tapVisible(
        tester,
        find.byKey(const ValueKey('recovery-notices-read')),
      );
      await pumpUntil(tester, _hub);
    },
  );
}
