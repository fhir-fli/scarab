import 'package:fhir_r4/fhir_r4.dart';
import 'package:scarab/core/fhir/fhir_extensions.dart';
import 'package:scarab/features/chart/chart_data.dart';
import 'package:scarab/features/chart/widgets/chart_card.dart';
import 'package:scarab/l10n/l10n.dart';

/// An order that is not a medicine, in the Orders page's words: its
/// status (where it has got to), and its When ("due Dec 8, 2026 14:00")
/// with the time it shows. The Studies page's Pending list says the same
/// of a test, in the same words.
({String status, String when, FhirDateTime? shown}) serviceWords(
  AppLocalizations l,
  ServiceOrder o,
) {
  String at(FhirDateTime? t) => writtenTime(l, t);
  String words(List<String?> parts, String sep) =>
      parts.nonNulls.where((s) => s.isNotEmpty).join(sep);
  final r = o.request;
  final test = o.group == OrderGroup.tests;
  final status = r.status.valueString ?? '';
  final occurrence = switch (r.occurrenceX) {
    final FhirDateTime d => d,
    final Period p => p.start,
    _ => null,
  };
  final task = o.progress;
  // A Task not yet acted on (requested … ready) keeps the order's
  // word beside its own; one under way or done speaks for itself.
  final acted =
      task != null &&
      !const {
        'draft',
        'requested',
        'received',
        'accepted',
        'ready',
      }.contains(task.status.valueString);
  final taskWords = task?.businessStatus?.display ?? '';
  // Only an order in force is described by where it has got to; a held,
  // stopped, replaced or finished one by its own status first. R4
  // request-status on-hold, verbatim (CodeSystem-request-status.json
  // 4.0.1, read 2026-12-10): "The request (and any implicit
  // authorization to act) has been temporarily withdrawn but is expected
  // to resume in the future."
  final live = status == 'active';
  final word = switch (status) {
    'active' => l.ordStatus(switch (o.group) {
      OrderGroup.tests => 'ordered',
      OrderGroup.referrals => 'requested',
      OrderGroup.care => 'active',
    }),
    'on-hold' => l.ordStatus('onhold'),
    'revoked' when o.replacedBy != null => l.ordReplacedAt(
      at(o.replacedBy!.authoredOn),
    ),
    'revoked' => switch (r.occurrencePeriod?.end) {
      final end? when end.valueDateTime != null => l.ordStoppedAt(at(end)),
      _ => l.ordStatus('stopped'),
    },
    'completed' => l.ordStatus('completed'),
    _ => l.ordStatus('unknown'),
  };
  final dueAt = occurrence?.valueDateTime;
  final due =
      test &&
          status == 'active' &&
          task == null &&
          dueAt != null &&
          (occurrence?.valueString?.length ?? 0) > 10
      ? l.ordDueAt(dayAndTime(l, dueAt))
      : null;
  final sep = test ? ' — ' : ' · ';
  // Where the work stands with no words for it: completed, under way,
  // paused (R4 task-status on-hold, verbatim, CodeSystem-task-status.json
  // 4.0.1, read 2026-12-10: "The task has been started but work has been
  // paused."); else the order's own word.
  final taskWord = switch (task?.status.valueString) {
    'completed' => l.ordStatus('completed'),
    'in-progress' => l.ordStatus('inprogress'),
    'on-hold' => l.ordStatus('onhold'),
    _ => word,
  };
  final statusText = switch ((live, acted)) {
    (true, true) when taskWords.isNotEmpty => taskWords,
    (true, true) => taskWord,
    (true, false) => words([word, taskWords, due], sep),
    _ when status == 'on-hold' => words([word, taskWords], sep),
    _ => word,
  };
  // When: taken or done for a test under way; due for one waiting;
  // else from when it starts, or was written.
  final done = task?.executionPeriod?.start;
  final start = occurrence ?? r.authoredOn;
  final (label, shown) = switch (done) {
    final t? when test && t.valueDateTime != null => (
      task!.status.valueString == 'completed' ? 'done' : 'taken',
      t,
    ),
    _ when test && occurrence != null => ('due', occurrence),
    _ => ('from', start),
  };
  return (
    status: statusText,
    when: at(shown).isEmpty ? '' : l.ordWhen(label, at(shown)),
    shown: shown,
  );
}
