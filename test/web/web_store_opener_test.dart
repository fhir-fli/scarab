@TestOn('browser')
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:scarab/core/security/web_store_opener.dart';

/// The web store is not encrypted, so it opens only in a build marked as
/// holding fake data (`--dart-define=SCARAB_WEB_DEMO=true`). Run with
/// `flutter test --platform chrome test/web` (any Chromium, through
/// CHROME_EXECUTABLE). That it opens, writes and finds a Patient when the
/// flag is set is `tool/web_store_smoke.sh`, which needs the drift files
/// served.
void main() {
  test('a build without the flag is not a fake-data build', () {
    expect(scarabWebDemoFakeDataOnly, isFalse);
  });

  test('the store refuses to open without the fake-data flag', () async {
    await expectLater(
      WebStoreOpener().open('any passphrase'),
      throwsA(isA<WebStoreRefused>()),
    );
  });
}
