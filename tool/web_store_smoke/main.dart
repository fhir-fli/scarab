// The web store smoke: built by tool/web_store_smoke.sh with
// `flutter build web -t tool/web_store_smoke/main.dart
// --dart-define=SCARAB_WEB_DEMO=true` and loaded in headless Chromium.
// It opens the store the web app opens (WebStoreOpener), searches for a
// Patient by name, creates one, and searches again, through FhirStore.
// Every step is one console line starting `SMOKE `; the script reads them.
// FAKE DATA ONLY: the patient is invented.
import 'package:fhir_r4/fhir_r4.dart';
import 'package:flutter/widgets.dart';
import 'package:scarab/core/security/web_store_opener.dart';

const _family = 'Smoketest-Webstore';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    final opener = WebStoreOpener();
    final store = await opener.open('not-a-key');
    _say('opened storage=${opener.storage}');
    Future<List<Resource>> byName() => store.search(
      resourceType: 'Patient',
      parameters: {
        'family': [_family],
      },
    );
    final before = await byName();
    _say('before=${before.length}');
    final created = await store.create(
      Patient(
        name: [
          HumanName(
            family: _family.toFhirString,
            given: ['Ada'.toFhirString],
          ),
        ],
        birthDate: FhirDate.fromString('1970-01-01'),
      ),
    );
    _say('created id=${created.id} version=${created.meta?.versionId}');
    final after = await byName();
    final ids = after.map((r) => r.id.toString()).toList();
    _say(
      'after=${after.length} found_created=${ids.contains('${created.id}')}',
    );
    final other = await store.search(
      resourceType: 'Patient',
      parameters: {
        'family': ['Nobody-By-This-Name'],
      },
    );
    _say('other_name=${other.length}');
    await store.db.close();
    _say('DONE');
  } on Object catch (e, s) {
    _say('FAIL $e\n$s');
  }
}

void _say(String line) {
  // ignore: avoid_print
  print('SMOKE $line');
}
