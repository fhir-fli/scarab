import 'package:material_ui/material_ui.dart' show Locale;
import 'package:scarab/l10n/flutter_text/flutter_text_ht.dart';

/// Our own text of [type] (Material, Cupertino or Widgets) for a language
/// Flutter has none of, or null where we have none either.
Object? ownFlutterText(Locale locale, Type type) =>
    switch (locale.languageCode) {
      'ht' => haitianCreole(type),
      _ => null,
    };
