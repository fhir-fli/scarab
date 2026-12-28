// On a phone with Gboard, driven by
// tool/device_tests/run_keyboard_clipboard.sh: the keyboard's own Copy,
// Cut and Paste (Gboard's "Text editing" panel) go through Scarab's
// clipboard (ScarabFlutterView.kt, flutter/flutter#199530). Each step
// prints CLIP_TEST <tab> tap <tab> <x y of the field> <tab> <buttons>,
// and the script taps the field, then those keyboard buttons.
//
// The same run checks what ScarabFlutterFragment.kt does in place of
// Flutter's start-up code, and that the rest of that code still works
// around it: the app leaves the front and comes back (CLIP_TEST leave; the
// view is hidden and shown again, and the keyboard steps after it run on
// the returned view), and the phone's Back button closes a page (CLIP_TEST
// back).
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scarab/core/security/scarab_clipboard.dart';
import 'package:scarab/shared/widgets/text_menu.dart';

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  final phone = binding.defaultBinaryMessenger.delegate;
  const codec = JSONMethodCodec();
  const platform = 'flutter/platform';

  Future<String?> phoneText() async {
    final reply = await phone.send(
      platform,
      codec.encodeMethodCall(
        const MethodCall('Clipboard.getData', 'text/plain'),
      ),
    );
    return (codec.decodeEnvelope(reply!) as Map?)?['text'] as String?;
  }

  Future<void> phoneCopy(String text) => phone.send(
    platform,
    codec.encodeMethodCall(MethodCall('Clipboard.setData', {'text': text})),
  )!;

  testWidgets(
    "the keyboard's own Copy, Cut and Paste use Scarab's clipboard",
    (tester) async {
      // The real keyboard, and the script's taps.
      binding.shouldPropagateDevicePointerEvents = true;
      tester.testTextInput.unregister();
      // As main() sets up: the clipboard in front of the phone, and the
      // keyboard's asks heard.
      final own = ScarabClipboard();
      binding.defaultBinaryMessenger.setMockMessageHandler(
        platform,
        (message) =>
            own.intercept(platform, message, (m) => phone.send(platform, m)) ??
            phone.send(platform, message),
      );
      ScarabClipboard.channel.setMethodCallHandler(keyboardAsked);
      addTearDown(() {
        binding.shouldPropagateDevicePointerEvents = false;
        binding.defaultBinaryMessenger.setMockMessageHandler(platform, null);
        ScarabClipboard.channel.setMethodCallHandler(null);
      });

      await phoneCopy('outside');
      // Android's "copied" card goes away by itself.
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(seconds: 8)),
      );
      final fields = {
        for (final name in ['copy', 'paste', 'paste2', 'cut', 'secret'])
          name: (
            text: TextEditingController(
              text: switch (name) {
                'copy' => 'Achieng 150/95',
                'cut' => 'Cut me',
                'secret' => 'secret12',
                _ => '',
              },
            ),
            focus: FocusNode(),
          ),
      };
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SafeArea(
              child: Column(
                children: [
                  for (final MapEntry(:key, :value) in fields.entries)
                    TextField(
                      key: ValueKey(key),
                      controller: value.text,
                      focusNode: value.focus,
                      obscureText: key == 'secret',
                      contextMenuBuilder: scarabTextMenu,
                    ),
                ],
              ),
            ),
          ),
        ),
      );

      Future<void> wait(Duration time) async {
        await tester.runAsync(() => Future<void>.delayed(time));
        await tester.pump();
      }

      // Puts the keyboard on a field, asks the script to tap, and waits
      // for [done].
      Future<void> step(
        String field,
        String taps,
        bool Function() done,
      ) async {
        fields[field]!.focus.requestFocus();
        await tester.pump();
        await wait(const Duration(seconds: 1));
        final at =
            tester.getCenter(find.byKey(ValueKey(field))) *
            tester.view.devicePixelRatio;
        // ignore: avoid_print
        print('CLIP_TEST\ttap\t${at.dx.round()} ${at.dy.round()}\t$taps');
        final end = DateTime.now().add(const Duration(seconds: 60));
        while (!done() && DateTime.now().isBefore(end)) {
          await wait(const Duration(milliseconds: 500));
        }
      }

      void say(String what, String shown) =>
          // ignore: avoid_print
          print('CLIP_TEST\t$what\t$shown');

      // Copy: Scarab's clipboard takes it, the phone's is left alone.
      await step('copy', 'Select all,Copy', () => own.text != null);
      expect(own.text, 'Achieng 150/95');
      expect(await phoneText(), 'outside');
      say('keyboard_copy', 'own=${own.text} phone=${await phoneText()}');

      // Away and back: the steps after this run on the returned view.
      final states = <AppLifecycleState>[];
      final watch = AppLifecycleListener(onStateChange: states.add);
      addTearDown(watch.dispose);
      say('leave', '');
      bool back() {
        final gone = states.indexOf(AppLifecycleState.paused);
        return gone >= 0 &&
            states
                .skip(gone)
                .any(
                  (s) =>
                      s == AppLifecycleState.resumed ||
                      s == AppLifecycleState.inactive,
                );
      }

      for (var i = 0; i < 120 && !back(); i++) {
        await wait(const Duration(milliseconds: 500));
      }
      expect(back(), isTrue, reason: 'seen: $states');
      say('returned', states.map((s) => s.name).join(' '));

      // Paste: Scarab's own words, copied after the phone's.
      final paste = fields['paste']!.text;
      await step('paste', 'Paste', () => paste.text.isNotEmpty);
      expect(paste.text, 'Achieng 150/95');
      say('keyboard_paste_own', paste.text);

      // Paste: the phone's, when another app copied after.
      await wait(const Duration(seconds: 1));
      await phoneCopy('newer outside');
      await wait(const Duration(seconds: 8));
      final paste2 = fields['paste2']!.text;
      await step('paste2', 'Paste', () => paste2.text.isNotEmpty);
      expect(paste2.text, 'newer outside');
      say('keyboard_paste_phone', paste2.text);

      // Cut: gone from the field, into Scarab's clipboard only.
      final cut = fields['cut']!.text;
      await step('cut', 'Select all,Cut', () => cut.text.isEmpty);
      expect(cut.text, isEmpty);
      expect(own.text, 'Cut me');
      expect(await phoneText(), 'newer outside');
      say('keyboard_cut', 'own=${own.text} phone=${await phoneText()}');

      // A password is copied nowhere: Select all is seen (within a
      // minute), then Copy has 10 seconds to do nothing.
      final secret = fields['secret']!.text;
      await step(
        'secret',
        'Select all,Copy',
        () => secret.selection.end - secret.selection.start == 8,
      );
      // Gboard 12.4 (the Android 13 emulator's) gives a password field no
      // "Text editing" panel: nothing to tap, and the line says so.
      final tapped = secret.selection.end - secret.selection.start == 8;
      await wait(const Duration(seconds: 10));
      expect(own.text, 'Cut me');
      expect(await phoneText(), 'newer outside');
      say(
        'keyboard_copy_secret',
        tapped
            ? 'own=${own.text} phone=${await phoneText()}'
            : 'not offered by this keyboard',
      );

      // The phone's Back button closes a page.
      FocusManager.instance.primaryFocus?.unfocus();
      final navigator = tester.state<NavigatorState>(find.byType(Navigator));
      var closed = false;
      navigator
          .push(
            MaterialPageRoute<void>(
              builder: (_) => const Scaffold(body: Text('second page')),
            ),
          )
          .whenComplete(() => closed = true)
          .ignore();
      await tester.pumpAndSettle();
      await wait(const Duration(seconds: 2));
      say('back', '');
      for (var i = 0; i < 60 && !closed; i++) {
        await wait(const Duration(milliseconds: 500));
      }
      expect(closed, isTrue);
      say('back_closed', '');
    },
    timeout: const Timeout(Duration(minutes: 8)),
  );
}
