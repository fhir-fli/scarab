// flutter_quill marks its clipboard service experimental (see
// note_clipboard.dart).
// ignore_for_file: experimental_member_use

import 'package:flutter/services.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:flutter_quill/internal.dart' show ClipboardServiceProvider;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scarab/core/security/scarab_clipboard.dart';
import 'package:scarab/features/chart/widgets/note_clipboard.dart';
import 'package:scarab/shared/widgets/text_menu.dart';

/// The phone says the keyboard asked for [action], as
/// ScarabFlutterView.kt does.
Future<void> _keyboard(WidgetTester tester, String action) async {
  await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
    ScarabClipboard.channel.name,
    const StandardMethodCodec().encodeMethodCall(
      MethodCall('keyboard', action),
    ),
    (_) {},
  );
  await tester.pump();
}

void main() {
  late ScarabClipboard own;
  String? phone;

  setUp(() {
    phone = 'outside';
    own = ScarabClipboard(systemMark: () async => 1);
    const codec = JSONMethodCodec();
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    Future<ByteData?> toPhone(ByteData? message) async {
      final call = codec.decodeMethodCall(message);
      if (call.method == 'Clipboard.setData') {
        phone = (call.arguments as Map)['text'] as String?;
      }
      return codec.encodeSuccessEnvelope(
        call.method == 'Clipboard.getData' ? {'text': phone} : null,
      );
    }

    messenger.setMockMessageHandler(
      SystemChannels.platform.name,
      (m) =>
          own.intercept(SystemChannels.platform.name, m, toPhone) ?? toPhone(m),
    );
    ScarabClipboard.channel.setMethodCallHandler(keyboardAsked);
    addTearDown(() {
      messenger.setMockMessageHandler(SystemChannels.platform.name, null);
      ScarabClipboard.channel.setMethodCallHandler(null);
    });
  });

  Future<TextEditingController> field(
    WidgetTester tester,
    String words, {
    bool secret = false,
  }) async {
    final controller = TextEditingController(text: words);
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TextField(
            autofocus: true,
            controller: controller,
            obscureText: secret,
            contextMenuBuilder: scarabTextMenu,
          ),
        ),
      ),
    );
    await tester.pump();
    controller.selection = TextSelection(
      baseOffset: 0,
      extentOffset: words.length,
    );
    await tester.pump();
    return controller;
  }

  testWidgets("the keyboard's Copy goes to Scarab's clipboard", (tester) async {
    await field(tester, 'Achieng 150/95');
    await _keyboard(tester, 'copy');
    expect(own.text, 'Achieng 150/95');
    expect(phone, 'outside');
  });

  testWidgets("the keyboard's Cut takes the words out, into Scarab's "
      'clipboard', (tester) async {
    final controller = await field(tester, 'Cut me');
    await _keyboard(tester, 'cut');
    expect(controller.text, isEmpty);
    expect(own.text, 'Cut me');
    expect(phone, 'outside');
  });

  testWidgets("the keyboard's Paste puts in Scarab's own words", (
    tester,
  ) async {
    await Clipboard.setData(const ClipboardData(text: 'mine'));
    final controller = await field(tester, 'old');
    await _keyboard(tester, 'paste');
    await tester.pump();
    expect(controller.text, 'mine');
  });

  testWidgets('a password is copied and cut nowhere', (tester) async {
    final controller = await field(tester, 'secret12', secret: true);
    await _keyboard(tester, 'copy');
    await _keyboard(tester, 'cut');
    expect(own.text, isNull);
    expect(phone, 'outside');
    expect(controller.text, 'secret12');
  });

  testWidgets('nothing in use, or an ask it does not know: nothing happens', (
    tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: Scaffold()));
    await _keyboard(tester, 'copy');
    await field(tester, 'Achieng');
    await _keyboard(tester, 'share');
    expect(own.text, isNull);
    expect(phone, 'outside');
  });

  testWidgets("the note editor: the keyboard's Copy, Cut and Paste use "
      "Scarab's clipboard", (tester) async {
    // As main() does: the note editor's rich paste asks Scarab's
    // clipboard first.
    final before = ClipboardServiceProvider.instance;
    ClipboardServiceProvider.setInstance(QuillClipboardGate(before, own));
    addTearDown(() => ClipboardServiceProvider.setInstance(before));
    final controller = QuillController.basic()
      ..document.insert(0, 'Achieng 150/95');
    final focus = FocusNode();
    addTearDown(controller.dispose);
    addTearDown(focus.dispose);
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates:
            FlutterQuillLocalizations.localizationsDelegates,
        home: Scaffold(
          body: QuillEditor.basic(
            controller: controller,
            focusNode: focus,
            config: const QuillEditorConfig(
              autoFocus: true,
              contextMenuBuilder: scarabNoteMenu,
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    focus.requestFocus();
    await tester.pump();
    controller.updateSelection(
      const TextSelection(baseOffset: 0, extentOffset: 7),
      ChangeSource.local,
    );
    await tester.pump();
    await _keyboard(tester, 'copy');
    await tester.pump();
    expect(own.text, 'Achieng');
    await _keyboard(tester, 'cut');
    await tester.pump();
    expect(controller.document.toPlainText(), ' 150/95\n');
    expect(phone, 'outside');
    await _keyboard(tester, 'paste');
    await tester.pumpAndSettle();
    expect(controller.document.toPlainText(), 'Achieng 150/95\n');
    // The editor's own timers end with it.
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });
}
