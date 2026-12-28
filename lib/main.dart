import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:scarab/app.dart';
import 'package:scarab/core/fhir/demo_patient.dart';
import 'package:scarab/core/language/language_choice.dart';
import 'package:scarab/core/security/account_registry.dart';
import 'package:scarab/core/security/development_key_vault.dart';
import 'package:scarab/core/security/file_store_opener.dart';
import 'package:scarab/core/security/key_vault.dart';
import 'package:scarab/core/security/pin_rules.dart';
import 'package:scarab/core/security/platform_key_vault.dart';
import 'package:scarab/core/security/scarab_clipboard.dart';
import 'package:scarab/core/security/session.dart';
import 'package:scarab/features/chart/widgets/note_clipboard.dart';
import 'package:scarab/shared/providers/store_provider.dart';

Future<void> main() {
  ScarabBinding();
  QuillClipboardGate.install();
  return runScarab();
}

/// Starts Scarab as [main] does. A device test (integration_test/) adds
/// [extra] overrides after the app's own, to stand in for what the phone
/// cannot do under test, such as the camera.
Future<void> runScarab({List<Override> extra = const []}) async {
  WidgetsFlutterBinding.ensureInitialized();
  // App-private storage, never the user-visible documents folder.
  final dir = await getApplicationSupportDirectory();
  // The records and the account list live together in scarab_data, which
  // the iPhone keeps out of its backups (AppDelegate.swift), as it keeps
  // the keys (KeyVault.swift): a backup restored on another phone would
  // bring them back without the keys that open them. Android backs up
  // nothing of the app (AndroidManifest.xml, data_extraction_rules.xml).
  final data = Directory('${dir.path}/scarab_data')
    ..createSync(recursive: true);
  final rules = await PinRules.load(rootBundle);
  final StoreOpener opener = FileStoreOpener(File('${data.path}/scarab.db'));

  runApp(
    ProviderScope(
      retry: retryUnlessRefused,
      overrides: [
        keyVaultProvider.overrideWithValue(_vault(dir)),
        accountRegistryProvider.overrideWithValue(
          AccountRegistry(File('${data.path}/accounts.json')),
        ),
        storeOpenerProvider.overrideWithValue(
          scarabDemo
              ? DemoStoreOpener(opener, [
                  await rootBundle.loadString('assets/demo_patient.json'),
                  await rootBundle.loadString('assets/demo_patients.json'),
                ])
              : opener,
        ),
        pinRulesProvider.overrideWithValue(rules),
        languageStoreProvider.overrideWithValue(
          FileLanguageStore(File('${dir.path}/language.json')),
        ),
        ...extra,
      ],
      child: const ScarabApp(),
    ),
  );
}

/// Android and iOS have the hardware vault (the iOS one,
/// `ios/Runner/KeyVault.swift`, written 2026-11-25 and not yet built or run
/// on an iPhone). A desktop debug build gets the development vault.
KeyVault _vault(Directory dir) {
  if (Platform.isIOS) return const PlatformKeyVault();
  if (Platform.isAndroid) {
    // An emulator's keystore is software only, so the app refuses it. A
    // debug build may be told to accept it, to test the rest of the vault
    // there: `--dart-define=SCARAB_EMULATOR_KEYSTORE=true`. Never in a
    // release build.
    const emulator = bool.fromEnvironment('SCARAB_EMULATOR_KEYSTORE');
    if (emulator && !kReleaseMode) return const _EmulatorKeyVault();
    return const PlatformKeyVault();
  }
  if (!kReleaseMode &&
      (Platform.isLinux || Platform.isMacOS || Platform.isWindows)) {
    return DevelopmentKeyVault(Directory('${dir.path}/development_vault'));
  }
  return NoKeyVault(Platform.operatingSystem);
}

/// The platform vault, reporting a software-only key as a development one
/// so a debug build runs on an emulator. Every other call is the real one.
class _EmulatorKeyVault extends PlatformKeyVault {
  const _EmulatorKeyVault();

  @override
  Future<VaultStatus> status() async {
    final s = await super.status();
    return s.securityLevel == VaultSecurityLevel.software
        ? VaultStatus(
            screenLockSet: s.screenLockSet,
            securityLevel: VaultSecurityLevel.development,
            platform: s.platform,
            biometric: s.biometric,
          )
        : s;
  }
}
