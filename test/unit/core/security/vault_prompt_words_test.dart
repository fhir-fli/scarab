import 'package:flutter_test/flutter_test.dart';
import 'package:scarab/core/security/key_vault.dart';
import 'package:scarab/core/security/platform_key_vault.dart';

void main() {
  // 2026-11-30: a tester typed the Scarab password into the phone's own
  // screen-lock prompt. The screen-lock prompt must say it is not Scarab's.
  const words = VaultPromptWords();

  test('screen-lock prompt says it is not the Scarab PIN or password', () {
    final args = words.toArgs(VaultGate.screenLock);
    expect(args['subtitle'], 'Use the code that unlocks this phone');
    expect(args['description'], 'This is not your Scarab PIN or password.');
    expect(args.containsKey('cancel'), isFalse);
  });

  test('fingerprint prompt carries no such line, and keeps its way back', () {
    final args = words.toArgs(VaultGate.biometric);
    expect(args['subtitle'], 'Use your fingerprint or face');
    expect(args.containsKey('description'), isFalse);
    expect(args['cancel'], 'Use PIN or password');
  });

  // 2026-12-08: the OnePlus's StrongBox drops an operation left open over
  // about 20 s, so the phone asks once more; the second prompt says why.
  test('both prompts carry the words for a second try', () {
    for (final gate in VaultGate.values) {
      expect(
        words.toArgs(gate)['retry'],
        'That took too long. Please try again.',
      );
    }
  });
}
