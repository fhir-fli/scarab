// flutter_quill marks its clipboard service experimental (see
// note_clipboard.dart).
// ignore_for_file: experimental_member_use

import 'package:flutter/services.dart';
import 'package:flutter_quill/internal.dart' show ClipboardService;
import 'package:flutter_test/flutter_test.dart';
import 'package:scarab/core/security/scarab_clipboard.dart';
import 'package:scarab/features/chart/widgets/note_clipboard.dart';

class _PhoneRich extends ClipboardService {
  final copied = <Uint8List>[];

  @override
  Future<String?> getHtmlText() async => '<b>outside</b>';
  @override
  Future<String?> getHtmlFile() async => '<i>file</i>';
  @override
  Future<String?> getMarkdownFile() async => '*md*';
  @override
  Future<Uint8List?> getImageFile() async => Uint8List(1);
  @override
  Future<Uint8List?> getGifFile() async => Uint8List(2);
  @override
  Future<void> copyImage(Uint8List imageBytes) async => copied.add(imageBytes);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  var mark = 1;
  late ScarabClipboard clip;
  late _PhoneRich phone;
  late QuillClipboardGate gate;

  setUp(() {
    mark = 1;
    clip = ScarabClipboard(systemMark: () async => mark);
    phone = _PhoneRich();
    gate = QuillClipboardGate(phone, clip);
  });

  Future<void> copyInScarab() async {
    await clip.intercept(
      SystemChannels.platform.name,
      const JSONMethodCodec().encodeMethodCall(
        const MethodCall('Clipboard.setData', {'text': 'mine'}),
      ),
      (_) => null,
    );
  }

  test('nothing copied in Scarab: rich paste reads the phone', () async {
    expect(await gate.getHtmlText(), '<b>outside</b>');
    expect(await gate.getHtmlFile(), '<i>file</i>');
    expect(await gate.getMarkdownFile(), '*md*');
    expect(await gate.getImageFile(), isNotNull);
    expect(await gate.getGifFile(), isNotNull);
  });

  test("Scarab's own copy is newer: rich paste reads nothing, so the "
      "plain paste of Scarab's own words goes ahead", () async {
    await copyInScarab();
    expect(await gate.getHtmlText(), isNull);
    expect(await gate.getHtmlFile(), isNull);
    expect(await gate.getMarkdownFile(), isNull);
    expect(await gate.getImageFile(), isNull);
    expect(await gate.getGifFile(), isNull);
  });

  test(
    "a copy elsewhere after Scarab's own: rich paste reads the phone",
    () async {
      await copyInScarab();
      mark = 2;
      expect(await gate.getHtmlText(), '<b>outside</b>');
    },
  );

  test('a picture is never copied to the phone', () async {
    await gate.copyImage(Uint8List(3));
    expect(phone.copied, isEmpty);
  });
}
