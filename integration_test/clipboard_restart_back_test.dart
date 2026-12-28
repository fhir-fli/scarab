// Second half of tool/device_tests/run_clipboard_restart.sh: a fresh
// Scarab, started after the first half stopped with the recovery code on
// the phone's clipboard, clears it once in front (ScarabClipboard.kt keeps
// the copy's time on disk).
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  final phone = binding.defaultBinaryMessenger.delegate;
  const codec = JSONMethodCodec();

  Future<String?> phoneText() async {
    final reply = await phone.send(
      SystemChannels.platform.name,
      codec.encodeMethodCall(
        const MethodCall('Clipboard.getData', 'text/plain'),
      ),
    );
    return (codec.decodeEnvelope(reply!) as Map?)?['text'] as String?;
  }

  test('a fresh Scarab clears the code it left', () async {
    // In front by now; the clear retries a refused read for 10 seconds.
    await Future<void>.delayed(const Duration(seconds: 12));
    final now = await phoneText();
    expect(now ?? '', isEmpty);
    // Readable, so empty above was the clear, not a refused read.
    await phone.send(
      SystemChannels.platform.name,
      codec.encodeMethodCall(
        const MethodCall('Clipboard.setData', {'text': 'readable'}),
      ),
    );
    expect(await phoneText(), 'readable');
    // ignore: avoid_print
    print('CLIP_TEST\tcleared_after_restart\t${now ?? ''}');
  }, timeout: const Timeout(Duration(minutes: 1)));
}
