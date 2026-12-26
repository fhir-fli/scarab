import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scarab/shared/providers/patient_list_providers.dart';

/// Lets the in-memory store answer and the Patients screen's list be made,
/// then the frames that follow.
///
/// The store answers in real time (its database runs on real I/O), so a
/// fixed number of pumps can end before the list is made: the test then
/// goes on against the old list, or ends with a read still open. (Widget
/// tests make the list itself in place, test/widget/flutter_test_config.dart;
/// on another isolate its reply hung them, 2026-12-25.) A save starts
/// the list again only once the store's change has been passed on, a pump
/// after it looked made, so this waits until the list stays made through
/// a settle.
Future<void> settleStore(
  WidgetTester tester, {
  Duration limit = const Duration(seconds: 60),
}) async {
  final until = DateTime.now().add(limit);
  bool timeLeft() => DateTime.now().isBefore(until);
  do {
    for (var i = 0; i < 10 || (_making(tester) && timeLeft()); i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
      await tester.pump();
    }
    await tester.pumpAndSettle();
  } while (_making(tester) && timeLeft());
  expect(
    _making(tester),
    isFalse,
    reason: 'the patient list was still being made after $limit',
  );
}

/// Whether a patient list, or the search over it, is still being made.
bool _making(WidgetTester tester) {
  if (patientListsBeingMade > 0) return true;
  final app = find.byType(MaterialApp).evaluate().firstOrNull;
  if (app == null) return false;
  final c = ProviderScope.containerOf(app, listen: false);
  // Only what a screen asked for: reading one starts it. A refused read
  // is retried, loading again with its error kept: that is done, and so
  // is the search waiting on it.
  bool waiting(AsyncValue<Object?> v) => v.isLoading && !v.hasError;
  if (!c.read(allPatientsProvider.exists)) return false;
  final all = c.read(allPatientsProvider);
  if (all.hasError) return false;
  return waiting(all) ||
      (c.read(patientHitsProvider.exists) &&
          waiting(c.read(patientHitsProvider)));
}
