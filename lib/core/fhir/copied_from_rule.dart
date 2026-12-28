import 'package:fhir_r4/fhir_r4.dart';

/// The agent type of the one who signs a note, as a copied-from record
/// names them: provenance-participant-type `author` ("An agent that
/// originates, or significant changes to, the entity"; R4B binds
/// Provenance.agent.type to ValueSet/provenance-agent-type, which takes
/// this whole code system).
const participantTypeSystem =
    'http://terminology.hl7.org/CodeSystem/provenance-participant-type';

/// Why the person whose Practitioner records are [ownPractitioners]
/// (`Practitioner/` and the id: those on this phone that carry their person
/// id, as the main server takes a Practitioner whose whole history is
/// theirs) may not create [provenance], or null when they may.
///
/// A clinician saves one kind of Provenance: when they sign their own
/// note, the record of the notes they copied text from (Grey 2026-12-27;
/// Tsou et al. 2017, PMID 28074211, recommendation 2: "Ensure the
/// provenance of copy and paste material is readily available"). The same
/// rule as the main server's, so the phone refuses what the server would
/// (fhirant request_authorization.dart `_copiedFromRefusal`, #227,
/// 644d549):
/// - every target is a DocumentReference that is signed (docStatus final
///   or amended), not entered in error, whose author or authenticator is
///   one of [ownPractitioners], and all about one patient;
/// - one agent: one of [ownPractitioners], of type `author`, acting for
///   no one else (no onBehalfOf);
/// - every signature is theirs, for no one else;
/// - at least one entity, each `quotation` (R4B provenance-entity-role),
///   naming a DocumentReference about the same patient, with no agents of
///   its own.
///
/// Every reference is relative (`Type/id`) and names no version
/// (`/_history/n`): each server numbers its own versions and sync does not
/// rewrite a version inside a reference, so the main server refuses one.
///
/// [find] gives a note as the write being checked leaves it, or as stored:
/// a note signed in the same write as its Provenance is read as signed.
/// Made once: FhirStore refuses one whose id is held, and the clinician's
/// scope has no `u` or `d` for Provenance (access.dart).
Future<String?> copiedFromRefusal(
  Provenance provenance, {
  required Set<String> ownPractitioners,
  required Future<Resource?> Function(String reference) find,
}) async {
  const only =
      'A clinician saves one kind of Provenance: the record of the '
      'notes they copied text from, made when they sign their own note. ';

  Future<DocumentReference?> note(Reference? reference) async {
    final r = reference?.reference?.valueString ?? '';
    if (!_isPlain(r, 'DocumentReference')) return null;
    final found = await find(r);
    return found is DocumentReference ? found : null;
  }

  bool isOwn(Reference? reference) =>
      ownPractitioners.contains(reference?.reference?.valueString);

  // A note's patient read as the main server reads it: `Patient/[id]`,
  // a version after it named the same patient (fhirant
  // request_authorization.dart subjectOf, `_typedReference`).
  String? subjectOf(DocumentReference n) =>
      _idOf(n.subject?.reference?.valueString ?? '', 'Patient');

  if (provenance.target.isEmpty) return '${only}Its target is the signed note.';
  String? patient;
  for (final target in provenance.target) {
    final signed = await note(target);
    final docStatus = signed?.docStatus?.valueString;
    if (signed == null ||
        (docStatus != 'final' && docStatus != 'amended') ||
        signed.status.valueString == 'entered-in-error' ||
        ![...?signed.author, signed.authenticator].any(isOwn)) {
      return '${only}Its target is the signed note (DocumentReference, '
          'docStatus final or amended) whose author or authenticator is '
          'your own Practitioner.';
    }
    final about = subjectOf(signed);
    if (about == null || (patient != null && about != patient)) {
      return '${only}Its target notes are about one patient.';
    }
    patient = about;
  }
  final agents = provenance.agent;
  final agent = agents.length == 1 ? agents.single : null;
  if (agent == null ||
      agent.onBehalfOf != null ||
      !(agent.type?.coding ?? const <Coding>[]).any(
        (c) =>
            c.system?.valueString == participantTypeSystem &&
            c.code?.valueString == 'author',
      ) ||
      !isOwn(agent.who)) {
    return '${only}It names one agent: your own Practitioner, type author '
        '($participantTypeSystem), acting for no one else.';
  }
  for (final signature in provenance.signature ?? const <Signature>[]) {
    if (signature.onBehalfOf != null || !isOwn(signature.who)) {
      return '${only}A signature on it is your own, for no one else.';
    }
  }
  final entities = provenance.entity ?? const <ProvenanceEntity>[];
  if (entities.isEmpty) {
    return '${only}It names the notes the text was copied from.';
  }
  for (final entity in entities) {
    final source = await note(entity.what);
    if (entity.role.valueString != 'quotation' ||
        (entity.agent?.isNotEmpty ?? false) ||
        source == null ||
        subjectOf(source) != patient) {
      return '${only}Each source is a note (DocumentReference) about the '
          'same patient, role quotation, with no agents of its own.';
    }
  }
  return null;
}

/// The id a relative reference to a [type] names, `[type]/[id]` or
/// `[type]/[id]/_history/[vid]`; null for anything else (fhirant
/// `_typedReference`).
String? _idOf(String reference, String type) {
  final parts = reference.split('/');
  if (parts.first != type || parts.length < 2 || parts[1].isEmpty) {
    return null;
  }
  if (parts.length == 2) return parts[1];
  if (parts.length == 4 && parts[2] == '_history' && parts[3].isNotEmpty) {
    return parts[1];
  }
  return null;
}

/// Whether [reference] is `[type]/[id]`: relative, no version.
bool _isPlain(String reference, String type) {
  final parts = reference.split('/');
  return parts.length == 2 && parts[0] == type && parts[1].isNotEmpty;
}
