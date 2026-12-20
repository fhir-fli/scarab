import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scarab/features/auth/screens/verify_screen.dart';

/// Answers "Verify it's you" (before one of the biggest actions) with
/// [pin]: waits for the screen, then types the PIN on its own pad, or the
/// password into its own field when [password]. Waits for it to close
/// unless [waitForClose] is false (a wrong PIN keeps it open).
Future<void> verifyWith(
  WidgetTester tester,
  String pin, {
  bool password = false,
  bool waitForClose = true,
}) async {
  final screen = find.byType(VerifyScreen);
  for (var i = 0; i < 1500 && screen.evaluate().isEmpty; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump(const Duration(milliseconds: 20));
  }
  expect(screen, findsOneWidget, reason: "Verify it's you never showed");
  // Let its page finish opening, as a person would.
  await tester.pump(const Duration(seconds: 1));
  Finder inScreen(Finder f) => find.descendant(of: screen, matching: f);
  if (password) {
    await tester.enterText(
      inScreen(find.byKey(const ValueKey('password'))),
      pin,
    );
    await tester.pump();
    await tester.tap(inScreen(find.byKey(const ValueKey('password-ok'))));
    await tester.pump();
  } else {
    for (final d in [...pin.split(''), 'OK']) {
      final key = inScreen(find.byKey(ValueKey('pin-key-$d')));
      await tester.ensureVisible(key);
      await tester.tap(key);
      await tester.pump();
    }
  }
  if (!waitForClose) return;
  // The screen closes once the action is done; until then the screens
  // under it are offstage, so a finder would miss them.
  for (var i = 0; i < 1500 && screen.evaluate().isNotEmpty; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump(const Duration(milliseconds: 20));
  }
  expect(screen, findsNothing, reason: "Verify it's you never closed");
}
