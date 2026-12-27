import 'package:fhir_r4/fhir_r4.dart' show DocumentReference;
import 'package:intl/intl.dart' show DateFormat;
import 'package:scarab/core/fhir/fhir_extensions.dart';
import 'package:scarab/core/fhir/note_xhtml.dart' show noteCopiedKey;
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

/// [ops] with every run of words marked copied from [label]; line ends
/// keep only their line formats (a text format has no place on them).
List<Map<String, dynamic>> markedCopied(
  List<Map<String, dynamic>> ops,
  String label,
) {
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
          : {...attributes, noteCopiedKey: label};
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
    if ((op['attributes'] as Map?)?[noteCopiedKey] case final String label)
      label,
}.toList();

/// The ranges, as (start, length) in the document after [change], whose
/// copied mark goes after the writer edited [before] with [change] (both
/// Quill Delta operations):
///
/// - words typed take no mark, though the editor carries the formats of
///   the letter before them on to what is typed;
/// - a copied run whose words changed loses its mark, all of it: words
///   typed inside it, or some of its words deleted, make it the writer's
///   own (visit-v55: a copied span is unmarked once its words differ from
///   what was copied). Words typed just before or after a run leave it as
///   it was.
///
/// Formatting copied words (bold, a colour) changes no words and keeps the
/// mark.
List<(int, int)> copiedToUnmark(
  List<Map<String, dynamic>> before,
  List<Map<String, dynamic>> change,
) {
  // Quick way out for typing and deleting away from copied words: nothing
  // here costs more than a walk over the edit itself then.
  final inserts = <(int, int, String?, int)>[];
  final deletes = <(int, int, int)>[];
  var oldAt = 0;
  var newAt = 0;
  var touches = false;
  for (final op in change) {
    if (op['retain'] case final int n) {
      oldAt += n;
      newAt += n;
    } else if (op['insert'] case final Object insert) {
      final n = insert is String ? insert.length : 1;
      final label = (op['attributes'] as Map?)?[noteCopiedKey] as String?;
      if (label != null) touches = true;
      inserts.add((newAt, n, label, oldAt));
      newAt += n;
    } else if (op['delete'] case final int n) {
      deletes.add((oldAt, n, newAt));
      oldAt += n;
    }
  }
  final oldRuns = _runs(before);
  // Typed inside a run, whether or not the editor carried the mark on.
  for (final (_, _, _, from) in inserts) {
    if (oldRuns.any((r) => r.start < from && from < r.start + r.length)) {
      touches = true;
    }
  }
  for (final (from, n, _) in deletes) {
    if (oldRuns.any((r) => r.start < from + n && from < r.start + r.length)) {
      touches = true;
    }
  }
  if (!touches) return const [];

  final after = _compose(before, change);
  final newRuns = _runs(after);
  final out = <(int, int)>{};
  ({int start, int length, String label})? runAt(int i) =>
      newRuns.where((r) => r.start <= i && i < r.start + r.length).firstOrNull;
  void unmarkRunAt(int i, String label) {
    final r = runAt(i);
    if (r != null && r.label == label) out.add((r.start, r.length));
  }

  for (final (at, n, label, _) in inserts) {
    // Typed words never carry the mark.
    if (label != null) out.add((at, n));
    // Inside a run: the letters either side are of the same run.
    final left = runAt(at - 1);
    final right = runAt(at + n);
    if (left != null && right != null && left.label == right.label) {
      out
        ..add((left.start, left.length))
        ..add((right.start, right.length));
    }
  }
  for (final (from, n, at) in deletes) {
    for (final r in oldRuns) {
      if (!(r.start < from + n && from < r.start + r.length)) continue;
      // What is left of a run some of whose words went.
      unmarkRunAt(at - 1, r.label);
      unmarkRunAt(at, r.label);
    }
  }
  final sorted = out.toList()..sort((a, b) => a.$1.compareTo(b.$1));
  return sorted;
}

/// The copied runs of [ops]: neighbouring letters with the same source
/// make one run, whatever other formats they carry.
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

/// [before] with [change] applied: only what [copiedToUnmark] needs,
/// each letter's formats.
List<Map<String, dynamic>> _compose(
  List<Map<String, dynamic>> before,
  List<Map<String, dynamic>> change,
) {
  // Each op of [before] as (text, attributes), consumed from the front.
  final queue = <(Object, Map<String, dynamic>?)>[
    for (final op in before)
      (
        op['insert'] as Object,
        (op['attributes'] as Map?)?.cast<String, dynamic>(),
      ),
  ];
  var q = 0;
  var offset = 0;
  final out = <Map<String, dynamic>>[];
  // Takes [n] letters from [before], each with [apply] to its formats.
  void take(
    int count,
    Map<String, dynamic>? Function(Map<String, dynamic>?) apply, {
    required bool keep,
  }) {
    var n = count;
    while (n > 0 && q < queue.length) {
      final (insert, attributes) = queue[q];
      final length = insert is String ? insert.length : 1;
      final m = (length - offset) < n ? length - offset : n;
      if (keep) {
        out.add({
          'insert': insert is String
              ? insert.substring(offset, offset + m)
              : insert,
          'attributes': ?apply(attributes),
        });
      }
      n -= m;
      offset += m;
      if (offset == length) {
        q++;
        offset = 0;
      }
    }
  }

  for (final op in change) {
    if (op['retain'] case final int n) {
      final formats = (op['attributes'] as Map?)?.cast<String, dynamic>();
      take(n, (a) {
        if (formats == null) return a;
        final next = {...?a};
        for (final e in formats.entries) {
          if (e.value == null) {
            next.remove(e.key);
          } else {
            next[e.key] = e.value;
          }
        }
        return next.isEmpty ? null : next;
      }, keep: true);
    } else if (op['insert'] case final Object insert) {
      out.add({
        'insert': insert,
        'attributes': ?(op['attributes'] as Map?)?.cast<String, dynamic>(),
      });
    } else if (op['delete'] case final int n) {
      take(n, (a) => a, keep: false);
    }
  }
  take(1 << 30, (a) => a, keep: true);
  return out;
}
