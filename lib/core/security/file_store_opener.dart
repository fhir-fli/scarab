import 'dart:io';

import 'package:fhirant_db/fhirant_db.dart' show FhirAntDb, openStoreFile;
import 'package:scarab/core/fhir/fhir_store.dart';
import 'package:scarab/core/security/session.dart';

/// The store as an encrypted file: SQLCipher through sqlite3mc, opened by
/// fhirant_db's `openStoreFile`, the one place a store's cipher, journal
/// and sync level are set, with SQLite on its own isolate.
class FileStoreOpener implements StoreOpener {
  FileStoreOpener(this.file);

  final File file;

  @override
  Future<FhirStore> open(String passphrase) async {
    file.parent.createSync(recursive: true);
    final db = FhirAntDb(openStoreFile(file, passphrase));
    try {
      // The first statement reads the file: a wrong key fails here.
      await db.initialize();
    } catch (_) {
      await db.close();
      rethrow;
    }
    return FhirStore(db);
  }

  @override
  Future<void> destroy() async {
    for (final suffix in ['', '-wal', '-shm', '-journal']) {
      final f = File('${file.path}$suffix');
      if (f.existsSync()) f.deleteSync();
    }
  }
}
