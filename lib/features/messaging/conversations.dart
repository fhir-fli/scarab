import 'package:flutter_riverpod/flutter_riverpod.dart';

/// One row of the Messages list (the-tinkering messages-v1, Grey chose it
/// 2026-12-18; SCREEN-MESSAGING.md): who it is with, the patient it is
/// about (tremulator PATIENT-LINK: one patient or none), the last message,
/// when, and what is unread.
class ConversationSummary {
  const ConversationSummary({
    required this.id,
    required this.who,
    required this.last,
    required this.at,
    this.group = false,
    this.patientId,
    this.patientName,
    this.patientNumber,
    this.patientBorn,
    this.unread = 0,
    this.pinned = false,
    this.consultRequest = false,
  }) : assert(
         patientId == null ||
             (patientName != null &&
                 (patientNumber != null || patientBorn != null)),
         'A conversation about a patient carries their name and a second '
         'identifier (tremulator PATIENT-LINK.md)',
       );

  final String id;

  /// The person, or the group's name.
  final String who;

  /// A group, drawn with a group icon instead of initials.
  final bool group;

  /// The patient the conversation is about, when it is about one.
  final String? patientId;

  /// The patient's name and second identifier (record number, else date
  /// of birth) as the conversation carries them (tremulator PATIENT-LINK:
  /// "the name and second identifier carried in the encrypted message"):
  /// shown when the patient is not on this phone.
  final String? patientName;
  final String? patientNumber;
  final DateTime? patientBorn;

  /// The last message, as one line.
  final String last;

  /// When the last message came.
  final DateTime at;

  final int unread;
  final bool pinned;

  /// A consult request not yet accepted (tremulator SPEC.md: they "sit at
  /// the top" and "should not drop below newer chatter").
  final bool consultRequest;
}

/// The list's order: consult requests not yet accepted, then pinned, then
/// newest first (SCREEN-MESSAGING.md §4; tremulator SPEC.md).
List<ConversationSummary> ordered(Iterable<ConversationSummary> all) {
  int rank(ConversationSummary c) => c.consultRequest
      ? 0
      : c.pinned
      ? 1
      : 2;
  return [...all]..sort((a, b) {
    final r = rank(a).compareTo(rank(b));
    return r != 0 ? r : b.at.compareTo(a.at);
  });
}

/// Unread messages across every conversation: the count on the Messages
/// tab.
int unreadTotal(Iterable<ConversationSummary> all) =>
    all.fold(0, (n, c) => n + c.unread);

/// The person's conversations. Empty until Tremulator's client is joined
/// to Scarab (tremulator docs/features.json F01); tests override it.
final conversationsProvider = Provider<List<ConversationSummary>>(
  (ref) => const [],
);
