// Haitian Creole's own text for the parts of the screen Flutter draws
// itself: the back button's tooltip, the copy and paste menu, the date and
// time pickers. Flutter ships none for Kreyòl. DRAFT: written by Claude (AI)
// on 2026-11-21, not yet checked by a native speaker or a clinician.
//
// The members and their types are Flutter's own (material_ui 1.11.1,
// cupertino_ui 1.1.7); a member Flutter adds fails to compile here.
// Keyboard key names stay as Flutter's French, which is what the keys of
// the keyboards used in Haiti carry; the 24-hour clock and the
// day/month/year order are French too, and dates use Kreyòl month and day
// names on French patterns.
// test/unit/l10n/flutter_text_test.dart checks nothing is left in English.

import 'package:cupertino_ui/cupertino_ui.dart'
    show CupertinoLocalizations, GlobalCupertinoLocalizations;
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:intl/date_symbol_data_custom.dart';
import 'package:intl/date_symbols.dart';
import 'package:intl/date_time_patterns.dart';
import 'package:intl/intl.dart' as intl;
import 'package:material_ui/material_ui.dart';

/// Kreyòl's Flutter text of [type], or null for a type it has none of.
Object? haitianCreole(Type type) {
  _registerDates();
  if (type == MaterialLocalizations) {
    return MaterialLocalizationHt(
      fullYearFormat: intl.DateFormat.y('ht'),
      compactDateFormat: intl.DateFormat.yMd('ht'),
      shortDateFormat: intl.DateFormat.yMMMd('ht'),
      mediumDateFormat: intl.DateFormat.MMMEd('ht'),
      longDateFormat: intl.DateFormat.yMMMMEEEEd('ht'),
      yearMonthFormat: intl.DateFormat.yMMMM('ht'),
      shortMonthDayFormat: intl.DateFormat.MMMd('ht'),
      decimalFormat: intl.NumberFormat.decimalPattern('fr'),
      twoDigitZeroPaddedFormat: intl.NumberFormat('00', 'fr'),
    );
  }
  if (type == CupertinoLocalizations) {
    return CupertinoLocalizationHt(
      fullYearFormat: intl.DateFormat.y('ht'),
      dayFormat: intl.DateFormat.d('ht'),
      weekdayFormat: intl.DateFormat.E('ht'),
      mediumDateFormat: intl.DateFormat.MMMEd('ht'),
      singleDigitHourFormat: intl.DateFormat('HH', 'ht'),
      singleDigitMinuteFormat: intl.DateFormat.m('ht'),
      doubleDigitMinuteFormat: intl.DateFormat('mm', 'ht'),
      singleDigitSecondFormat: intl.DateFormat.s('ht'),
      decimalFormat: intl.NumberFormat.decimalPattern('fr'),
    );
  }
  if (type == WidgetsLocalizations) return const WidgetsLocalizationHt();
  return null;
}

/// Kreyòl month and day names on French date patterns, so `DateFormat`
/// works for 'ht' anywhere in the app. Once is enough; again is harmless.
void _registerDates() {
  // Not DateFormat.localeExists: it throws before any language's dates are
  // loaded, which is the case when Kreyòl is the first language shown.
  if (_datesRegistered) return;
  _datesRegistered = true;
  initializeDateFormattingCustom(
    locale: 'ht',
    symbols: DateSymbols(
      NAME: 'ht',
      ERAS: const ['av. J.-K.', 'ap. J.-K.'],
      ERANAMES: const ['anvan Jezi Kris', 'apre Jezi Kris'],
      NARROWMONTHS: _narrowMonths,
      STANDALONENARROWMONTHS: _narrowMonths,
      MONTHS: _months,
      STANDALONEMONTHS: _months,
      SHORTMONTHS: _shortMonths,
      STANDALONESHORTMONTHS: _shortMonths,
      WEEKDAYS: _weekdays,
      STANDALONEWEEKDAYS: _weekdays,
      SHORTWEEKDAYS: _shortWeekdays,
      STANDALONESHORTWEEKDAYS: _shortWeekdays,
      NARROWWEEKDAYS: _narrowWeekdays,
      STANDALONENARROWWEEKDAYS: _narrowWeekdays,
      SHORTQUARTERS: const ['T1', 'T2', 'T3', 'T4'],
      QUARTERS: const [
        '1ye trimès',
        '2yèm trimès',
        '3yèm trimès',
        '4yèm trimès',
      ],
      AMPMS: const ['AM', 'PM'],
      DATEFORMATS: const ['EEEE d MMMM y', 'd MMMM y', 'd MMM y', 'dd/MM/y'],
      TIMEFORMATS: const ['HH:mm:ss zzzz', 'HH:mm:ss z', 'HH:mm:ss', 'HH:mm'],
      DATETIMEFORMATS: const ['{1}, {0}', '{1}, {0}', '{1}, {0}', '{1} {0}'],
      FIRSTDAYOFWEEK: 0,
      WEEKENDRANGE: const [5, 6],
      FIRSTWEEKCUTOFFDAY: 3,
    ),
    patterns: dateTimePatternMap()['fr'],
  );
}

