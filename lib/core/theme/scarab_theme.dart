import 'package:material_ui/material_ui.dart';

abstract final class ScarabTheme {
  /// The least size, each way, of anything tapped (UI-EVIDENCE.md 1, 13):
  /// 9.2 mm for one thumb (Parhi 2006), 9.6 mm for taps in sequence, 9.5 mm
  /// cancelled the cost of walking (Schildbach 2010). At 1 dp = 1/160 inch,
  /// 9.5 mm is 59.8 dp (derived); real phones render dp up to 20% off, so
  /// this is checked with a ruler on the target phones.
  static const double tapTarget = 60;

  static const _seed = Color(0xFF1565C0);

  static ThemeData light() => _theme(ColorScheme.fromSeed(seedColor: _seed));

  static ThemeData dark() => _theme(
    ColorScheme.fromSeed(seedColor: _seed, brightness: Brightness.dark),
  );

  static ThemeData _theme(ColorScheme colorScheme) {
    const target = Size.square(tapTarget);
    const button = ButtonStyle(
      minimumSize: WidgetStatePropertyAll(target),
      tapTargetSize: MaterialTapTargetSize.padded,
    );
    return ThemeData(
      useMaterial3: true,
      colorScheme: colorScheme,
      // Desktop builds default to shrink-wrapped targets (UI-EVIDENCE.md
      // 1.2); scarab's are the same size everywhere.
      materialTapTargetSize: MaterialTapTargetSize.padded,
      iconButtonTheme: const IconButtonThemeData(style: button),
      textButtonTheme: const TextButtonThemeData(style: button),
      filledButtonTheme: const FilledButtonThemeData(style: button),
      elevatedButtonTheme: const ElevatedButtonThemeData(style: button),
      outlinedButtonTheme: const OutlinedButtonThemeData(style: button),
      segmentedButtonTheme: const SegmentedButtonThemeData(style: button),
      listTileTheme: const ListTileThemeData(minTileHeight: tapTarget),
      inputDecorationTheme: InputDecorationTheme(
        border: const OutlineInputBorder(),
        filled: true,
        fillColor: colorScheme.surfaceContainerLowest,
        constraints: const BoxConstraints(minHeight: tapTarget),
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: colorScheme.outlineVariant),
        ),
      ),
      appBarTheme: AppBarTheme(
        centerTitle: false,
        backgroundColor: colorScheme.surface,
        surfaceTintColor: Colors.transparent,
        // Room for a full-size target in the bar (Material keeps the
        // toolbar 8 dp taller than its buttons).
        toolbarHeight: tapTarget + 8,
        leadingWidth: tapTarget + 8,
      ),
    );
  }
}
