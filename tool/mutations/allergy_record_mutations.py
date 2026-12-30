"""Mutation check for the allergy record (lib/features/chart/allergy_record.dart).

Each mutation breaks one rule of reading or writing a patient's allergy
record. The tests named must fail for every one. Run from the repo root:

    python3 -I tool/mutations/allergy_record_mutations.py OUT.tsv

Writes one line per mutation as it finishes; restores each file from the
copy read at the start, after each mutation and at the end.
"""
import pathlib
import subprocess
import sys

RECORD = 'lib/features/chart/allergy_record.dart'
DATA = 'lib/features/chart/chart_data.dart'
BANNER = 'lib/features/chart/widgets/chart_banner.dart'
UNIT = ['test/unit/features/chart/allergy_record_test.dart']
SCREEN = [
    'test/widget/features/chart/chart_screen_test.dart',
    '--name', 'what is shown and what is not|no known food allergy alone',
]

MUTATIONS = [
    ('none known read before an allergy in force', RECORD,
     'if (active.isNotEmpty) return AllergyState.listed;\n    if (noneKnown.isNotEmpty) return AllergyState.noneKnown;',
     'if (noneKnown.isNotEmpty) return AllergyState.noneKnown;\n    if (active.isNotEmpty) return AllergyState.listed;', UNIT),
    ('could not ask read from the wrong reason', RECORD,
     "why.any((c) => c.code?.valueString == 'unavailable')",
     "why.any((c) => c.code?.valueString == 'notasked')", UNIT),
    ('a confirmation shown when nobody has asked', RECORD,
     'if (l == null || state == AllergyState.notAsked) return null;',
     'if (l == null) return null;', UNIT),
    ('a resolved allergy still in force', RECORD,
     "const {'inactive', 'resolved'}",
     "const {'inactive'}", UNIT),
    ('a refuted allergy still in force', RECORD,
     "!_has(a.verificationStatus, const {'refuted', 'entered-in-error'}) &&\n    !_has(a.clinicalStatus",
     "!_has(a.verificationStatus, const {'entered-in-error'}) &&\n    !_has(a.clinicalStatus", UNIT),
    ('no known food allergy listed as an allergy', RECORD,
     'if (!isNoKnownAllergy(a) && !isNoKnownOfOneKind(a)) a,',
     'if (!isNoKnownAllergy(a)) a,', UNIT),
    ('a newer list from elsewhere before our own', RECORD,
     '(b.id?.valueString == ours ? 1 : 0) -\n              (a.id?.valueString == ours ? 1 : 0)',
     '(a.id?.valueString == ours ? 1 : 0) -\n              (b.id?.valueString == ours ? 1 : 0)', UNIT),
    ('a list entered in error is used', RECORD,
     "if (l.status.valueString != 'entered-in-error' &&",
     "if (l.status.valueString != 'retired' &&", UNIT),
    ('any list is taken for the allergy list', RECORD,
     '(c) => c.code?.valueString == allergyListCode,',
     '(c) => c.code?.valueString != null,', UNIT),
    ('a long patient id overflows the list id', RECORD,
     'if (patientId.length <= 54)',
     'if (patientId.length <= 60)', UNIT),
    ('none known written unconfirmed', RECORD,
     "verificationStatus: _code(_verification, 'confirmed'),\n            code: CodeableConcept(\n              coding: [",
     "verificationStatus: _code(_verification, 'unconfirmed'),\n            code: CodeableConcept(\n              coding: [", UNIT),
    ('none known said again does not move the confirmation', RECORD,
     'create: [?made],\n      confirm: true,',
     'create: [?made],', UNIT),
    ('confirm does not move the date', RECORD,
     'inForce: [...record.active, ...record.noneKnown],\n      confirm: true,',
     'inForce: [...record.active, ...record.noneKnown],', UNIT),
    ('could not ask allowed over none known', RECORD,
     'if (record.active.isNotEmpty || record.noneKnown.isNotEmpty) {',
     'if (record.active.isNotEmpty) {', UNIT),
    ('adding an allergy leaves none known in force', RECORD,
     'create: [made],\n      update: _endNoneKnown(now, noneKnownNote),',
     'create: [made],', UNIT),
    ('every add moves the confirmation', RECORD,
     '(had.isEmpty && entries.isNotEmpty)',
     'entries.isNotEmpty', UNIT),
    ('the first entry does not move the confirmation', RECORD,
     'confirm || held == null || (had.isEmpty && entries.isNotEmpty);',
     'confirm || held == null;', UNIT),
    ('new words keep the old substance codes', RECORD,
     'code: allergySubstance(held) == substance\n          ? held.code\n          : CodeableConcept(text: FhirString(substance)),',
     'code: held.code,', UNIT),
    ('a change drops what the form does not show', RECORD,
     'reaction: _reactions(entry, held.reaction?.firstOrNull),',
     'reaction: _reactions(entry, null),', UNIT),
    ('a change allowed with several reactions', RECORD,
     'if (!canChangeAllergy(held)) {',
     'if (false) {', UNIT),
    ('entered in error keeps its clinical status', RECORD,
     '      clinicalStatus: null,\n',
     '', UNIT),
    ('no longer active written as resolved', RECORD,
     "(a) => a.copyWith(clinicalStatus: _code(_clinical, 'inactive')),",
     "(a) => a.copyWith(clinicalStatus: _code(_clinical, 'resolved')),", UNIT),
    ('an ended allergy stays on the list', RECORD,
     'for (final a in [...record.active, ...record.noneKnown])\n          if (_idOf(a) != id) a,',
     'for (final a in [...record.active, ...record.noneKnown]) a,', UNIT),
    ('active again allowed beside the same substance', RECORD,
     '_checkNotListed(allergySubstance(held));',
     '', UNIT),
    ('active again allowed for entered in error', RECORD,
     "_has(held.verificationStatus, const {'refuted', 'entered-in-error'}) ||",
     '', UNIT),
    ('a new note drops the earlier notes', RECORD,
     '          ...?a.note,\n',
     '', UNIT),
    ('the list saved again unchanged', RECORD,
     'if (held != null && !same) list',
     'if (held != null) list', UNIT),
    ('a refused save is silent', RECORD,
     'throw const AllergyRefused(AllergyRefusal.alreadyStored);',
     '', UNIT),
    ('duplicate check is case-sensitive', RECORD,
     'allergySubstance(a).trim().toLowerCase() == name',
     'allergySubstance(a).trim() == substance.trim()', UNIT),
    ('severity allowed with no reaction', RECORD,
     'if (entry.severity != null && _words(entry.reactions).isEmpty) {',
     'if (false) {', UNIT),
    ('test mark on real patients', RECORD,
     'security: test\n        ? [',
     'security: !test\n        ? [', UNIT),
    ('a day that does not exist stored as a date', RECORD,
     'if (real.year != y || real.month != month || real.day != d) {',
     'if (false) {', UNIT),
    ('a stale entry stays on the list', RECORD,
     "inForce.any((a) => 'AllergyIntolerance/${_idOf(a)}' == key) &&",
     '', UNIT),
    ('could not ask loses its words', RECORD,
     'text: FhirString(words),\n      ),\n    );\n  }\n\n  /// A new allergy.',
     '),\n    );\n  }\n\n  /// A new allergy.', UNIT),
    ('could not ask allowed with no reason', RECORD,
     'final words = why.trim();\n    if (words.isEmpty) throw const AllergyRefused(AllergyRefusal.noReason);\n    return _save(\n      now,\n      inForce: const [],',
     'final words = why.trim();\n    return _save(\n      now,\n      inForce: const [],', UNIT),
    ('a new allergy has no recorder', RECORD,
     'recorder: person.reference,\n      asserter: _asserter(entry),',
     'asserter: _asserter(entry),', UNIT),
    ('confirm does not move the stay', RECORD,
     'encounter: moves ? _encounterRef : held.encounter,',
     'encounter: held.encounter,', UNIT),
    ('confirm does not move who', RECORD,
     'source: moves ? person.reference : held.source,',
     'source: held.source,', UNIT),
    ('a change refused for its own name', RECORD,
     '_checkNotListed(entry.substance, except: id);',
     '_checkNotListed(entry.substance);', UNIT),
    ('a change allowed for a record not in force', RECORD,
     'if (!record.active.any((a) => _idOf(a) == id)) {\n      throw const AllergyRefused(AllergyRefusal.notNow);\n    }\n    if (!canChangeAllergy',
     'if (false) {\n      throw const AllergyRefused(AllergyRefusal.notNow);\n    }\n    if (!canChangeAllergy', UNIT),
    ('confirm allowed with nothing to confirm', RECORD,
     'if (record.active.isEmpty && record.noneKnown.isEmpty) {',
     'if (false) {', UNIT),
    ('a second none-known record made', RECORD,
     'final made = record.noneKnown.isNotEmpty\n        ? null\n        :',
     'final made = false\n        ? null\n        :', UNIT),
    ('no known food allergy read as none known', DATA,
     "const Set<String> noKnownAllergy = {'716186003', '409137002'};",
     "const Set<String> noKnownAllergy = {'716186003', '409137002', '429625007'};", UNIT),
    ('no known drug allergy not read as none known', DATA,
     "const Set<String> noKnownAllergy = {'716186003', '409137002'};",
     "const Set<String> noKnownAllergy = {'716186003'};", UNIT),
    ('the banner lists no known food allergy as an allergy', BANNER,
     'if (!isNoKnownAllergy(a) && !isNoKnownOfOneKind(a)) a,',
     'if (!isNoKnownAllergy(a)) a,', SCREEN),
    ('the banner reads any record as none known', BANNER,
     'all.any(isNoKnownAllergy) ? l.allergiesNone : l.noAllergies,',
     'all.isNotEmpty ? l.allergiesNone : l.noAllergies,', SCREEN),
    ('the banner never says none known', BANNER,
     'all.any(isNoKnownAllergy) ? l.allergiesNone : l.noAllergies,',
     'l.noAllergies,', SCREEN),
]


def main() -> None:
    out = open(sys.argv[1], 'w')
    saved = {f: pathlib.Path(f).read_text() for f in {m[1] for m in MUTATIONS}}
    # Every target first, so a stale one stops the run before any test.
    for name, path, old, _, _ in MUTATIONS:
        assert saved[path].count(old) == 1, name
    missed = 0
    try:
        for name, path, old, new, tests in MUTATIONS:
            original = saved[path]
            pathlib.Path(path).write_text(original.replace(old, new))
            r = subprocess.run(
                ['flutter', 'test', *tests], capture_output=True, text=True)
            pathlib.Path(path).write_text(original)
            verdict = 'caught' if r.returncode != 0 else 'MISSED'
            missed += verdict == 'MISSED'
            out.write(f'{verdict}\t{name}\n')
            out.flush()
            print(verdict, name, flush=True)
    finally:
        for f, text in saved.items():
            pathlib.Path(f).write_text(text)
    sys.exit(1 if missed else 0)


if __name__ == '__main__':
    main()
