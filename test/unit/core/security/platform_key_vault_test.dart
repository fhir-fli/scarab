import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scarab/core/security/key_vault.dart';
import 'package:scarab/core/security/platform_key_vault.dart';

// What the app sends the phone's vault code. Storing under the screen lock
// shows no prompt on either platform (Android: sealed with the public half
// of a key pair; iOS: the Secure Enclave public key), so it carries no
// prompt words; storing under the fingerprint-or-face key still prompts.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('scarab/key_vault');
  final calls = <MethodCall>[];

  setUp(() {
    calls.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          calls.add(call);
          return null;
        });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  final secret = Uint8List.fromList([1, 2, 3]);

  test('a store under the screen lock sends no prompt words', () async {
    await const PlatformKeyVault().put('account-x', secret);
    expect(calls.single.method, 'put');
    expect(
      (calls.single.arguments as Map).keys.toSet(),
      {'name', 'secret', 'gate'},
    );
  });

  test('a store under fingerprint or face sends its prompt', () async {
    await const PlatformKeyVault().put(
      'bio-x',
      secret,
      gate: VaultGate.biometric,
    );
    final args = calls.single.arguments as Map;
    expect(args['gate'], 'biometric');
    expect(args['allowed'], 5);
    expect(args.keys, containsAll(['title', 'subtitle', 'cancel']));
  });

  test('a read under the screen lock sends its prompt', () async {
    await const PlatformKeyVault().get('account-x');
    final args = calls.single.arguments as Map;
    expect(args['gate'], 'screenLock');
    expect(args.keys, containsAll(['title', 'subtitle', 'description']));
  });

  test(
    'a second fingerprint read while one is up is refused, and the open '
    "one's unmatched tries are still counted",
    () async {
      final answer = Completer<Uint8List?>();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            calls.add(call);
            return answer.future;
          });
      var first = 0;
      var second = 0;
      final open = const PlatformKeyVault().getBiometric(
        'bio-x',
        allowedFailures: 5,
        onUnmatched: () async => first++,
      );
      await pumpEventQueue();
      await expectLater(
        const PlatformKeyVault().getBiometric(
          'bio-x',
          allowedFailures: 5,
          onUnmatched: () async => second++,
        ),
        throwsA(isA<VaultCancelled>()),
      );
      // The phone reports an unmatched finger in the open prompt.
      await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .handlePlatformMessage(
            channel.name,
            channel.codec.encodeMethodCall(const MethodCall('unmatched')),
            (_) {},
          );
      expect((first, second), (1, 0));
      expect(calls, hasLength(1));
      answer.complete(secret);
      expect(await open, secret);
    },
  );
}
