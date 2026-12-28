import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scarab/core/security/scarab_clipboard.dart';

/// The phone's clipboard as Flutter's platform channel sees it.
class _Phone {
  String? text;
  int? mark;
  final sent = <String>[];

  Future<ByteData?> send(ByteData? message) async {
    const codec = JSONMethodCodec();
    final call = codec.decodeMethodCall(message);
    sent.add(call.method);
    return switch (call.method) {
      'Clipboard.setData' => () {
        text = (call.arguments as Map)['text'] as String?;
        mark = (mark ?? 0) + 1;
        return codec.encodeSuccessEnvelope(null);
      }(),
      'Clipboard.getData' => codec.encodeSuccessEnvelope(
        text == null ? null : {'text': text},
      ),
      'Clipboard.hasStrings' => codec.encodeSuccessEnvelope({
        'value': text?.isNotEmpty ?? false,
      }),
      _ => codec.encodeSuccessEnvelope(null),
    };
  }

  /// Another app copies [words].
  void copiedElsewhere(String words) {
    text = words;
    mark = (mark ?? 0) + 1;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _Phone phone;
  late ScarabClipboard clip;

  setUp(() {
    phone = _Phone();
    clip = ScarabClipboard(systemMark: () async => phone.mark);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      ..setMockMessageHandler(
        SystemChannels.platform.name,
        (m) =>
            clip.intercept(SystemChannels.platform.name, m, phone.send) ??
            phone.send(m),
      )
      ..setMockMessageHandler(
        SystemChannels.processText.name,
        (m) =>
            clip.intercept(SystemChannels.processText.name, m, (_) => null) ??
            Future.value(
              const StandardMethodCodec().encodeSuccessEnvelope({
                'translate': 'Translate',
              }),
            ),
      );
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      ..setMockMessageHandler(SystemChannels.platform.name, null)
      ..setMockMessageHandler(SystemChannels.processText.name, null);
  });

  test('a copy stays in Scarab and pastes there', () async {
    phone.copiedElsewhere('from another app');
    await Clipboard.setData(const ClipboardData(text: 'Achieng, BP 150/95'));
    expect(phone.text, 'from another app');
    expect(phone.sent, isNot(contains('Clipboard.setData')));
    expect(clip.text, 'Achieng, BP 150/95');
    expect(
      (await Clipboard.getData(Clipboard.kTextPlain))?.text,
      'Achieng, BP 150/95',
    );
    expect(await Clipboard.hasStrings(), isTrue);
  });

  test("a copy in another app after Scarab's own pastes in", () async {
    await Clipboard.setData(const ClipboardData(text: 'mine'));
    phone.copiedElsewhere('a dose from a guideline');
    expect(
      (await Clipboard.getData(Clipboard.kTextPlain))?.text,
      'a dose from a guideline',
    );
  });

  test('with nothing of its own, paste and hasStrings ask the phone', () async {
    expect(await Clipboard.getData(Clipboard.kTextPlain), isNull);
    expect(await Clipboard.hasStrings(), isFalse);
    phone.copiedElsewhere('outside words');
    expect(
      (await Clipboard.getData(Clipboard.kTextPlain))?.text,
      'outside words',
    );
    expect(await Clipboard.hasStrings(), isTrue);
  });

  test("cleared: its own words are gone, the phone's paste again", () async {
    phone.copiedElsewhere('outside');
    await Clipboard.setData(const ClipboardData(text: 'mine'));
    clip.clear();
    expect(clip.text, isNull);
    expect((await Clipboard.getData(Clipboard.kTextPlain))?.text, 'outside');
  });

  test("a phone clipboard that cannot be read leaves Scarab's own", () async {
    clip = ScarabClipboard(systemMark: () async => null);
    phone.text = 'outside';
    await Clipboard.setData(const ClipboardData(text: 'mine'));
    expect((await Clipboard.getData(Clipboard.kTextPlain))?.text, 'mine');
    expect(phone.text, 'outside');
  });

  test('Share never reaches the phone', () async {
    await SystemChannels.platform.invokeMethod<void>('Share.invoke', 'words');
    expect(phone.sent, isEmpty);
  });

  test("the phone's text actions are never listed or run", () async {
    expect(await DefaultProcessTextService().queryTextActions(), isEmpty);
    expect(
      await DefaultProcessTextService().processTextAction(
        'translate',
        'words',
        true,
      ),
      isNull,
    );
  });

  test('anything else goes through', () async {
    await SystemChannels.platform.invokeMethod<void>(
      'HapticFeedback.vibrate',
    );
    expect(phone.sent, ['HapticFeedback.vibrate']);
  });

  test('a new person signed in, or none, empties it; the same person '
      'keeps it', () async {
    clip.sessionChanged('a');
    await Clipboard.setData(const ClipboardData(text: 'mine'));
    clip.sessionChanged('a');
    expect(clip.text, 'mine');
    clip.sessionChanged(null);
    expect(clip.text, isNull);
    await Clipboard.setData(const ClipboardData(text: 'mine again'));
    clip.sessionChanged('b');
    expect(clip.text, isNull);
  });

  test("a phone clipboard cleared after Scarab's copy leaves Scarab's own "
      'words to paste', () async {
    phone.copiedElsewhere('the recovery code');
    await Clipboard.setData(const ClipboardData(text: 'mine'));
    phone
      ..text = null
      ..mark = null;
    expect((await Clipboard.getData(Clipboard.kTextPlain))?.text, 'mine');
  });

  test('Look Up and Search Web never reach the phone', () async {
    await SystemChannels.platform.invokeMethod<void>('LookUp.invoke', 'w');
    await SystemChannels.platform.invokeMethod<void>('SearchWeb.invoke', 'w');
    expect(phone.sent, isEmpty);
  });

  test('the messenger answers the clipboard and passes the rest on', () async {
    final passed = <String>[];
    final messenger = ClipboardGateMessenger(_Delegate(passed), clip);
    const codec = JSONMethodCodec();
    await messenger.send(
      SystemChannels.platform.name,
      codec.encodeMethodCall(
        const MethodCall('Clipboard.setData', {'text': 'x'}),
      ),
    );
    await messenger.send(
      SystemChannels.platform.name,
      codec.encodeMethodCall(const MethodCall('HapticFeedback.vibrate')),
    );
    await messenger.send('scarab/keyvault', null);
    expect(clip.text, 'x');
    expect(passed, ['flutter/platform', 'scarab/keyvault']);
  });

  test('one recovery keeps the phone clipboard; its end clears it', () async {
    final calls = <String>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(ScarabClipboard.channel, (call) async {
          calls.add(call.method);
          return null;
        });
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(ScarabClipboard.channel, null),
    );
    clip
      ..sessionChanged('recovery')
      ..sessionChanged('recovery');
    await Future<void>.delayed(Duration.zero);
    expect(calls, isEmpty);
    clip.sessionChanged(null);
    await Future<void>.delayed(Duration.zero);
    expect(calls, ['clearIfOurs']);
  });
}

class _Delegate extends BinaryMessenger {
  _Delegate(this.passed);

  final List<String> passed;

  @override
  Future<ByteData?>? send(String channel, ByteData? message) {
    passed.add(channel);
    return Future.value();
  }

  @override
  Future<void> handlePlatformMessage(
    String channel,
    ByteData? data,
    PlatformMessageResponseCallback? callback,
  ) async {}

  @override
  void setMessageHandler(String channel, MessageHandler? handler) {}
}
