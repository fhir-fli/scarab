import 'dart:math' show Random;

import 'package:fhir_r4/fhir_r4.dart' show DocumentReference;
import 'package:intl/intl.dart' show DateFormat;
import 'package:scarab/core/fhir/fhir_extensions.dart';
import 'package:scarab/core/fhir/note_xhtml.dart'
    show noteCopiedKey, noteCopiedLabel, noteCopiedSource;
import 'package:scarab/features/chart/chart_data.dart';
import 'package:scarab/features/chart/widgets/chart_card.dart' show writtenDay;
import 'package:scarab/l10n/l10n.dart';

/// Copying from one note into the note being written (the-tinkering
/// visit-v55, accepted by Grey 2026-12-27): the words go in marked with
/// where they came from, the mark stays once signed, and words the writer
/// changes lose it, being the writer's own then.

/// Where a note's words came from, as a copied run says it: its type, its
/// author (the name, without the role after it), and when it was written
/// ("Progress note, Dr. B. Osei, Dec 7, 2026, 08:15").
String noteSource(AppLocalizations l, DocumentReference note) {
  final t = noteTime(note);
  final author = (note.author ?? [])
      .map((a) => a.display?.valueString?.split(',').first.trim() ?? '')
      .where((s) => s.isNotEmpty)
      .join('; ');
  final hasTime = t != null && (t.written.valueString?.length ?? 0) > 10;
  return [
    note.type?.display ?? '',
    author,
    if (t != null) writtenDay(l, t.written),
    if (hasTime) DateFormat.Hm(l.formatLocale).format(t.at.toLocal()),
  ].where((s) => s.isNotEmpty).join(', ');
}

final _random = Random.secure();

/// A new copy's key: 10 letters and digits, so two copies in one note are
/// told apart (36^10 keys).
String noteCopyKey() => String.fromCharCodes([
  for (var i = 0; i < 10; i++)
    '0123456789abcdefghijklmnopqrstuvwxyz'.codeUnitAt(_random.nextInt(36)),
]);

/// [ops] with every run of words marked as one copy, [key], from the
/// note whose id is [source], said as [label]; line ends keep only their
/// line formats (a text format has no place on them).
List<Map<String, dynamic>> markedCopied(
  List<Map<String, dynamic>> ops,
  String label, {
  required String key,
  required String source,
}) {
  final out = <Map<String, dynamic>>[];
  for (final op in ops) {
    final insert = op['insert'];
    if (insert is! String) continue;
    final attributes =
        (op['attributes'] as Map?)?.cast<String, dynamic>() ?? const {};
    for (final m in RegExp('\n|[^\n]+').allMatches(insert)) {
      final piece = m[0]!;
      final formats = piece == '\n'
          ? Map.of(attributes)
          : {...attributes, noteCopiedKey: '$key $source $label'};
      out.add({
        'insert': piece,
        if (formats.isNotEmpty) 'attributes': formats,
      });
    }
  }
  return out;
}

/// The whole of [note] as the editor keeps it, to copy: each part with
/// words under its name in bold, as the note shows it; a note with no
/// formatted copy this app reads, as its plain words. Empty when the note
/// has no words to copy.
List<Map<String, dynamic>> wholeNote(
  DocumentReference note, {
  String? language,
}) {
  final formatted = noteXhtml(note, language: language);
  if (formatted != null) {
    final ops = <Map<String, dynamic>>[];
    for (final p in formatted.parts) {
      final words = p.ops
          .map((o) => o['insert'])
          .whereType<String>()
          .join()
          .trim();
      if (words.isEmpty) continue;
      if (ops.isNotEmpty) ops.add({'insert': '\n'});
      ops
        ..add({
          'insert': p.name,
          'attributes': {'bold': true},
        })
        ..add({'insert': '\n'})
        ..addAll(p.ops);
    }
    return ops;
  }
  final words = noteText(note, language: language)?.text.trim() ?? '';
  return words.isEmpty
      ? const []
      : [
          {'insert': '$words\n'},
        ];
}

/// The sources of the copied runs in [ops], in the order first met.
List<String> copiedSources(List<Map<String, dynamic>> ops) => {
  for (final op in ops)
    if ((op['attributes'] as Map?)?[noteCopiedKey] case final String value)
      noteCopiedLabel(value),
}.toList();

/// The ids of the notes the copied runs in [ops] came from, in the order
/// first met: the sources the record made at signing names.
List<String> copiedSourceIds(List<Map<String, dynamic>> ops) => {
  for (final op in ops)
    if ((op['attributes'] as Map?)?[noteCopiedKey] case final String value)
      noteCopiedSource(value),
}.toList();

