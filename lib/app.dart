import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scarab/core/language/language_choice.dart';
import 'package:scarab/core/routing/router.dart';
import 'package:scarab/core/security/platform_key_vault.dart';
import 'package:scarab/core/security/scarab_clipboard.dart';
import 'package:scarab/core/security/session.dart';
import 'package:scarab/core/theme/scarab_theme.dart';
import 'package:scarab/core/time/clinical_clock.dart';
import 'package:scarab/features/auth/screens/recovery_screens.dart';
import 'package:scarab/features/auth/screens/sign_in_screens.dart';
import 'package:scarab/features/chart/draft_rebuild.dart';
import 'package:scarab/features/language/language_screen.dart';
import 'package:scarab/l10n/l10n.dart';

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
    switch (state) {
      // A timer does not fire while the phone sleeps: check on return.
      case AppLifecycleState.resumed:
        unawaited(ref.read(sessionProvider.notifier).cameToForeground());
      // Out of sight: another app, the home screen, or the screen turned
      // off. Flutter enters hidden before paused (synthesized on Android
      // and iOS; AppLifecycleState docs, sky_engine platform_dispatcher
      // .dart); both lock in case one is skipped, and a second lock does
      // nothing. Handing off to the phone's own camera app would lock too:
      // a photo screen must take the picture inside Scarab.
      case AppLifecycleState.hidden:
      case AppLifecycleState.paused:
        unawaited(ref.read(sessionProvider.notifier).lockInBackground());
      // Inactive is still on screen: the notification shade, a call coming
      // in, the app switcher, a system dialog such as the phone's own
      // fingerprint or face prompt (same docs). No lock.
      case AppLifecycleState.inactive:
      case AppLifecycleState.detached:
    }
  }

  @override
  Widget build(BuildContext context) {
    // Words copied in Scarab are the signed-in person's: gone at lock and
    // sign-out, and never pasted by the next person.
    ref.listen(
      sessionProvider,
      (_, next) => ScarabClipboard.instance.sessionChanged(switch (next) {
        SessionUnlocked(:final account) => account.id,
        // One recovery, start to end: its new code, copied for a password
        // manager, stays through Done.
        SessionRecovering() => 'recovery',
        _ => null,
      }),
    );
    // Kept alive while the app runs: a draft note of the signed-in
    // person's that lost in a sync gets its words back (it shows nothing).
    ref.watch(draftRebuildProvider);
    final session = ref.watch(sessionProvider);
    final chosen = ref.watch(languageChoiceProvider);
    // No language is first (bumblebee ADR-015): with no choice made and
    // none of the phone's languages here, the reader picks one before
    // anything else.
    final pickFirst =
        chosen == null &&
        matchSupported(
              WidgetsBinding.instance.platformDispatcher.locales,
              AppLocalizations.supportedLocales,
            ) ==
            null;
    // A new recovery code, or recovery notices not yet read, come before
    // any screen with records.
    final Widget? cover = switch (session) {
      SessionUnlocked(:final recoveryCode?) => RecoveryCodeScreen(
        code: recoveryCode,
      ),
      SessionUnlocked(:final notices) when notices.isNotEmpty =>
        RecoveryNoticesScreen(notices: notices),
      // Someone else set this PIN (HL7 EHR-S FM TI.1.1-09).
      SessionUnlocked(:final account) when account.mustChangePin =>
        const ChangePinScreen(),
      _ => null,
    };
    if (session is SessionUnlocked && cover == null && !pickFirst) {
      // Keyed by the sign-in, so every sign-in starts at the hub with a
      // fresh router and nothing left from the last person's screens.
      return _SignedInApp(key: ValueKey(session.signedInAt));
    }
    return MaterialApp(
      onGenerateTitle: (context) => context.l10n.appTitle,
      theme: ScarabTheme.light(),
      darkTheme: ScarabTheme.dark(),
      debugShowCheckedModeBanner: false,
      locale: chosen,
      localizationsDelegates: appLocalizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      // A touch is use while signed in or recovering (touch ignores the
      // rest), so writing a code down does not run into the idle lock.
      builder: (context, child) => clinicalClock(
        _withVaultWords(context),
        Listener(
          behavior: HitTestBehavior.translucent,
          onPointerDown: (_) => ref.read(sessionProvider.notifier).touch(),
          child: child,
        ),
      ),
      home: pickFirst
          ? const LanguageScreen()
          : switch (session) {
              SessionStarting() => const StartingScreen(),
              SessionUnavailable(:final status) => UnavailableScreen(
                status: status,
              ),
              SessionNeedsFirstAccount() => const FirstAccountScreen(),
              final SessionLocked locked => SignInScreen(locked: locked),
              final SessionRecovering r => RecoveryScreen(session: r),
              SessionUnlocked() => cover!,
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
    onGenerateTitle: (context) => context.l10n.appTitle,
    theme: ScarabTheme.light(),
    darkTheme: ScarabTheme.dark(),
    locale: ref.watch(languageChoiceProvider),
    localizationsDelegates: appLocalizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    routerConfig: _router.config(),
    debugShowCheckedModeBanner: false,
    // Any touch anywhere is use: it restarts the 15-minute idle clock.
    builder: (context, child) => clinicalClock(
      _withVaultWords(context),
      Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: (_) => ref.read(sessionProvider.notifier).touch(),
        child: child,
      ),
    ),
  );
}

/// Gives the phone's own prompt the reader's words, and returns [context].
BuildContext _withVaultWords(BuildContext context) {
  final l10n = context.l10n;
  PlatformKeyVault.words = VaultPromptWords(
    title: l10n.vaultPromptTitle,
    verifyTitle: l10n.verifyTitle,
    screenLock: l10n.vaultPromptScreenLock,
    screenLockNote: l10n.vaultPromptScreenLockNote,
    biometric: l10n.vaultPromptBiometric,
    usePin: l10n.vaultPromptUsePin,
    retry: l10n.vaultPromptRetry,
  );
  return context;
}
