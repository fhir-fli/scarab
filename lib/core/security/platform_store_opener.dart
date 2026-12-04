// The store opener for this platform: on a device the encrypted file
// (store_opener_io.dart), in a browser drift's web database, fake data
// only (store_opener_web.dart).
export 'package:scarab/core/security/store_opener_web.dart'
    if (dart.library.io) 'package:scarab/core/security/store_opener_io.dart';
