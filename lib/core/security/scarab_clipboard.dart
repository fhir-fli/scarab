import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// Words copied in Scarab stay in Scarab (164.312(a)(1); Grey 2026-12-27,
/// hipaa-program REQUEST-scarab item 15): copy and cut go to a clipboard
/// of Scarab's own, emptied when the session ends; paste takes whichever
/// was copied last, Scarab's own words or the phone's clipboard, so words
/// from other apps still paste in. Share never leaves Scarab, and the
/// phone's text actions (Translate and the like) are never offered.
///
/// Every Flutter clipboard call goes through one platform channel:
/// `Clipboard.setData`, `getData` and `hasStrings` on `flutter/platform`
/// (flutter services/clipboard.dart), as does `Share.invoke`
/// (widgets/editable_text.dart, selectable_region.dart); the text actions
/// are listed by `ProcessText.queryTextActions` on `flutter/processtext`
/// (services/process_text.dart). [intercept] answers those, so a copy by
/// any widget or package that uses Flutter's clipboard, flutter_quill's
/// included, never reaches the phone. flutter_quill's rich paste reads
/// the phone's clipboard by its own channel; [QuillClipboardGate] in
/// note_clipboard.dart keeps it to paste in only.
///
/// The one exception is the recovery code ([copySensitive]), so it can go
/// to a password manager.
class ScarabClipboard {
  ScarabClipboard({Future<int?> Function()? systemMark})
    : _systemMark = systemMark ?? _platformMark;

  /// The one the app uses ([ScarabBinding]).
  static final ScarabClipboard instance = ScarabClipboard();

  /// Scarab's own Android channel (ScarabClipboard.kt).
  static const channel = MethodChannel('scarab/clipboard');

  final Future<int?> Function() _systemMark;

  String? _text;

  /// The phone clipboard's mark when Scarab's own words were copied.
  Future<int?>? _markAtCopy;

  /// Scarab's own copied words, or null.
  String? get text => _text;

  /// Empties Scarab's own clipboard: at lock and sign-out, and whenever
  /// someone else signs in ([sessionChanged]).
  void clear() {
    _text = null;
    _markAtCopy = null;
  }

