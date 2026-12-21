// Measures, on a phone or emulator, how long opening the store takes under
// a passphrase made of the key (SQLCipher's PBKDF2, 256,000 rounds) and
// under the raw key (no key derivation), the change of the raw-store-key
// branch. Run alone:
//
//   flutter test integration_test/store_open_time_test.dart -d SERIAL
//
// Prints one line per open: STORE_OPEN<TAB>way<TAB>round<TAB>microseconds.
// Each way gets its own new store; the rounds alternate the two ways, so
// neither always runs first. The first open of each way makes its store
// and is not a reopen; it is printed as round 0.
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:fhirant_db/fhirant_db.dart'
    show FhirAntDb, openStoreFile, openStoreFileRawKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

const _rounds = 10;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  test('store open time: passphrase against raw key', () async {
    final dir = Directory.systemTemp.createTempSync('open_time');
    addTearDown(() => dir.deleteSync(recursive: true));
    final random = Random.secure();
    final key = Uint8List.fromList(
      List<int>.generate(32, (_) => random.nextInt(256)),
    );
    final ways = <String, FhirAntDb Function()>{
      'passphrase': () => FhirAntDb(
        openStoreFile(File('${dir.path}/p.db'), base64Url.encode(key)),
      ),
      'raw': () =>
          FhirAntDb(openStoreFileRawKey(File('${dir.path}/r.db'), key)),
    };

    Future<void> openOnce(String way, int round) async {
      final t = Stopwatch()..start();
      final db = ways[way]!();
      // The first statement reads the file, as DeviceStore.openFile does.
      await db.initialize();
      final us = t.elapsedMicroseconds;
      await db.close();
      // ignore: avoid_print
      print('STORE_OPEN\t$way\t$round\t$us');
    }

    for (final way in ways.keys) {
      await openOnce(way, 0);
    }
    for (var r = 1; r <= _rounds; r++) {
      final order = r.isOdd ? ['passphrase', 'raw'] : ['raw', 'passphrase'];
      for (final way in order) {
        await openOnce(way, r);
      }
    }
  });
}
