import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Types [name] into the name step and taps Next, which brings up the PIN.
Future<void> enterName(WidgetTester tester, String name) async {
  await tester.enterText(find.byKey(const ValueKey('person-name')), name);
  await tester.pump();
  await tester.tap(find.byKey(const ValueKey('person-name-next')));
  await tester.pump();
}
