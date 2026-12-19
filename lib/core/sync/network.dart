import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Whether the phone has any network connection now: Wi-Fi, mobile data,
/// Ethernet or the like (connectivity_plus). Says nothing about whether
/// the main server can be reached through it (connectivity_plus README:
/// "You should not rely on the current connectivity status to decide
/// whether you can reliably make a network request"). Scarab uses it only
/// to choose the words for why nothing can be sent (Miami screens' Lock
/// dialog, 2026-12-18). Replaced in tests.
final networkUpProvider = Provider<Future<bool> Function()>(
  (ref) => () async {
    final now = await Connectivity().checkConnectivity();
    return !now.every((c) => c == ConnectivityResult.none);
  },
);

/// Fires each time the phone gets a network back after having none
/// (connectivity_plus `onConnectivityChanged`): the records sync tries
/// then rather than waiting for its timer. A failure to watch is dropped:
/// the timer still runs. Replaced in tests.
final networkBackProvider = Provider<Stream<void>>((ref) {
  var down = false;
  return Connectivity().onConnectivityChanged
      .map((now) => now.every((c) => c == ConnectivityResult.none))
      .where((isDown) {
        final back = down && !isDown;
        down = isDown;
        return back;
      })
      .map<void>((_) {})
      .handleError((Object _) {});
});

/// How often the records sync runs while a session is open, besides at
/// sign-in, after each save and when the network comes back (RecordsSync).
/// Null: no timer (tests). The choice and its sources: RecordsSync.
final syncEveryProvider = Provider<Duration?>(
  (ref) => const Duration(minutes: 15),
);
