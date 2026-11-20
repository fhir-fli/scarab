import 'package:material_ui/material_ui.dart' show Locale;
import 'package:scarab/core/security/session_message.dart';
import 'package:scarab/features/auth/session_message_text.dart';
import 'package:scarab/l10n/l10n.dart';

/// The app's English strings, for tests that read a message as text.
final AppLocalizations english = lookupAppLocalizations(const Locale('en'));

/// [m] as an English reader sees it.
String? englishText(SessionMessage? m) =>
    m == null ? null : sessionMessageText(english, m);