  /// A mark that changes whenever the phone's clipboard takes a copy, by
  /// any app, or null when it holds nothing or cannot be read: on Android
  /// the copy's time (ClipDescription.getTimestamp, android-36 sources),
  /// on the iPhone UIPasteboard.changeCount. Android lets only the app in
  /// front read it; Scarab is in front whenever it copies or pastes.
  static Future<int?> _platformMark() async {
    try {
      return await channel.invokeMethod<int>('systemMark');
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  /// Whether a paste takes the phone's clipboard: Scarab has nothing of its
  /// own, or the phone's clipboard took a copy after Scarab's own (its
  /// mark changed since).
  Future<bool> systemIsNewer() async {
    final atCopy = _markAtCopy;
    if (_text == null || atCopy == null) return true;
    final before = await atCopy;
    // A clip cleared since (by Scarab's 60-second clear, or Android's own
    // after an hour) is no newer copy: Scarab's own words still paste.
    final now = await _systemMark();
    return now != null && now != before;
  }

  /// Puts the recovery code on the phone's clipboard, marked sensitive
  /// (ClipDescription.EXTRA_IS_SENSITIVE, which Android's guide says copied
  /// sensitive content "must add" (developer.android.com/develop/ui/views/
  /// touch-and-input/copy-paste, read 2026-12-27); honoured from Android
  /// 13). On Android, Scarab clears it after 60 seconds while in front,
  /// when it comes back to the front, and when the session ends with it
  /// in front, each only if the phone's clipboard still holds it
  /// (ScarabClipboard.kt; measured on Android 11, 13 and 16 emulators,
  /// integration_test/clipboard_test.dart). While Scarab is away nothing
  /// of Scarab's runs: Android 13 and later clear any clip an hour of awake
  /// time after it was copied; Android 11 and 12 never do, so there it
  /// stays until Scarab is back or something else is copied. On the
  /// iPhone it is kept to that phone and dropped after 60 seconds by the
  /// phone itself (ScarabClipboard.swift; not yet built or run).
  Future<void> copySensitive(String text) async {
    try {
      await channel.invokeMethod<void>('copySensitive', text);
    } on MissingPluginException {
      return;
    }
  }

  /// Clears the recovery code from the phone's clipboard if it is still
  /// there and Scarab is in front; never clears another app's copy.
  Future<void> clearSensitive() async {
    try {
      await channel.invokeMethod<void>('clearIfOurs');
    } on MissingPluginException {
      return;
    } on PlatformException {
      return;
    }
  }

  /// Empties Scarab's own clipboard when no one is signed in any more, or
  /// someone else is: [signedIn] names who is signed in now, or is null.
  void sessionChanged(String? signedIn) {
    if (signedIn == null || signedIn != _person) clear();
    if (signedIn == null) unawaited(clearSensitive());
    _person = signedIn;
  }

  String? _person;

  static const _json = JSONMethodCodec();
  static const _standard = StandardMethodCodec();

  /// Answers a message bound for the phone on [name], or returns null to
  /// let it through to [forward]. [forward] sends a message on to the
  /// phone unchanged.
  Future<ByteData?>? intercept(
    String name,
    ByteData? message,
    Future<ByteData?>? Function(ByteData? message) forward,
  ) {
    if (message == null) return null;
    if (name == SystemChannels.platform.name) {
      final call = _json.decodeMethodCall(message);
      switch (call.method) {
        case 'Clipboard.setData':
          final args = call.arguments as Map<Object?, Object?>?;
          _text = args?['text'] as String?;
          _markAtCopy = _systemMark();
          return SynchronousFuture(_json.encodeSuccessEnvelope(null));
        case 'Clipboard.getData':
          return _getData(message, forward);
        case 'Clipboard.hasStrings':
          if (_text?.isNotEmpty ?? false) {
            return Future.value(
              _json.encodeSuccessEnvelope(<String, Object?>{'value': true}),
            );
          }
          return null;
        // Each hands the words to another app (editable_text.dart,
        // selectable_region.dart); a menu Scarab does not build, such as
        // flutter_quill's link dialog, may still offer them.
        case 'Share.invoke':
        case 'LookUp.invoke':
        case 'SearchWeb.invoke':
          return SynchronousFuture(_json.encodeSuccessEnvelope(null));
      }
      return null;
    }
    if (name == SystemChannels.processText.name) {
      final call = _standard.decodeMethodCall(message);
      switch (call.method) {
        case 'ProcessText.queryTextActions':
          return SynchronousFuture(
            _standard.encodeSuccessEnvelope(<Object?, Object?>{}),
          );
        case 'ProcessText.processTextAction':
          return SynchronousFuture(_standard.encodeSuccessEnvelope(null));
      }
    }
    return null;
  }

  Future<ByteData?> _getData(
    ByteData message,
    Future<ByteData?>? Function(ByteData? message) forward,
  ) async {
    if (await systemIsNewer()) return forward(message);
    return _json.encodeSuccessEnvelope(<String, Object?>{'text': _text});
  }
}

/// Sends everything on to [delegate] except what [clipboard] answers.
class ClipboardGateMessenger extends BinaryMessenger {
  ClipboardGateMessenger(this.delegate, this.clipboard);

  final BinaryMessenger delegate;
  final ScarabClipboard clipboard;

  @override
  Future<ByteData?>? send(String channel, ByteData? message) =>
      clipboard.intercept(
        channel,
        message,
        (m) => delegate.send(channel, m),
      ) ??
      delegate.send(channel, message);

  // Still part of BinaryMessenger, so passed on unchanged.
  @override
  Future<void> handlePlatformMessage(
    String channel,
    ByteData? data,
    PlatformMessageResponseCallback? callback,
  ) =>
      // ignore: deprecated_member_use
      delegate.handlePlatformMessage(channel, data, callback);

  @override
  void setMessageHandler(String channel, MessageHandler? handler) =>
      delegate.setMessageHandler(channel, handler);
}

/// What the phone asks of Scarab on [ScarabClipboard.channel]: the
/// keyboard's own Copy, Cut or Paste (ScarabFlutterView.kt), done as a
/// key press in the field in use would do it, so it goes through Scarab's
/// clipboard, and a field that does not allow it (a password) does
/// nothing. The recovery code copied this way stays in Scarab too: only
/// its own menu's Copy sends it to the phone ([ScarabClipboard.copySensitive]).
Future<void> keyboardAsked(MethodCall call) async {
  if (call.method != 'keyboard') return;
  final context = primaryFocus?.context;
  if (context == null) return;
  final intent = switch (call.arguments) {
    'copy' => CopySelectionTextIntent.copy,
    'cut' => const CopySelectionTextIntent.cut(SelectionChangedCause.keyboard),
    'paste' => const PasteTextIntent(SelectionChangedCause.keyboard),
    _ => null,
  };
  if (intent != null) Actions.maybeInvoke(context, intent);
}

/// The app's binding: Flutter's own, with [ScarabClipboard.instance] in
/// front of every message to the phone.
class ScarabBinding extends WidgetsFlutterBinding {
  /// Made once, first thing in main(). A device test makes its own binding
  /// before it starts the app, and puts the clipboard in front itself.
  ScarabBinding() {
    ScarabClipboard.channel.setMethodCallHandler(keyboardAsked);
  }

  @override
  BinaryMessenger createBinaryMessenger() => ClipboardGateMessenger(
    super.createBinaryMessenger(),
    ScarabClipboard.instance,
  );
}
