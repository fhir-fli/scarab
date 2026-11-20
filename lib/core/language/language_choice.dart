import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Where the device's chosen language is kept. Not a secret, and read
/// before anyone signs in, so it is a plain file beside the account list.
abstract interface class LanguageStore {
  /// The saved language tag, or null when none was chosen.
  String? read();
  void write(String tag);
}

/// A [LanguageStore] in a JSON file.
class FileLanguageStore implements LanguageStore {
  FileLanguageStore(this.file);

  final File file;

  @override
  String? read() {
    if (!file.existsSync()) return null;
    final json = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
    return json['language'] as String?;
  }

  @override
  void write(String tag) {
    file.parent.createSync(recursive: true);
    File('${file.path}.tmp')
      ..writeAsStringSync(jsonEncode({'language': tag}), flush: true)
      ..renameSync(file.path);
  }
}

/// A [LanguageStore] held in memory: tests, and before main overrides it.
class MemoryLanguageStore implements LanguageStore {
  MemoryLanguageStore([this._tag]);

  String? _tag;

  @override
  String? read() => _tag;

  @override
  void write(String tag) => _tag = tag;
}

final languageStoreProvider = Provider<LanguageStore>(
  (ref) => MemoryLanguageStore(),
);

/// The language this device shows, or null to follow the phone's own
/// language. One choice for the device: the sign-in screens come before
/// anyone is known.
class LanguageChoice extends Notifier<Locale?> {
  @override
  Locale? build() {
    final tag = ref.read(languageStoreProvider).read();
    return tag == null ? null : _parse(tag);
  }

  void choose(Locale locale) {
    ref.read(languageStoreProvider).write(locale.toLanguageTag());
    state = locale;
  }

  static Locale _parse(String tag) {
    final parts = tag.split('-');
    return Locale(parts.first, parts.length > 1 ? parts[1] : null);
  }
}

final languageChoiceProvider = NotifierProvider<LanguageChoice, Locale?>(
  LanguageChoice.new,
);

/// The supported locale matching one of [preferred] (the phone's languages,
/// most wanted first) by language, or null when none matches.
Locale? matchSupported(
  Iterable<Locale> preferred,
  Iterable<Locale> supported,
) {
  for (final p in preferred) {
    for (final s in supported) {
      if (s.languageCode == p.languageCode) return s;
    }
  }
  return null;
}
