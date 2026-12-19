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
