// Scarab's clipboard on a phone (lib/core/security/scarab_clipboard.dart,
// ScarabClipboard.kt), against the phone's real clipboard: a copy from a
// text menu stays in Scarab and pastes there; a copy made elsewhere
// afterwards pastes in instead; the recovery code goes to the phone's
// clipboard and is cleared 60 seconds later with Scarab in front, or when
// Scarab comes back to the front, but another app's copy is never
// cleared. The host sends the phone home and back when the test prints
// CLIP_TEST leave, and takes a screenshot at CLIP_TEST copied. Run with
// TEST=integration_test/clipboard_test.dart
// tool/device_tests/run_vault_test.sh on an emulator.
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scarab/core/security/scarab_clipboard.dart';
import 'package:scarab/shared/widgets/text_menu.dart';

void _say(String what, [Object detail = '']) =>
    // ignore: avoid_print
    print('CLIP_TEST\t$what\t$detail');

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  final phone = binding.defaultBinaryMessenger.delegate;
  final gate = ScarabClipboard();
  const codec = JSONMethodCodec();
  final platform = SystemChannels.platform.name;

  /// The phone's clipboard read or written directly, past the gate.
  Future<String?> phoneText() async {
    final reply = await phone.send(
      platform,
      codec.encodeMethodCall(
        const MethodCall('Clipboard.getData', 'text/plain'),
      ),
    );
    final map = codec.decodeEnvelope(reply!) as Map?;
    return map?['text'] as String?;
  }

  Future<void> copyElsewhere(String words) => phone.send(
    platform,
    codec.encodeMethodCall(MethodCall('Clipboard.setData', {'text': words})),
  )!;

  /// Reads the phone's clipboard until it is empty, or [within] passes.
  Future<String?> untilEmpty({required Duration within}) async {
    final end = DateTime.now().add(within);
    String? now;
    while (DateTime.now().isBefore(end)) {
      now = await phoneText();
      if ((now ?? '').isEmpty) return now;
      await Future<void>.delayed(const Duration(milliseconds: 500));
    }
    return now;
  }

  setUp(() {
    gate.clear();
    binding.defaultBinaryMessenger.setMockMessageHandler(
      platform,
      (m) =>
          gate.intercept(platform, m, (x) => phone.send(platform, x)) ??
          phone.send(platform, m),
    );
  });

  tearDown(
    () => binding.defaultBinaryMessenger.setMockMessageHandler(platform, null),
  );

  testWidgets('a copy from a text menu stays in Scarab and pastes there; a '
      'copy made elsewhere later pastes in', (tester) async {
    await copyElsewhere('outside before');
    final from = TextEditingController(text: 'Achieng 150/95');
    // Each paste into a field of its own: a field emptied from here can
    // get its old words back from the keyboard.
    final into = [TextEditingController(), TextEditingController()];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              TextField(controller: from, contextMenuBuilder: scarabTextMenu),
              for (final c in into)
                TextField(controller: c, contextMenuBuilder: scarabTextMenu),
            ],
          ),
        ),
      ),
    );
    final first = find.byType(TextField).first;
    await tester.longPressAt(tester.getTopLeft(first) + const Offset(20, 24));
    await tester.pumpAndSettle();
    expect(find.text('Share'), findsNothing);
    await tester.tap(find.text('Copy'));
    await tester.pumpAndSettle();
    expect(gate.text, 'Achieng');
    expect(await phoneText(), 'outside before');
    _say('copy_stays', 'phone still holds: ${await phoneText()}');

    Future<void> pasteInto(int i) async {
      await tester.longPress(find.byType(TextField).at(i + 1));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Paste'));
      await tester.pumpAndSettle();
    }

    await pasteInto(0);
    expect(into[0].text, 'Achieng');
    await copyElsewhere('outside after');
    await pasteInto(1);
    expect(into[1].text, 'outside after');
    _say('paste_newest', into[1].text);
  });

  test(
    'the recovery code goes to the phone marked sensitive, and is cleared '
    '60 seconds later with Scarab in front',
    () async {
      await gate.copySensitive('ABCD EFGH IJKL');
      expect(await phoneText(), 'ABCD EFGH IJKL');
      final described = await ScarabClipboard.channel
          .invokeMapMethod<String, Object?>('describeClip');
      expect(described, {'label': 'Scarab recovery code', 'sensitive': true});
      _say('copied', described!);
      await Future<void>.delayed(const Duration(seconds: 50));
      expect(await phoneText(), 'ABCD EFGH IJKL');
      final after = await untilEmpty(within: const Duration(seconds: 20));
      expect(after ?? '', isEmpty);
      _say('cleared_in_front', after ?? '');
    },
    timeout: const Timeout(Duration(minutes: 3)),
  );

  test("another app's copy after the recovery code is never cleared", () async {
    await gate.copySensitive('ABCD EFGH IJKL');
    await copyElsewhere('a later copy');
    await Future<void>.delayed(const Duration(seconds: 65));
    expect(await phoneText(), 'a later copy');
    _say('other_kept', await phoneText() ?? '');
  }, timeout: const Timeout(Duration(minutes: 3)));

  test(
    'the recovery code is cleared when Scarab comes back to the front',
    () async {
      await gate.copySensitive('ABCD EFGH IJKL');
      final copiedAt = DateTime.now();
      expect(await phoneText(), 'ABCD EFGH IJKL');
      // The host presses home, waits 4 seconds, and brings Scarab back.
      // Away, the clipboard cannot be read (it reads as empty), so the
      // test waits by the clock (Flutter's own lifecycle states did not
      // show the return on the Android 13 emulator, 2026-12-28), and
      // checks after that the clipboard reads again.
      _say('leave');
      await Future<void>.delayed(const Duration(seconds: 15));
      final after = await untilEmpty(within: const Duration(seconds: 10));
      final took = DateTime.now().difference(copiedAt);
      expect(after ?? '', isEmpty);
      expect(took, lessThan(const Duration(seconds: 55)));
      // Readable again, so empty above was the clear, not a refused read.
      await copyElsewhere('readable');
      expect(await phoneText(), 'readable');
      _say('cleared_on_return', '${took.inMilliseconds} ms after the copy');
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );
}
