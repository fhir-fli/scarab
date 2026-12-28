// flutter_quill marks its clipboard service experimental; Scarab pins
// flutter_quill to exactly 11.6.0 (pubspec.yaml), and
// test/unit/features/chart/note_clipboard_test.dart checks the gate.
// ignore_for_file: experimental_member_use

import 'dart:typed_data';

import 'package:flutter_quill/internal.dart'
    show ClipboardService, ClipboardServiceProvider;
import 'package:scarab/core/security/scarab_clipboard.dart';

/// flutter_quill's rich clipboard (HTML, Markdown, pictures) kept to paste
/// in only: its reads of the phone's clipboard, by quill_native_bridge's
/// own channel rather than Flutter's, answer nothing while Scarab's own
/// copy is newer, so a paste takes Scarab's own words as a plain-text
/// paste does ([ScarabClipboard.systemIsNewer]); and a picture is never
/// copied out. flutter_quill 11.6.0 QuillController.clipboardPaste tries
/// HTML, then Markdown, then pictures, then plain text; its plain text and
/// its own copy go through Flutter's clipboard, which [ScarabClipboard]
/// answers.
class QuillClipboardGate extends ClipboardService {
  QuillClipboardGate(this._phone, this._clipboard);

  /// Puts the gate in front of flutter_quill's clipboard service, once.
  static void install([ScarabClipboard? clipboard]) {
    final current = ClipboardServiceProvider.instance;
    if (current is QuillClipboardGate) return;
    ClipboardServiceProvider.setInstance(
      QuillClipboardGate(current, clipboard ?? ScarabClipboard.instance),
    );
  }

  final ClipboardService _phone;
  final ScarabClipboard _clipboard;

  Future<T?> _ifPhoneNewer<T>(Future<T?> Function() read) async =>
      await _clipboard.systemIsNewer() ? read() : null;

  @override
  Future<String?> getHtmlText() => _ifPhoneNewer(_phone.getHtmlText);

  @override
  Future<String?> getHtmlFile() => _ifPhoneNewer(_phone.getHtmlFile);

  @override
  Future<String?> getMarkdownFile() => _ifPhoneNewer(_phone.getMarkdownFile);

  @override
  Future<Uint8List?> getImageFile() => _ifPhoneNewer(_phone.getImageFile);

  @override
  Future<Uint8List?> getGifFile() => _ifPhoneNewer(_phone.getGifFile);

  @override
  Future<void> copyImage(Uint8List imageBytes) async {}
}
