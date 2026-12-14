import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Opens the account menu on the Patients screen (patients-v15: the
/// signed-in person's initials) and taps [item]: People, or Lock.
Future<void> tapAccountItem(WidgetTester tester, String item) async {
  await tester.tap(find.byKey(const ValueKey('account-menu')).first);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
  await tester.tap(find.widgetWithText(MenuItemButton, item));
  await tester.pump();
}
