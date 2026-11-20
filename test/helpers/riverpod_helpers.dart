import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scarab/l10n/l10n.dart';

/// Creates a [ProviderContainer] with the given overrides for unit testing.
///
/// Automatically disposes in tearDown.
ProviderContainer createContainer({
  // Uses dynamic to avoid referencing the internal Override type.
  // In practice, pass results of provider.overrideWith() / .overrideWithValue().
  List<dynamic> overrides = const [],
}) {
  final container = ProviderContainer(
    overrides: overrides.cast(),
  );
  addTearDown(container.dispose);
  return container;
}

/// Wraps a widget in [MaterialApp] and [ProviderScope] for widget testing.
Widget buildTestApp(
  Widget child, {
  List<dynamic> overrides = const [],
}) {
  return ProviderScope(
    overrides: overrides.cast(),
    child: MaterialApp(
      localizationsDelegates: appLocalizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: child,
    ),
  );
}
