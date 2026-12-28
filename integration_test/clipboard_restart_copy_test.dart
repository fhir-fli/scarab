// First half of tool/device_tests/run_clipboard_restart.sh: puts the
// recovery code on the phone's clipboard, then ends, and the test process
// with it, as Android stopping Scarab while the person is in the password
// manager would. The second half (clipboard_restart_back_test.dart) is a
// fresh Scarab.
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:scarab/core/security/scarab_clipboard.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  test('copy the recovery code, then stop', () async {
    await ScarabClipboard().copySensitive('ABCD EFGH IJKL');
    final described = await ScarabClipboard.channel
        .invokeMapMethod<String, Object?>('describeClip');
    expect(described?['label'], 'Scarab recovery code');
    // ignore: avoid_print
    print('CLIP_TEST\tcopied_then_stop\t$described');
  });
}
