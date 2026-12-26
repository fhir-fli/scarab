// Measures, on a phone, where first setup's time goes after the second PIN
// (SessionController.createFirstAccount): the two Argon2id key derivations
// (the PIN's and the recovery code's, OWASP minimum settings), making the
// encrypted store, and the whole call. The vault is the in-memory one, so
// the phone's hardware keystore is not in these numbers. Run alone:
//
//   flutter drive --profile --driver=test_driver/integration_test.dart \
//     --target=integration_test/first_setup_time_test.dart -d SERIAL
//
// Prints one line per timing: SETUP_TIME<TAB>what<TAB>round<TAB>ms.
// Round 0 is the first of each, printed but not a warm repeat.
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:scarab/core/security/file_store_opener.dart';
import 'package:scarab/core/security/pin_wrap.dart';
import 'package:scarab/core/security/session.dart';

import '../test/helpers/helpers.dart';

const _rounds = 5;

void _say(String what, int round, Stopwatch t) =>
    // ignore: avoid_print
    print('SETUP_TIME\t$what\t$round\t${t.elapsedMicroseconds / 1000}');

Uint8List _bytes(int n) {
  final r = Random.secure();
  return Uint8List.fromList(List<int>.generate(n, (_) => r.nextInt(256)));
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  test('first setup: where the time goes', () async {
    for (var round = 0; round <= _rounds; round++) {
      // One Argon2id wrap, as each of the PIN and the recovery code get.
      var t = Stopwatch()..start();
      await const PinWrap().wrap(
        storeKey: _bytes(32),
        pin: '482917',
        salt: _bytes(16),
        accountId: 'timing',
        params: KdfParams.owaspMinimum,
      );
      _say('argon2id_wrap', round, t);

      // Making a new encrypted store and its tables.
      final dir = Directory.systemTemp.createTempSync('setup_time');
      t = Stopwatch()..start();
      final store = await FileStoreOpener(
        File('${dir.path}/scarab.db'),
      ).open(_bytes(32));
      _say('store_create', round, t);
      await store.close();
      dir.deleteSync(recursive: true);

      // The whole call, with the real Argon2id settings and with the
      // tests' fast ones: the difference is what the derivations cost
      // inside it.
      for (final (name, kdf) in [
        ('setup_owasp', KdfParams.owaspMinimum),
        ('setup_fastkdf', fastKdf),
      ]) {
        final rig = await SessionRig.create();
        final c = ProviderContainer(overrides: rig.overrides(kdf: kdf).cast());
        final ctl = c.read(sessionProvider.notifier);
        await ctl.start();
        t = Stopwatch()..start();
        await ctl.createFirstAccount(
          work: clinicianWork,
          name: 'Test Clinician',
          pin: '482917',
        );
        _say(name, round, t);
        await ctl.lock();
        c.dispose();
      }
    }
  }, timeout: const Timeout(Duration(minutes: 10)));
}
