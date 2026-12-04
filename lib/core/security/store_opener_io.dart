import 'dart:io';

import 'package:scarab/core/security/file_store_opener.dart';
import 'package:scarab/core/security/session.dart';

/// The device's store: the encrypted file under the app's private
/// directory [supportDir].
StoreOpener platformStoreOpener(String supportDir) =>
    FileStoreOpener(File('$supportDir/scarab_data/scarab.db'));
