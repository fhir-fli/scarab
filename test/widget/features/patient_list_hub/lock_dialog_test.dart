// Lock's question when changes are waiting (Miami screens' Lock dialog,
// 2026-12-18), shown as the app shows it, in a dialog route, drawn in the
// fonts a phone uses: every step and every reason, in every language, on a
// 390-wide phone at text sizes from 100% to 200%. Nothing overflows; in a
// dialog the title takes at most three lines, else the question fills the
// screen; the words scroll into view whole; every button lies on the
// screen, the suggested one on top when stacked. Back, or full screen the
// close button, closes the question; neither while sending.

import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart' show FontLoader;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scarab/core/security/session.dart';
import 'package:scarab/core/theme/scarab_theme.dart';
import 'package:scarab/features/patient_list_hub/widgets/lock_dialog.dart';
import 'package:scarab/l10n/l10n.dart';

const _phone = Size(390, 844);

/// The screen of the test running now.
Size _screen = _phone;

/// Opens [dialog] as the app does, in [locale] at [textScale].
Future<AppLocalizations> _show(
  WidgetTester tester,
  Locale locale,
  LockDialog dialog, {
  double textScale = 2,
  Size screen = _phone,
}) async {
  _screen = screen;
  tester.view
    ..physicalSize = _screen
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  late AppLocalizations l;
  // A fresh app, not the last one with its dialog open.
  await tester.pumpWidget(const SizedBox());
  await tester.pumpWidget(
    ProviderScope(
      child: MaterialApp(
        theme: ScarabTheme.light().copyWith(
          textTheme: ScarabTheme.light().textTheme.apply(
            fontFamilyFallback: const ['Noto Naskh Arabic'],
          ),
        ),
        locale: locale,
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: Builder(
          builder: (context) {
            l = context.l10n;
            return Scaffold(
              body: Center(
                child: TextButton(
                  onPressed: () => showDialog<void>(
                    context: context,
                    builder: (_) => dialog,
                  ),
                  child: const Text('open'),
                ),
              ),
            );
          },
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pump();
  await tester.pump(const Duration(seconds: 1));
  return l;
}

/// The number of lines [finder]'s text is laid out in, at the width it
/// was given.
int _lines(WidgetTester tester, Finder finder) {
  final p = tester.renderObject<RenderParagraph>(finder);
  final painter = TextPainter(
    text: p.text,
    textDirection: p.textDirection,
    textScaler: p.textScaler,
  )..layout(maxWidth: p.constraints.maxWidth);
  final lines = painter.computeLineMetrics().length;
  painter.dispose();
  return lines;
}

/// Whether [finder] lies wholly on the screen.
void _onScreen(WidgetTester tester, Finder finder, [String? at]) {
  final r = tester.getRect(finder);
  expect(
    r.left >= 0 &&
        r.top >= 0 &&
        r.right <= _screen.width &&
        r.bottom <= _screen.height,
    isTrue,
    reason: '${at ?? ''} $finder at $r',
  );
}

typedef _Words = String Function(AppLocalizations);

/// Every step and reason: its name, the dialog, its title, its words and
/// its buttons, the suggested button last.
List<(String, LockDialog, _Words, List<_Words>, List<_Words>)> _cases(
  int count,
) => [
  (
    'asked, with a network',
    LockDialog(count: count, reach: SendReach.connected),
    (l) => l.lockNotSentYet(count),
    [(l) => l.lockStopsSending, (l) => l.lockStayOnPhone(count)],
    [(l) => l.lockNow, (l) => l.lockSendThenLock],
  ),
  (
    'asked, no network',
    LockDialog(count: count, reach: SendReach.noNetwork),
    (l) => l.lockNotSentYet(count),
    [(l) => l.lockNoNetwork, (l) => l.lockStayOnPhone(count)],
    [(l) => l.cancel, (l) => l.lockNow],
  ),
  (
    'sending',
    LockDialog.at(
      count: count,
      reach: SendReach.connected,
      step: LockStep.sending,
    ),
    (l) => l.lockSending(count),
    [(l) => l.lockWhenTheyReach(count)],
    [(l) => l.lockNow],
  ),
  for (final (why, words) in <(LockWhy, _Words)>[
    (LockWhy.refused, (l) => l.lockRefused),
    (LockWhy.noNetwork, (l) => l.lockNoNetwork),
    (LockWhy.notAnswering, (l) => l.lockNotAnswering),
    (LockWhy.notApproved, (l) => l.lockNotApproved),
    (LockWhy.notTaken, (l) => l.lockNotTaken),
  ]) ...[
    (
      'not sent, ${why.name}',
      LockDialog.at(
        count: count,
        reach: SendReach.connected,
        step: LockStep.failed,
        why: why,
      ),
      (l) => l.lockNotSent(count),
      [words, (l) => l.lockStayOnPhone(count)],
      [(l) => l.lockNow, (l) => l.lockTryAgain],
    ),
    (
      'some not sent, ${why.name}',
      LockDialog.at(
        count: count,
        reach: SendReach.connected,
        step: LockStep.failed,
        why: why,
        left: count - 1,
      ),
      (l) => l.lockSomeNotSent(count - 1, count),
      [words, (l) => l.lockStayOnPhone(count - 1)],
      [(l) => l.lockNow, (l) => l.lockTryAgain],
    ),
  ],
];

void main() {
  // Lines counted in the fonts a phone draws them in: Roboto, Material's
  // default on Android, and Noto Naskh Arabic, Android's Arabic face; not
  // the test font's square glyphs, which take about twice the width (as
  // patient_list_hub_test does).
  setUpAll(() async {
    final fonts =
        '${Platform.environment['FLUTTER_ROOT']}'
        '/bin/cache/artifacts/material_fonts';
    final roboto = FontLoader('Roboto');
    for (final w in ['Regular', 'Medium', 'Bold']) {
      roboto.addFont(
        File('$fonts/Roboto-$w.ttf').readAsBytes().then(ByteData.sublistView),
      );
    }
    await roboto.load();
    final arabic = FontLoader('Noto Naskh Arabic');
    for (final w in ['Regular', 'Bold']) {
      arabic.addFont(
        // Kept with the tests (OFL 1.1, test/fonts/noto_naskh_arabic):
        // CI's runner has no Arabic font.
        File(
          'test/fonts/noto_naskh_arabic/NotoNaskhArabic-$w.ttf',
        ).readAsBytes().then(ByteData.sublistView),
      );
    }
    await arabic.load();
  });

  for (final locale in AppLocalizations.supportedLocales) {
    testWidgets('$locale: every step and reason, 3 and 25 changes, at 100% '
        'to 200% text', (tester) async {
      var full = 0;
      var shown = 0;
      for (final scale in [1.0, 1.3, 1.5, 1.7, 2.0]) {
        for (final count in [3, 25]) {
          for (final (name, dialog, title, words, buttons) in _cases(count)) {
            final at = '$locale $name, $count, x$scale';
            final l = await _show(tester, locale, dialog, textScale: scale);
            shown++;
            expect(tester.takeException(), isNull, reason: at);
            if (find.byType(AlertDialog).evaluate().isNotEmpty) {
              // The width the frame decides by is the one the title got
              // whenever it wraps. Flutter sizes a dialog to its words
              // (IntrinsicWidth, at least 280), so a title on one line
              // may get less, and wraps at none.
              final p = tester.renderObject<RenderParagraph>(
                find.text(title(l)),
              );
              final width = lockTitleWidth(
                tester.element(find.byType(AlertDialog)),
              );
              final lines = _lines(tester, find.text(title(l)));
              expect(
                p.constraints.maxWidth,
                lines > 1
                    ? moreOrLessEquals(width, epsilon: 0.01)
                    : lessThanOrEqualTo(width + 0.01),
                reason: at,
              );
              expect(lines, lessThanOrEqualTo(3), reason: at);
            } else {
              full++;
              expect(find.byType(Dialog), findsOneWidget, reason: at);
            }
            for (final t in [title(l), for (final w in words) w(l)]) {
              await tester.ensureVisible(find.text(t));
              await tester.pump();
              _onScreen(tester, find.text(t), at);
            }
            final rects = [
              for (final b in buttons) tester.getRect(find.text(b(l))),
            ];
            for (final b in buttons) {
              _onScreen(tester, find.text(b(l)), at);
            }
            // Stacked (one wholly above the other, not side by side), the
            // suggested button (last) is on top.
            if (rects.length == 2 &&
                (rects[0].top >= rects[1].bottom ||
                    rects[1].top >= rects[0].bottom)) {
              expect(
                rects[1].bottom,
                lessThanOrEqualTo(rects[0].top),
                reason: at,
              );
            }
          }
        }
      }
      // ignore: avoid_print
      print('$locale: $full of $shown full screen');
    });
  }

  testWidgets('French at 200%: four lines in a dialog, so the whole screen, '
      'with a close button that closes it', (tester) async {
    final l = await _show(
      tester,
      const Locale('fr'),
      const LockDialog(count: 3, reach: SendReach.connected),
    );
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.byType(Dialog), findsOneWidget);
    _onScreen(tester, find.text(l.lockNow));
    _onScreen(tester, find.text(l.lockSendThenLock));
    await tester.tap(find.byType(CloseButton));
    await tester.pumpAndSettle();
    expect(find.byType(LockDialog), findsNothing);
  });

  // No language's "Sending" title passes three lines at Android's largest
  // text (200%) even on a 320-wide phone; 300% here reaches full screen
  // only to run the code that hides the close button there.
  testWidgets('while sending, full screen (French, 25 changes, 300% text, '
      'a 320-wide phone): no close button, and Back does nothing', (
    tester,
  ) async {
    await _show(
      tester,
      const Locale('fr'),
      const LockDialog.at(
        count: 25,
        reach: SendReach.connected,
        step: LockStep.sending,
      ),
      screen: const Size(320, 640),
      textScale: 3,
    );
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.byType(Dialog), findsOneWidget);
    expect(find.byType(CloseButton), findsNothing);
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    await navigator.maybePop();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(LockDialog), findsOneWidget);
  });

  testWidgets('at ordinary text size it is a dialog, not the whole screen', (
    tester,
  ) async {
    await _show(
      tester,
      const Locale('fr'),
      const LockDialog(count: 3, reach: SendReach.connected),
      textScale: 1,
    );
    expect(find.byType(AlertDialog), findsOneWidget);
  });

  testWidgets('Back closes the question, locking nothing', (tester) async {
    final l = await _show(
      tester,
      const Locale('en'),
      const LockDialog(count: 3, reach: SendReach.connected),
    );
    expect(find.byType(LockDialog), findsOneWidget);
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    await navigator.maybePop();
    await tester.pumpAndSettle();
    expect(find.byType(LockDialog), findsNothing);
    expect(find.text(l.lockNow), findsNothing);
  });

  test('one change: the words say one', () {
    final en = lookupAppLocalizations(const Locale('en'));
    expect(en.lockNotSentYet(1), '1 change not sent yet');
    expect(en.lockSending(1), 'Sending 1 change');
    final fr = lookupAppLocalizations(const Locale('fr'));
    expect(fr.lockNotSent(1), 'Non envoyée');
    expect(fr.lockNotSent(3), 'Non envoyées');
    expect(en.lockStayOnPhone(1), startsWith('It stays'));
    expect(
      en.lockWhenTheyReach(1),
      'Scarab locks when it reaches the main '
      'server.',
    );
    expect(
      fr.lockStayOnPhone(1),
      'Elle reste sur ce téléphone et est envoyée à votre prochaine '
      'connexion.',
    );
  });
}