bool _datesRegistered = false;

const _months = [
  'janvye',
  'fevriye',
  'mas',
  'avril',
  'me',
  'jen',
  'jiyè',
  'out',
  'septanm',
  'oktòb',
  'novanm',
  'desanm',
];
const _shortMonths = [
  'jan.',
  'fev.',
  'mas',
  'avr.',
  'me',
  'jen',
  'jiy.',
  'out',
  'sept.',
  'okt.',
  'nov.',
  'des.',
];
const _narrowMonths = [
  'J',
  'F',
  'M',
  'A',
  'M',
  'J',
  'J',
  'O',
  'S',
  'O',
  'N',
  'D',
];
const _weekdays = [
  'dimanch',
  'lendi',
  'madi',
  'mèkredi',
  'jedi',
  'vandredi',
  'samdi',
];
const _shortWeekdays = ['dim.', 'len.', 'mad.', 'mèk.', 'jed.', 'van.', 'sam.'];
const _narrowWeekdays = ['D', 'L', 'M', 'M', 'J', 'V', 'S'];

class MaterialLocalizationHt extends GlobalMaterialLocalizations {
  const MaterialLocalizationHt({
    super.localeName = 'ht',
    required super.fullYearFormat,
    required super.compactDateFormat,
    required super.shortDateFormat,
    required super.mediumDateFormat,
    required super.longDateFormat,
    required super.yearMonthFormat,
    required super.shortMonthDayFormat,
    required super.decimalFormat,
    required super.twoDigitZeroPaddedFormat,
  });

  @override
  String get aboutListTileTitleRaw => r'Konsènan $applicationName';

  @override
  String get alertDialogLabel => 'Alèt';

  @override
  String get anteMeridiemAbbreviation => 'AM';

  @override
  String get backButtonTooltip => 'Retounen';

  @override
  String get bottomSheetLabel => 'Fèy anba';

  @override
  String get calendarModeButtonLabel => 'Pase nan kalandriye';

  @override
  String get cancelButtonLabel => 'Anile';

  @override
  String get clearButtonTooltip => 'Efase tèks la';

  @override
  String get closeButtonLabel => 'Fèmen';

  @override
  String get closeButtonTooltip => 'Fèmen';

  @override
  String get collapsedHint => 'Elaji';

  @override
  String get collapsedIconTapHint => 'Elaji';

  @override
  String get continueButtonLabel => 'Kontinye';

  @override
  String get copyButtonLabel => 'Kopye';

  @override
  String get currentDateLabel => 'Jodi a';

  @override
  String get cutButtonLabel => 'Koupe';

  @override
  String get dateHelpText => 'jj/mm/aaaa';

  @override
  String get dateInputLabel => 'Antre dat';

  @override
  String get dateOutOfRangeLabel => 'Andeyò limit.';

  @override
  String get datePickerHelpText => 'Chwazi dat';

