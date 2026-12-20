import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scarab/features/auth/widgets/pin_pad.dart';
import 'package:scarab/l10n/l10n.dart';

/// Every key's face stays inside its round key at 200% text in every
/// language, and the submit key still says its word to a screen reader.
/// "موافق" ran out of the OK key at 200% (Scarab security, 2026-12-19).
void main() {
  const keys = [
    '1', '2', '3', '4', '5', '6', '7', '8', '9', '⌫', '0', 'OK', //
  ];

  Future<AppLocalizations> pump(
    WidgetTester tester,
    Locale locale, {
    String? Function(AppLocalizations l10n)? submitLabel,
  }) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);
    late AppLocalizations l10n;
    await tester.pumpWidget(
      MaterialApp(
        locale: locale,
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: const TextScaler.linear(2)),
          child: child!,
        ),
        home: Builder(
          builder: (context) {
            l10n = AppLocalizations.of(context);
            return Scaffold(
              body: Center(
                child: PinPad(
                  onSubmit: (_) {},
                  submitLabel: submitLabel?.call(l10n),
                ),
              ),
            );
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    return l10n;
  }

  void expectFacesInside(WidgetTester tester, String where) {
    for (final id in keys) {
      final key = find.byKey(ValueKey('pin-key-$id'));
      expect(key, findsOneWidget, reason: '$where: key $id');
      final box = tester.getRect(key).inflate(0.5);
      final faces = find.descendant(
        of: key,
        matching: find.byWidgetPredicate((w) => w is Text || w is Icon),
      );
      expect(faces, findsOneWidget, reason: '$where: face of key $id');
      final face = tester.getRect(faces);
      expect(
        box.contains(face.topLeft) && box.contains(face.bottomRight),
        isTrue,
        reason: '$where: key $id face $face outside key $box',
      );
      // A paragraph is laid out no bigger than the key allows, so its rect
      // alone cannot show text that wrapped or ran past the sides. Ask how
      // wide the words want to be and how many lines they took. (Height is
      // not compared: at 200% a digit's line box is 64 dp in a 63 dp key,
      // all of it leading; the glyph itself fits.)
      final words = find.descendant(of: faces, matching: find.byType(RichText));
      if (words.evaluate().isEmpty) continue;
      final p = tester.renderObject<RenderParagraph>(words);
      final wantWide = p.getMaxIntrinsicWidth(double.infinity);
      final lines = p.getMaxIntrinsicHeight(double.infinity) == 0
          ? 0
          : (p.getMinIntrinsicHeight(p.size.width) /
                    p.getMinIntrinsicHeight(double.infinity))
                .round();
      expect(
        wantWide <= p.size.width + 0.5 && lines <= 1,
        isTrue,
        reason:
            '$where: key $id text wants ${wantWide.toStringAsFixed(1)} dp '
            'across in ${p.size.width} dp, on $lines lines',
      );
    }
  }

  for (final locale in AppLocalizations.supportedLocales) {
    testWidgets('keys fit at 200% text, $locale', (tester) async {
      final l10n = await pump(tester, locale);
      expectFacesInside(tester, '$locale');
      expect(
        find.bySemanticsLabel(l10n.pinOk),
        findsOneWidget,
        reason: 'the submit key still says ${l10n.pinOk}',
      );
      expect(find.bySemanticsLabel(l10n.pinDelete), findsOneWidget);
    });

    testWidgets('keys fit at 200% text with "Continue", $locale', (
      tester,
    ) async {
      final l10n = await pump(
        tester,
        locale,
        submitLabel: (l) => l.verifyContinue,
      );
      expectFacesInside(tester, '$locale continue');
      expect(find.bySemanticsLabel(l10n.verifyContinue), findsOneWidget);
    });
  }
}
