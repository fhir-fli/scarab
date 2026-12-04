import 'package:scarab/core/security/session.dart';
import 'package:scarab/core/security/web_store_opener.dart';

/// The browser's store: drift's web database, unencrypted, opened only in
/// a build for fake data ([scarabWebDemoFakeDataOnly]). [supportDir] is not
/// used: a browser has no directory.
StoreOpener platformStoreOpener(String supportDir) => WebStoreOpener();