  @override
  String get dateRangeEndDateSemanticLabelRaw => r'Dat fen $fullDate';

  @override
  String get dateRangeEndLabel => 'Dat fen';

  @override
  String get dateRangePickerHelpText => 'Chwazi peryòd';

  @override
  String get dateRangeStartDateSemanticLabelRaw => r'Dat kòmansman $fullDate';

  @override
  String get dateRangeStartLabel => 'Dat kòmansman';

  @override
  String get dateSeparator => '/';

  @override
  String get deleteButtonTooltip => 'Efase';

  @override
  String get dialModeButtonLabel => 'Pase nan mòd kadran';

  @override
  String get dialogLabel => 'Bwat dyalòg';

  @override
  String get drawerLabel => 'Meni navigasyon';

  @override
  String get expandedHint => 'Redui';

  @override
  String get expandedIconTapHint => 'Redui';

  @override
  String get expansionTileCollapsedHint => 'tape de fwa pou elaji';

  @override
  String get expansionTileCollapsedTapHint => 'Elaji pou plis detay';

  @override
  String get expansionTileExpandedHint => 'tape de fwa pou redui';

  @override
  String get expansionTileExpandedTapHint => 'Redui';

  @override
  String get firstPageTooltip => 'Premye paj';

  @override
  String get hideAccountsLabel => 'Kache kont yo';

  @override
  String get inputDateModeButtonLabel => 'Pase nan antre tèks';

  @override
  String get inputTimeModeButtonLabel => 'Pase nan mòd antre tèks';

  @override
  String get invalidDateFormatLabel => 'Fòma a pa bon.';

  @override
  String get invalidDateRangeLabel => 'Peryòd la pa bon.';

  @override
  String get invalidTimeLabel => 'Antre yon lè ki bon';

  @override
  String get keyboardKeyAlt => 'Alt';

  @override
  String get keyboardKeyAltGraph => 'Alt Gr';

  @override
  String get keyboardKeyBackspace => 'Retour arrière';

  @override
  String get keyboardKeyCapsLock => 'Verr Maj';

  @override
  String get keyboardKeyChannelDown => 'Chaîne suivante';

  @override
  String get keyboardKeyChannelUp => 'Chaîne précédente';

  @override
  String get keyboardKeyControl => 'Ctrl';

  @override
  String get keyboardKeyDelete => 'Suppr';

  @override
  String get keyboardKeyEject => 'Éjecter';

  @override
  String get keyboardKeyEnd => 'Fin';

  @override
  String get keyboardKeyEscape => 'Échap';

  @override
  String get keyboardKeyFn => 'Fn';

  @override
  String get keyboardKeyHome => 'Accueil';

  @override
  String get keyboardKeyInsert => 'Insérer';

  @override
  String get keyboardKeyMeta => 'Méta';

  @override
  String get keyboardKeyMetaMacOs => 'Commande';

  @override
  String get keyboardKeyMetaWindows => 'Win';

  @override
  String get keyboardKeyNumLock => 'Verr Num';

  @override
  String get keyboardKeyNumpad0 => 'Num 0';

  @override
  String get keyboardKeyNumpad1 => 'Num 1';

  @override
  String get keyboardKeyNumpad2 => 'Num 2';

  @override
  String get keyboardKeyNumpad3 => 'Num 3';

  @override
  String get keyboardKeyNumpad4 => 'Num 4';

  @override
  String get keyboardKeyNumpad5 => 'Num 5';

  @override
  String get keyboardKeyNumpad6 => 'Num 6';

  @override
  String get keyboardKeyNumpad7 => 'Num 7';

  @override
  String get keyboardKeyNumpad8 => 'Num 8';

  @override
  String get keyboardKeyNumpad9 => 'Num 9';

  @override
  String get keyboardKeyNumpadAdd => 'Num +';

  @override
  String get keyboardKeyNumpadComma => 'Num ,';

  @override
  String get keyboardKeyNumpadDecimal => 'Num .';

  @override
  String get keyboardKeyNumpadDivide => 'Num /';

