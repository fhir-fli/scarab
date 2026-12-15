import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Opens the account menu on the Patients screen (patients-v15: the
/// signed-in person's initials) and taps [item]: Settings, or Lock.
Future<void> tapAccountItem(WidgetTester tester, String item) async {
  await tester.tap(find.byKey(const ValueKey('account-menu')).first);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
  await tester.tap(find.widgetWithText(MenuItemButton, item));
  await tester.pump();
}

/// Opens People on this phone: Settings in the account menu, then its
/// People entry (the-tinkering join-v2).
Future<void> openPeople(WidgetTester tester) async {
  await tapAccountItem(tester, 'Settings');
  for (var i = 0; i < 50; i++) {
    await tester.pump(const Duration(milliseconds: 100));
    if (find.byKey(const ValueKey('settings-people')).evaluate().isNotEmpty) {
      break;
    }
  }
  await tester.tap(find.byKey(const ValueKey('settings-people')));
  await tester.pump();
}
