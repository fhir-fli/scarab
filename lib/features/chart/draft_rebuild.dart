import 'dart:async';
import 'dart:convert' show jsonEncode;
import 'dart:ui' show Locale;

import 'package:fhir_r4/fhir_r4.dart' show DocumentReference;
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:scarab/core/fhir/fhir_store.dart';
import 'package:scarab/core/fhir/note_xhtml.dart' show notePlainText;
import 'package:scarab/core/security/session.dart';
import 'package:scarab/core/security/sign_in_audit.dart';
import 'package:scarab/core/sync/records_sync.dart' show LostDraft;
import 'package:scarab/features/chart/chart_data.dart' show noteText, noteXhtml;
import 'package:scarab/features/chart/note_writer.dart';
import 'package:scarab/l10n/l10n.dart';

/// A note part as the editor keeps it (Quill Delta operations).
typedef NotePartOps = List<Map<String, dynamic>>;

/// The names of a note's three parts in the language [code] (BCP-47), or
/// null when the app has no words for that language.
List<String>? notePartNames(String code) {
  final base = code.split(RegExp('[-_]')).first.toLowerCase();
  if (!AppLocalizations.supportedLocales.any((x) => x.languageCode == base)) {
    return null;
  }
  final l = lookupAppLocalizations(Locale(base));
  return [l.tabIntervalHistory, l.tabExam, l.tabAssessmentPlan];
}

/// The language a stored note's words were written in, or null when it
/// names none.
String? noteLanguage(DocumentReference note) {
  final written = noteXhtml(note)?.language ?? noteText(note)?.language;
  return written == null || written.isEmpty ? null : written;
}

/// Each part of a stored draft, as the editor keeps it: the formatted
/// copy if this app can read it, else the plain words. [names] are the
/// parts' names in the language the draft was written in.
List<NotePartOps> draftParts(DocumentReference draft, List<String> names) {
  final formatted = noteXhtml(draft);
  final words = noteText(draft);
  // Formatted only if every part is one of this note's: a part named
  // otherwise (another writer's) would be dropped, so the plain words,
  // which keep it, are used instead.
  if (formatted != null &&
      (words == null || formatted.parts.every((p) => names.contains(p.name)))) {
    return [
      for (final name in names)
        formatted.parts.where((p) => p.name == name).firstOrNull?.ops ??
            const [],
    ];
  }
  return [
    for (final part in ProgressNote.partsOf(words?.text ?? '', names))
      [
        if (part.isNotEmpty) {'insert': '$part\n'},
      ],
  ];
}

/// A draft's parts when two devices each saved it from the same version
/// and one save took the whole record (hipaa-program REQUEST-scarab item
/// 17 d; Grey 2026-12-31), by the note pane's rule (Grey 2026-12-30):
/// against [base], the words both started from, a part only one changed
/// keeps that change, and a part both changed keeps both texts, [mine]
/// (this phone's) first.
///
/// [theirs] is the record as it stands, so a part comes back as it is in
/// [theirs] unless this phone's words are missing from it. Where
/// [theirs] already holds this phone's words in a part both changed (it
/// was rebuilt before, here or on the other device), the part is left as
/// it is: rebuilding twice adds nothing twice.
List<NotePartOps> rebuiltParts({
  required List<NotePartOps> base,
  required List<NotePartOps> mine,
  required List<NotePartOps> theirs,
}) => [
  for (var i = 0; i < theirs.length; i++) _rebuilt(base[i], mine[i], theirs[i]),
];

NotePartOps _rebuilt(NotePartOps base, NotePartOps mine, NotePartOps theirs) {
  final was = jsonEncode(base);
  if (jsonEncode(mine) == was) return theirs;
  if (jsonEncode(theirs) == was) return mine;
  final myWords = notePlainText(mine).trim();
  final theirWords = notePlainText(theirs).trim();
  if (myWords.isEmpty || holdsLines(theirWords, myWords)) return theirs;
  if (theirWords.isEmpty) return mine;
  return [...mine, ...theirs];
}

/// Whether [theirs] already holds [mine]: its lines, whole and in order,
/// one after another. Whole lines, because words inside words say other
/// things: "tender" is in "non-tender" (review, 2026-12-31).
bool holdsLines(String theirs, String mine) {
  List<String> lines(String words) => [
    for (final line in words.split('\n'))
      if (line.trim().isNotEmpty) line.trim(),
  ];
  final all = lines(theirs);
  final some = lines(mine);
  for (var at = 0; at + some.length <= all.length; at++) {
    if (listEquals(all.sublist(at, at + some.length), some)) return true;
  }
  return false;
}

/// A sync clash on a draft note not yet dealt with: [id] tells it from
/// any other, and [shared] is the version both devices last had, null
/// when this phone made the note and the other device's words are under
/// the same record all the same.
typedef DraftClash = ({Object id, DocumentReference? shared});

/// The clashes waiting on a draft note, for the pane that has it open.
/// The pane puts such a draft together itself: it holds words the store
/// does not, so a rebuild made in the store beside it would repeat a line
/// the pane has since added to, or bring back one it has replaced
/// (review, 2026-12-31).
abstract interface class DraftClashes {
  /// The clash waiting on the note [noteId], or null.
  Future<DraftClash?> waiting(String noteId);

  /// [clash]'s words are saved in the draft.
  Future<void> handled(DraftClash clash);
}

/// Null until the phone's sync keeps its clashes in the store (asked of
/// fhirant 2026-12-31): the sync's report in memory comes after the other
/// device's version is already in the pane, too late for it.
final draftClashesProvider = Provider<DraftClashes?>((ref) => null);

/// What [rebuildLostDraft] did.
enum DraftRebuild {
  /// The draft was saved again with this phone's words back in it.
  saved,