  @override
  String get keyboardKeyNumpadEnter => 'Num Entrée';

  @override
  String get keyboardKeyNumpadEqual => 'Num =';

  @override
  String get keyboardKeyNumpadMultiply => 'Num *';

  @override
  String get keyboardKeyNumpadParenLeft => 'Num (';

  @override
  String get keyboardKeyNumpadParenRight => 'Num )';

  @override
  String get keyboardKeyNumpadSubtract => 'Num -';

  @override
  String get keyboardKeyPageDown => 'PgSuiv';

  @override
  String get keyboardKeyPageUp => 'PgPréc';

  @override
  String get keyboardKeyPower => 'Puissance';

  @override
  String get keyboardKeyPowerOff => 'Éteindre';

  @override
  String get keyboardKeyPrintScreen => 'Impr. écran';

  @override
  String get keyboardKeyScrollLock => 'Arrêt défil';

  @override
  String get keyboardKeySelect => 'Sélectionner';

  @override
  String get keyboardKeyShift => 'Maj';

  @override
  String get keyboardKeySpace => 'Espace';

  @override
  String get lastPageTooltip => 'Dènye paj';

  @override
  String? get licensesPackageDetailTextFew => null;

  @override
  String? get licensesPackageDetailTextMany => null;

  @override
  String? get licensesPackageDetailTextOne => '1 lisans';

  @override
  String get licensesPackageDetailTextOther => r'$licenseCount lisans';

  @override
  String? get licensesPackageDetailTextTwo => null;

  @override
  String? get licensesPackageDetailTextZero => 'Pa gen lisans';

  @override
  String get licensesPageTitle => 'Lisans';

  @override
  String get lookUpButtonLabel => 'Chèche';

  @override
  String get menuBarMenuLabel => 'Meni ba meni an';

  @override
  String get menuDismissLabel => 'Fèmen meni an';

  @override
  String get modalBarrierDismissLabel => 'Fèmen';

  @override
  String get moreButtonTooltip => 'Plis';

  @override
  String get nextMonthTooltip => 'Mwa pwochen';

  @override
  String get nextPageTooltip => 'Paj pwochen';

  @override
  String get okButtonLabel => 'OK';

  @override
  String get openAppDrawerTooltip => 'Louvri meni navigasyon an';

  @override
  String get pageRowsInfoTitleRaw => r'$firstRow–$lastRow sou $rowCount';

  @override
  String get pageRowsInfoTitleApproximateRaw =>
      r'$firstRow–$lastRow sou anviwon $rowCount';

  @override
  String get pasteButtonLabel => 'Kole';

  @override
  String get popupMenuLabel => 'Meni ki parèt';

  @override
  String get postMeridiemAbbreviation => 'PM';

  @override
  String get previousMonthTooltip => 'Mwa anvan';

  @override
  String get previousPageTooltip => 'Paj anvan';

  @override
  String get refreshIndicatorSemanticLabel => 'Rafrechi';

  @override
  String? get remainingTextFieldCharacterCountFew => null;

  @override
  String? get remainingTextFieldCharacterCountMany => null;

  @override
  String? get remainingTextFieldCharacterCountOne => '1 karaktè ki rete';

  @override
  String get remainingTextFieldCharacterCountOther =>
      r'$remainingCount karaktè ki rete';

  @override
  String? get remainingTextFieldCharacterCountTwo => null;

  @override
  String? get remainingTextFieldCharacterCountZero => 'Pa gen karaktè ki rete';

  @override
  String get reorderItemDown => 'Desann';

  @override
  String get reorderItemLeft => 'Deplase agoch';

  @override
  String get reorderItemRight => 'Deplase adwat';

  @override
  String get reorderItemToEnd => 'Deplase nan fen';

  @override
  String get reorderItemToStart => 'Deplase nan kòmansman';

  @override
  String get reorderItemUp => 'Monte';

  @override
  String get rowsPerPageTitle => 'Liy pa paj:';

  @override
  String get saveButtonLabel => 'Anrejistre';

