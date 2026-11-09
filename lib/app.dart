import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:scarab/core/routing/router.dart';
import 'package:scarab/core/security/session.dart';
import 'package:scarab/core/theme/scarab_theme.dart';
import 'package:scarab/features/auth/screens/sign_in_screens.dart';

/// The app shows records only while someone is signed in. Otherwise it is
/// one of the sign-in screens, and no screen that reads records exists.
class ScarabApp extends ConsumerStatefulWidget {
  const ScarabApp({super.key});

  @override
  ConsumerState<ScarabApp> createState() => _ScarabAppState();
}

class _ScarabAppState extends ConsumerState<ScarabApp>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(ref.read(sessionProvider.notifier).start());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // A timer does not fire while the phone sleeps: check on return.
    if (state == AppLifecycleState.resumed) {
      unawaited(ref.read(sessionProvider.notifier).checkLimits());
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionProvider);
    if (session is SessionUnlocked) {
      // Keyed by the sign-in, so every sign-in starts at the hub with a
      // fresh router and nothing left from the last person's screens.
      return _SignedInApp(key: ValueKey(session.signedInAt));
    }
    return MaterialApp(
      title: 'Scarab',
      theme: ScarabTheme.light(),
      darkTheme: ScarabTheme.dark(),
      debugShowCheckedModeBanner: false,
      home: switch (session) {
        SessionStarting() => const StartingScreen(),
        SessionUnavailable(:final status) => UnavailableScreen(status: status),
        SessionNeedsFirstAccount() => const FirstAccountScreen(),
        final SessionLocked locked => SignInScreen(locked: locked),
        SessionUnlocked() => const StartingScreen(),
      },
    );
  }
}

class _SignedInApp extends ConsumerStatefulWidget {
  const _SignedInApp({super.key});

  @override
  ConsumerState<_SignedInApp> createState() => _SignedInAppState();
}

class _SignedInAppState extends ConsumerState<_SignedInApp> {
  final _router = AppRouter();

  @override
  Widget build(BuildContext context) => MaterialApp.router(
    title: 'Scarab',
    theme: ScarabTheme.light(),
    darkTheme: ScarabTheme.dark(),
    routerConfig: _router.config(),
    debugShowCheckedModeBanner: false,
    // Any touch anywhere is use: it restarts the 15-minute idle clock.
    builder: (context, child) => Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) => ref.read(sessionProvider.notifier).touch(),
      child: child,
    ),
  );
}
