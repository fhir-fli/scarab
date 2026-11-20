import 'package:material_ui/material_ui.dart';
import 'package:scarab/l10n/app_localizations.dart';

export 'package:scarab/l10n/app_localizations.dart';

/// This app's strings, then material_ui's own for its widgets (not the
/// generated list, which names flutter_localizations' deprecated ones).
const List<LocalizationsDelegate<dynamic>> appLocalizationsDelegates = [
  AppLocalizations.delegate,
  ...GlobalMaterialLocalizations.delegates,
];

/// The reader's language, from any widget: `context.l10n.signInWhoAreYou`.
extension L10nContext on BuildContext {
  AppLocalizations get l10n => AppLocalizations.of(this);
}
