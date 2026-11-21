import 'package:material_ui/material_ui.dart';

/// Every time in the app is on the 24-hour clock, whatever the phone or the
/// language would choose: a clinical record has no a.m. and p.m. to misread
/// (Grey, 2026-11-21: "in healthcare we should use 24 anyway"). Flutter's
/// own time pickers and time text follow this; our own formatting uses
/// `DateFormat.Hm`, never a 12-hour pattern (checked by `clock_test`).
Widget clinicalClock(BuildContext context, Widget child) => MediaQuery(
  data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
  child: child,
);