  @override
  String get scanTextButtonLabel => 'Eskane tèks';

  @override
  String get scrimLabel => 'Fon';

  @override
  String get scrimOnTapHintRaw => r'Fèmen $modalRouteContentName';

  @override
  ScriptCategory get scriptCategory => ScriptCategory.englishLike;

  @override
  String get searchFieldLabel => 'Chèche';

  @override
  String get searchWebButtonLabel => 'Chèche sou entènèt';

  @override
  String get selectAllButtonLabel => 'Chwazi tout';

  @override
  String get selectYearSemanticsLabel => 'Chwazi ane';

  @override
  String get selectedDateLabel => 'Chwazi';

  @override
  String? get selectedRowCountTitleFew => null;

  @override
  String? get selectedRowCountTitleMany => null;

  @override
  String? get selectedRowCountTitleOne => '1 eleman chwazi';

  @override
  String get selectedRowCountTitleOther => r'$selectedRowCount eleman chwazi';

  @override
  String? get selectedRowCountTitleTwo => null;

  @override
  String? get selectedRowCountTitleZero => 'Pa gen eleman chwazi';

  @override
  String get shareButtonLabel => 'Pataje';

  @override
  String get showAccountsLabel => 'Montre kont yo';

  @override
  String get showMenuTooltip => 'Montre meni an';

  @override
  String get signedInLabel => 'Konekte';

  @override
  String get tabLabelRaw => r'Onglè $tabIndex sou $tabCount';

  @override
  TimeOfDayFormat get timeOfDayFormatRaw => TimeOfDayFormat.HH_colon_mm;

  @override
  String get timePickerDialHelpText => 'Chwazi lè';

  @override
  String get timePickerHourLabel => 'Lè';

  @override
  String get timePickerHourModeAnnouncement => 'Chwazi lè a';

  @override
  String get timePickerInputHelpText => 'Antre lè';

  @override
  String get timePickerMinuteLabel => 'Minit';

  @override
  String get timePickerMinuteModeAnnouncement => 'Chwazi minit yo';

  @override
  String get unspecifiedDate => 'Dat';

  @override
  String get unspecifiedDateRange => 'Peryòd';

  @override
  String get viewLicensesButtonLabel => 'Gade lisans yo';
}

class CupertinoLocalizationHt extends GlobalCupertinoLocalizations {
  const CupertinoLocalizationHt({
    super.localeName = 'ht',
    required super.fullYearFormat,
    required super.dayFormat,
    required super.weekdayFormat,
    required super.mediumDateFormat,
    required super.singleDigitHourFormat,
    required super.singleDigitMinuteFormat,
    required super.doubleDigitMinuteFormat,
    required super.singleDigitSecondFormat,
    required super.decimalFormat,
  });

  @override
  String get alertDialogLabel => 'Alèt';

  @override
  String get anteMeridiemAbbreviation => 'AM';

  @override
  String get backButtonLabel => 'Retounen';

  @override
  String get cancelButtonLabel => 'Anile';

  @override
  String get clearButtonLabel => 'Efase';

  @override
  String get collapsedHint => 'Elaji';

  @override
  String get copyButtonLabel => 'Kopye';

  @override
  String get cutButtonLabel => 'Koupe';

  @override
  String get datePickerDateOrderString => 'dmy';

  @override
  String get datePickerDateTimeOrderString => 'date_time_dayPeriod';

  @override
  String? get datePickerHourSemanticsLabelFew => null;

  @override
  String? get datePickerHourSemanticsLabelMany => null;

  @override
  String? get datePickerHourSemanticsLabelOne => r'lè $hour';

  @override
  String get datePickerHourSemanticsLabelOther => r'lè $hour';

  @override
  String? get datePickerHourSemanticsLabelTwo => null;

  @override
  String? get datePickerHourSemanticsLabelZero => null;

  @override
  String? get datePickerMinuteSemanticsLabelFew => null;

  @override
  String? get datePickerMinuteSemanticsLabelMany => null;

