import 'dart:io';

import 'package:scarab/core/fhir/fhir_store.dart';
import 'package:scarab/core/security/session.dart';

/// The store as an encrypted file: SQLCipher through sqlite3mc, opened by
/// fhirant_db's `openStoreFile`, the one place a store's cipher, journal
/// and sync level are set, with SQLite on its own isolate.
class FileStoreOpener implements StoreOpener {
  FileStoreOpener(this.file);

  final File file;

  @override
  Future<DeviceStore> open(String passphrase) {
    file.parent.createSync(recursive: true);
    return DeviceStore.openFile(file, passphrase);
  }

  @override
  Future<void> destroy() async {
    for (final suffix in ['', '-wal', '-shm', '-journal']) {
      final f = File('${file.path}$suffix');
      if (f.existsSync()) f.deleteSync();
    }
  }
}
