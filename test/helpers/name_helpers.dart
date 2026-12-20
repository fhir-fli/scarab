import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scarab/l10n/app_localizations.dart';

/// Types [name] into the name step and taps Next, then chooses their work
/// ([chooseWork]), which brings up the PIN.
Future<void> enterName(WidgetTester tester, String name) async {
  await tester.enterText(find.byKey(const ValueKey('person-name')), name);
  await tester.pump();
  await tester.tap(find.byKey(const ValueKey('person-name-next')));
  await tester.pump();
  await chooseWork(tester);
}

/// The work step: ticks Clinician and chooses ISCO 2211 by its name in the
/// screen's language ("Generalist medical practitioner"), then taps Next.
///
/// Pumps without moving the test clock on, as the flows that call it do
/// (`_until`): a clock moved on here finishes the add-person page's
/// opening animation, and its closing one then waits for a clock that no
/// longer moves (measured 2026-12-13: on main the page was still at its
/// first frame when it was closed, so it went at once).
Future<void> chooseWork(WidgetTester tester) async {
  Future<void> tap(Finder f) async {
    await tester.ensureVisible(f);
    await tester.pump();
    await tester.tap(f);
    await tester.pump();
  }

  await tap(find.byKey(const ValueKey('work-role-clinician')));
  await tap(find.byKey(const ValueKey('work-occupation')));
  final l10n = AppLocalizations.of(
    tester.element(find.byKey(const ValueKey('work-occupation'))),
  );
  await tester.tap(find.text(l10n.occ2211).last);
  await tester.pump();
  await tap(find.byKey(const ValueKey('work-next')));
}