  @override
  String? get datePickerMinuteSemanticsLabelOne => '1 minit';

  @override
  String get datePickerMinuteSemanticsLabelOther => r'$minute minit';

  @override
  String? get datePickerMinuteSemanticsLabelTwo => null;

  @override
  String? get datePickerMinuteSemanticsLabelZero => null;

  @override
  String get expandedHint => 'Redui';

  @override
  String get expansionTileCollapsedHint => 'tape de fwa pou elaji';

  @override
  String get expansionTileCollapsedTapHint => 'Elaji pou plis detay';

  @override
  String get expansionTileExpandedHint => 'tape de fwa pou redui';

  @override
  String get expansionTileExpandedTapHint => 'Redui';

  @override
  String get lookUpButtonLabel => 'Chèche';

  @override
  String get menuDismissLabel => 'Fèmen meni an';

  @override
  String get modalBarrierDismissLabel => 'Fèmen';

  @override
  String get noSpellCheckReplacementsLabel => 'Pa jwenn ranplasman';

  @override
  String get pasteButtonLabel => 'Kole';

  @override
  String get postMeridiemAbbreviation => 'PM';

  @override
  String get searchTextFieldPlaceholderLabel => 'Chèche';

  @override
  String get searchWebButtonLabel => 'Chèche sou entènèt';

  @override
  String get selectAllButtonLabel => 'Chwazi tout';

  @override
  String get shareButtonLabel => 'Pataje…';

  @override
  String get tabSemanticsLabelRaw => r'Onglè $tabIndex sou $tabCount';

  @override
  String? get timerPickerHourLabelFew => null;

  @override
  String? get timerPickerHourLabelMany => null;

  @override
  String? get timerPickerHourLabelOne => 'èdtan';

  @override
  String get timerPickerHourLabelOther => 'èdtan';

  @override
  String? get timerPickerHourLabelTwo => null;

  @override
  String? get timerPickerHourLabelZero => null;

  @override
  String? get timerPickerMinuteLabelFew => null;

  @override
  String? get timerPickerMinuteLabelMany => null;

  @override
  String? get timerPickerMinuteLabelOne => 'minit';

  @override
  String get timerPickerMinuteLabelOther => 'minit';

  @override
  String? get timerPickerMinuteLabelTwo => null;

  @override
  String? get timerPickerMinuteLabelZero => null;

  @override
  String? get timerPickerSecondLabelFew => null;

  @override
  String? get timerPickerSecondLabelMany => null;

  @override
  String? get timerPickerSecondLabelOne => 'sek.';

  @override
  String get timerPickerSecondLabelOther => 'sek.';

  @override
  String? get timerPickerSecondLabelTwo => null;

  @override
  String? get timerPickerSecondLabelZero => null;

  @override
  String get todayLabel => 'Jodi a';
}

class WidgetsLocalizationHt extends GlobalWidgetsLocalizations {
  const WidgetsLocalizationHt() : super(TextDirection.ltr);

  @override
  String get copyButtonLabel => 'Kopye';

  @override
  String get cutButtonLabel => 'Koupe';

  @override
  String get lookUpButtonLabel => 'Chèche';

  @override
  String get noResultsFound => 'Pa jwenn anyen';

  @override
  String get pasteButtonLabel => 'Kole';

  @override
  String get radioButtonUnselectedLabel => 'Pa chwazi';

  @override
  String get reorderItemDown => 'Desann';

  @override
  String get reorderItemLeft => 'Deplase agoch';

  @override
  String get reorderItemRight => 'Deplase adwat';

  @override
  String get reorderItemToEnd => 'Deplase nan fen';

  @override
  String get reorderItemToStart => 'Deplase nan kòmansman';

  @override
  String get reorderItemUp => 'Monte';

  @override
  String get searchResultsFound => 'Rezilta rechèch yo jwenn';

  @override
  String get searchWebButtonLabel => 'Chèche sou entènèt';

  @override
  String get selectAllButtonLabel => 'Chwazi tout';

  @override
  String get shareButtonLabel => 'Pataje';
}
