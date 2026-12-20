import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Lets real work finish and pumps until [finder] shows, or fails.
Future<void> pumpUntil(WidgetTester tester, Finder finder) async {
  for (var i = 0; i < 1500; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump();
    if (finder.evaluate().isNotEmpty) return;
  }
  fail('Never showed: $finder');
}

/// On the recovery code screen: reads the code shown, types its last four
/// characters back, and confirms. Returns the code as shown (with dashes).
Future<String> recordRecoveryCode(WidgetTester tester) async {
  final shown = find.byKey(const ValueKey('recovery-code'));
  await pumpUntil(tester, shown);
  final code = tester.widget<SelectableText>(shown).data!;
  await tester.enterText(
    find.byKey(const ValueKey('recovery-code-check')),
    code.substring(code.length - 4),
  );
  await tester.pump();
  // On a short phone with its system bars the button sits below the fold.
  final done = find.byKey(const ValueKey('recovery-code-recorded'));
  await tester.ensureVisible(done);
  await tester.pump();
  await tester.tap(done);
  await tester.pump();
  return code;
}