  /// Nothing of this phone's is missing from the draft as it stands.
  nothingMissing,

  /// Left as it is: no longer a draft (signed, withdrawn or deleted), not
  /// the signed-in person's, a version needed is not in this phone's
  /// history, or its words are in a language the app has no part names
  /// for.
  left,
}

/// Puts back into a draft note the words this phone had saved in it that
/// a sync replaced whole with another device's later save ([lost];
/// RecordsSync.lostDrafts), and saves it as a new version, which the next
/// sync sends up. Signed notes are never touched.
///
/// The three versions are read from this phone's history of the record:
/// the one before [lost]'s first unsent version (what both devices
/// started from; none when the phone made the record), this phone's last
/// version before the other device's came down, and the record as it is
/// now. The save is made against the version read (FhirStore.update
/// `ifVersion`), and read again and rebuilt if the record moved meanwhile.
Future<DraftRebuild> rebuildLostDraft({
  required FhirStore store,
  required AuditPerson me,
  required LostDraft lost,
  required DateTime Function() clock,
}) async {
  final id = lost.key.substring(lost.key.indexOf('/') + 1);
  bool draft(DocumentReference d) =>
      d.status.valueString == 'current' &&
      d.docStatus?.valueString == 'preliminary';
  for (var tries = 1; ; tries++) {
    final now = await store.read(resourceType: 'DocumentReference', id: id);
    if (now is! DocumentReference || !draft(now)) return DraftRebuild.left;
    final writer = 'Practitioner/${me.practitionerId}';
    if (!(now.author ?? []).any((a) => a.reference?.valueString == writer)) {
      return DraftRebuild.left;
    }
    final history = [
      for (final v in await store.history(
        resourceType: 'DocumentReference',
        id: id,
      ))
        if (v is DocumentReference) v,
    ];
    String? version(DocumentReference d) => d.meta?.versionId?.valueString;
    final first = history.indexWhere((v) => version(v) == lost.first);
    var last = history.indexWhere((v) => version(v) == lost.last);
    if (first < 0 || last < first) return DraftRebuild.left;
    // Saved again on this phone after the unsent versions were read and
    // before the sync sent them: those versions went up and lost too. A
    // version saved here has its saver recorded; one that came down by
    // sync has none (fhirant saveResource records one only for a save
    // made as a person; measured 2026-12-31: savers {1, 2} of versions
    // [1, 2, 3], 3 being the main server's).
    final savers = await store.savers(
      resourceType: 'DocumentReference',
      id: id,
    );
    while (last + 1 < history.length &&
        savers[version(history[last + 1])] == me.personId) {
      last++;
    }
    final mine = history[last];
    if (!draft(mine) || version(mine) == version(now)) {
      return DraftRebuild.left;
    }
    final base = first == 0 ? null : history[first - 1];
    List<NotePartOps>? parts(DocumentReference? d, String fallback) {
      if (d == null) return List.filled(3, const []);
      final names = notePartNames(noteLanguage(d) ?? fallback);
      return names == null ? null : draftParts(d, names);
    }

    final language =
        noteLanguage(now) ??
        noteLanguage(mine) ??
        (base == null ? null : noteLanguage(base));
    final names = language == null ? null : notePartNames(language);
    if (language == null || names == null) return DraftRebuild.left;
    final was = parts(base, language);
    final here = parts(mine, language);
    final there = parts(now, language);
    if (was == null || here == null || there == null) return DraftRebuild.left;
    final rebuilt = rebuiltParts(base: was, mine: here, theirs: there);
    if (jsonEncode(rebuilt) == jsonEncode(there)) {
      return DraftRebuild.nothingMissing;
    }
    final subject = now.subject?.reference?.valueString ?? '';
    final note = ProgressNote(
      id: id,
      patientId: subject.substring(subject.indexOf('/') + 1),
      author: me,
      names: names,
      parts: [for (final p in rebuilt) notePlainText(p)],
      formatted: rebuilt,
      language: language,
      test: isTestRecord(now),
    );
    try {
      await store.update(
        note.record(clock(), held: now),
        ifVersion: version(now),
      );
      return DraftRebuild.saved;
    } on VersionConflict {
      if (tries >= 4) rethrow;
    }
  }
}

/// While someone is signed in, puts back each of their draft notes that
/// lost in a sync ([rebuildLostDraft]) as the sync reports it. Kept alive
/// by the app's root (app.dart); it shows nothing.
///
/// A draft that cannot be rebuilt (the store refuses the save, or fails)
/// is reported as a fault and not tried again: its words stay in the
/// record's history, as before this existed.
final draftRebuildProvider = Provider<void>((ref) {
  final session = ref.watch(sessionProvider);
  if (session is! SessionUnlocked) return;
  final ctl = ref.read(sessionProvider.notifier);
  final lost = ctl.lostDrafts;
  if (lost == null) return;
  final me = AuditPerson.of(session.account);
  final store = session.store;
  var disposed = false;
  var working = Future<void>.value();
  final doing = <LostDraft>{};
  void changed() {
    for (final d in lost.value) {
      if (!doing.add(d)) continue;
      working = working.then((_) async {
        if (disposed) return;
        try {
          await rebuildLostDraft(
            store: store,
            me: me,
            lost: d,
            clock: DateTime.now,
          );
        } on Object catch (e, s) {
          if (!disposed) {
            FlutterError.reportError(
              FlutterErrorDetails(
                exception: e,
                stack: s,
                library: 'scarab draft rebuild',
              ),
            );
          }
        }
        if (!disposed) ctl.draftHandled(d);
      });
    }
  }

  lost.addListener(changed);
  ref.onDispose(() {
    disposed = true;
    lost.removeListener(changed);
  });
  changed();
});
