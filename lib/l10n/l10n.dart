import 'package:flutter/foundation.dart' show SynchronousFuture;
import 'package:flutter_quill/flutter_quill.dart'
    show FlutterQuillLocalizations;
import 'package:intl/intl.dart' show DateFormat;
import 'package:material_ui/material_ui.dart';
import 'package:scarab/l10n/app_localizations.dart';
import 'package:scarab/l10n/flutter_text/flutter_text.dart';

export 'package:scarab/l10n/app_localizations.dart';

/// This app's strings, then material_ui's own for its widgets (not the
/// generated list, which names flutter_localizations' deprecated ones).
///
/// Material has its own text (the back button's tooltip, the copy and paste
/// menu, the date picker) in about eighty languages. For a language of ours
/// it lacks, we write that text ourselves where we can (Haitian Creole, in
/// flutter_text/); a language with neither borrows the text of the language
/// its translation file names in `borrowedLanguage`, so adding a language
/// stays a file and no code (bumblebee ADR-015).
final List<LocalizationsDelegate<dynamic>> appLocalizationsDelegates = [
  AppLocalizations.delegate,
  for (final d in GlobalMaterialLocalizations.delegates) _Borrowing(d),
  // The note editor's own text (its formatting row's tooltips, the link
  // and colour dialogs), borrowed the same way: flutter_quill 11.6.0 has
  // no Haitian Creole, so Kreyòl uses its borrowed language's.
  const _Borrowing(FlutterQuillLocalizations.delegate),
];

/// Loads [inner]'s localizations for every language of ours: Flutter's own
/// where it has them, else ours, else those of the language ours borrows
/// from. The widgets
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
  Future<dynamic> load(Locale locale) {
    if (inner.isSupported(locale)) return inner.load(locale);
    final own = ownFlutterText(locale, inner.type);
    if (own != null) return SynchronousFuture<dynamic>(own);
    return inner.load(Locale(lookupAppLocalizations(locale).borrowedLanguage));
  }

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
