import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:fhirant_db/fhirant_db.dart' show FhirAntDb, openStoreFile;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path_provider/path_provider.dart';
import 'package:scarab/core/fhir/fhir_store.dart';

/// The secure-storage entry that holds the store's key.
const storeKeyName = 'scarab_store_key';

/// Opens the device's store: the encrypted file under the app's documents
/// directory, made on first run.
///
/// The key is 32 bytes from the platform's secure random source, made once
/// and kept in the platform keystore (flutter_secure_storage), never a
/// built-in default (bumblebee ARCHITECTURE §7). It is the same scheme as
/// the fhirant app's `DatabaseService`. The file opens through fhirant_db's
/// `openStoreFile`, the one place a store's cipher, journal and sync level
/// are set, with SQLite on its own isolate.
Future<FhirStore> openDeviceStore({
  FlutterSecureStorage storage = const FlutterSecureStorage(),
}) async {
  final key = await _storeKey(storage);
  final docs = await getApplicationDocumentsDirectory();
  final dir = Directory('${docs.path}/scarab_data');
  if (!dir.existsSync()) dir.createSync(recursive: true);
  final db = FhirAntDb(openStoreFile(File('${dir.path}/scarab.db'), key));
  await db.initialize();
  return FhirStore(db);
}

Future<String> _storeKey(FlutterSecureStorage storage) async {
  final existing = await storage.read(key: storeKeyName);
  if (existing != null) return existing;
  final random = Random.secure();
  final key = base64Url.encode(
    List<int>.generate(32, (_) => random.nextInt(256)),
  );
  await storage.write(key: storeKeyName, value: key);
  return key;
}
