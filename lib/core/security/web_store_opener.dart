import 'package:fhirant_db/fhirant_db.dart' show FhirAntDb;
import 'package:fhirant_db/web.dart'
    show deleteWebStore, openUnencryptedWebStore;
import 'package:scarab/core/fhir/fhir_store.dart';
import 'package:scarab/core/security/session.dart';

/// Whether this web build may open its store: FAKE DATA ONLY.
///
/// The web store is NOT encrypted. drift's web database runs plain
/// `sqlite3.wasm`; the encrypted build (`sqlite3mc.wasm`) needs the key set
/// inside drift's worker, which the released worker cannot do, and a
/// browser has no hardware key store to hold it (fhirant_db
/// `openUnencryptedWebStore`). So the store opens only when the build says
/// it holds demonstration data:
/// `flutter build web --dart-define=SCARAB_WEB_DEMO=true`. Never for a real
/// patient.
const scarabWebDemoFakeDataOnly = bool.fromEnvironment('SCARAB_WEB_DEMO');

/// The `sqlite3.wasm` and drift worker in `web/`, from the drift release
/// that matches the resolved drift (2.35.4, `web/DRIFT_WEB_FILES.md`).
final Uri _sqlite3Uri = Uri.parse('sqlite3.wasm');
final Uri _driftWorkerUri = Uri.parse('drift_worker.js');

/// The store in a browser: the same FhirAntDb, schema and search as on the
/// phone, kept by drift's web database (OPFS or IndexedDB) and
/// UNENCRYPTED. Refuses to open unless [fakeDataOnly] is set, which
/// defaults to [scarabWebDemoFakeDataOnly].
class WebStoreOpener implements StoreOpener {
  WebStoreOpener({
    this.databaseName = 'scarab',
    this.fakeDataOnly = scarabWebDemoFakeDataOnly,
  });

  final String databaseName;

  /// Set only by a build that holds demonstration data.
  final bool fakeDataOnly;

  /// How the last [open] keeps the data (drift's storage implementation),
  /// or null before one.
  String? storage;

  @override
  Future<FhirStore> open(String passphrase) async {
    if (!fakeDataOnly) throw const WebStoreRefused();
    // [passphrase] opens nothing here: the web store has no cipher.
    final opened = await openUnencryptedWebStore(
      databaseName,
      sqlite3Uri: _sqlite3Uri,
      driftWorkerUri: _driftWorkerUri,
    );
    storage = opened.storage.implementation;
    final db = FhirAntDb(opened.executor);
    try {
      await db.initialize();
    } catch (_) {
      await db.close();
      rethrow;
    }
    return FhirStore(db);
  }

  @override
  Future<void> destroy() => deleteWebStore(
    databaseName,
    sqlite3Uri: _sqlite3Uri,
    driftWorkerUri: _driftWorkerUri,
  );
}

/// The web store was asked to open in a build not marked as holding fake
/// data only.
class WebStoreRefused implements Exception {
  const WebStoreRefused();

  @override
  String toString() =>
      'WebStoreRefused: the web store is not encrypted and opens only in a '
      'build for fake data: --dart-define=SCARAB_WEB_DEMO=true';
}
