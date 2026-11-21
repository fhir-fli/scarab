import 'package:intl/intl.dart' show DateFormat;
import 'package:material_ui/material_ui.dart';
import 'package:scarab/l10n/app_localizations.dart';

export 'package:scarab/l10n/app_localizations.dart';

/// This app's strings, then material_ui's own for its widgets (not the
/// generated list, which names flutter_localizations' deprecated ones).
///
/// Material has its own text (the back button's tooltip, the copy and paste
/// menu, the date picker) in about eighty languages. A language of ours it
/// lacks, Haitian Creole or Sicilian, borrows that text from the language
/// its translation file names in `borrowedLanguage`, so adding a language
/// stays a file and no code (bumblebee ADR-015).
final List<LocalizationsDelegate<dynamic>> appLocalizationsDelegates = [
  AppLocalizations.delegate,
  for (final d in GlobalMaterialLocalizations.delegates) _Borrowing(d),
];

/// Loads [inner]'s localizations for every language of ours: its own where
/// it has them, else those of the language ours borrows from. The widgets
/// set carries the text direction; the every-screen test checks that each
/// language's direction is its own, so a right-to-left language borrowing
/// from a left-to-right one fails there.
class _Borrowing extends LocalizationsDelegate<dynamic> {
  const _Borrowing(this.inner);

  final LocalizationsDelegate<dynamic> inner;

  @override
  bool isSupported(Locale locale) =>
      AppLocalizations.delegate.isSupported(locale);

  @override
  Future<dynamic> load(Locale locale) => inner.load(
    inner.isSupported(locale)
        ? locale
        : Locale(lookupAppLocalizations(locale).borrowedLanguage),
  );

  @override
  bool shouldReload(_Borrowing old) => false;

  @override
  Type get type => inner.type;
}

/// The reader's language, from any widget: `context.l10n.signInWhoAreYou`.
extension L10nContext on BuildContext {
  AppLocalizations get l10n => AppLocalizations.of(this);
}

/// Dates and numbers in the reader's language where intl has its forms,
/// else in the language it borrows from (Haitian Creole writes dates as
/// French does).
extension FormatLocale on AppLocalizations {
  String get formatLocale =>
      DateFormat.localeExists(localeName) ? localeName : borrowedLanguage;
}