/// The ranges, as (start, length) in the document after [change], whose
/// copied mark goes after the writer edited [before] with [change] (both
/// Quill Delta operations):
///
/// - words typed take no mark, though an editor may carry the formats of
///   the letter before them on to what is typed;
/// - a copy whose words changed loses its mark, all of it, every line:
///   words typed inside it, or some of its words deleted, make it the
///   writer's own (visit-v55: a copied span is unmarked once its words
///   differ from what was copied). Words typed just before or after a
///   copy, and other copies, even from the same note and touching it, are
///   left as they were.
///
/// A copy runs from its first marked letter to its last, line ends
/// within it included. Formatting copied words (bold, a colour) changes no
/// words and keeps the mark.
List<(int, int)> copiedToUnmark(
  List<Map<String, dynamic>> before,
  List<Map<String, dynamic>> change,
) {
  // The edit's inserts (where, in the new document, how long, carrying
  // the mark or not, where in the old one) and deletes (old place, length).
  final inserts = <(int, int, bool, int)>[];
  final deletes = <(int, int)>[];
  var oldAt = 0;
  var newAt = 0;
  for (final op in change) {
    if (op['retain'] case final int n) {
      oldAt += n;
      newAt += n;
    } else if (op['insert'] case final Object insert) {
      final n = insert is String ? insert.length : 1;
      final marked = (op['attributes'] as Map?)?[noteCopiedKey] is String;
      inserts.add((newAt, n, marked, oldAt));
      newAt += n;
    } else if (op['delete'] case final int n) {
      deletes.add((oldAt, n));
      oldAt += n;
    }
  }
  final out = <(int, int)>[
    // Typed words never carry the mark.
    for (final (at, n, marked, _) in inserts)
      if (marked) (at, n),
  ];
  final runs = _runs(before);
  // Each copy's first and last letter.
  final extent = <String, (int, int)>{};
  for (final r in runs) {
    final e = extent[r.label];
    extent[r.label] = e == null
        ? (r.start, r.start + r.length)
        : (e.$1, r.start + r.length);
  }
  // Copies whose words the edit changed: typed strictly inside, or some
  // letters deleted from first to last.
  final changed = {
    for (final MapEntry(key: copy, value: (start, end)) in extent.entries)
      if (inserts.any((i) => start < i.$4 && i.$4 < end) ||
          deletes.any((d) => start < d.$1 + d.$2 && d.$1 < end))
        copy,
  };
  // All the letters left of those copies lose the mark.
  for (final r in runs) {
    if (!changed.contains(r.label)) continue;
    int? from;
    var length = 0;
    for (var i = r.start; i < r.start + r.length; i++) {
      final at = _newPlace(change, i);
      // A deleted letter is gone; the letters either side may now touch.
      if (at == null) continue;
      if (from != null && at == from + length) {
        length++;
        continue;
      }
      if (from != null) out.add((from, length));
      from = at;
      length = 1;
    }
    if (from != null) out.add((from, length));
  }
  out.sort((a, b) => a.$1.compareTo(b.$1));
  return out;
}

/// Where letter [i] of the document before [change] is after it; null if
/// the change deleted it.
int? _newPlace(List<Map<String, dynamic>> change, int i) {
  var oldAt = 0;
  var newAt = 0;
  for (final op in change) {
    if (op['retain'] case final int n) {
      if (i < oldAt + n) return newAt + i - oldAt;
      oldAt += n;
      newAt += n;
    } else if (op['insert'] case final Object insert) {
      newAt += insert is String ? insert.length : 1;
    } else if (op['delete'] case final int n) {
      if (i < oldAt + n) return null;
      oldAt += n;
    }
  }
  return newAt + i - oldAt;
}

/// The copied runs of [ops]: neighbouring letters of the same copy make
/// one run, whatever other formats they carry.
List<({int start, int length, String label})> _runs(
  List<Map<String, dynamic>> ops,
) {
  final runs = <({int start, int length, String label})>[];
  var at = 0;
  for (final op in ops) {
    final insert = op['insert'];
    final n = insert is String ? insert.length : 1;
    final label = (op['attributes'] as Map?)?[noteCopiedKey];
    if (label is String) {
      final last = runs.lastOrNull;
      if (last != null &&
          last.label == label &&
          last.start + last.length == at) {
        runs[runs.length - 1] = (
          start: last.start,
          length: last.length + n,
          label: label,
        );
      } else {
        runs.add((start: at, length: n, label: label));
      }
    }
    at += n;
  }
  return runs;
}
