"""Mutation check for registering a patient (the-tinkering patients-v15
formPage; step 5b).

Each mutation removes one rule from the form, its records or the screen.
The registration tests must fail for every one. Run from the repo root:

    python3 -I tool/mutations/register_mutations.py OUT.tsv

Writes one line per mutation as it finishes; restores each file from the
copy read at the start, after each mutation and at the end.
"""
import os
import pathlib
import signal
import subprocess
import sys

CORE = 'lib/core/fhir/registration.dart'
FORM = 'lib/features/patient_list_hub/screens/register_screen.dart'
HUB = 'lib/features/patient_list_hub/screens/patient_list_hub_screen.dart'
FACTS = 'lib/core/fhir/patient_facts.dart'
# The first three mutations took 5.4 minutes together (2026-12-14).
TIMEOUT_S = 900
TESTS = [
    'test/unit/core/fhir/registration_test.dart',
    'test/widget/features/patient_list_hub/register_test.dart',
    'test/unit/core/fhir/patient_facts_test.dart',
]

MUTATIONS = [
    ('check character ignores order', CORE,
     'p = ((p + v) * 2) % 37;', 'p = (p + v) % 37;'),
    ('a taken number reused', CORE,
     'if (!_unsaid.contains(check) && !taken.contains(number)) return number;',
     'if (!_unsaid.contains(check)) return number;'),
    ('O, I or * issued as the check character', CORE,
     'if (!_unsaid.contains(check) && !taken.contains(number)) return number;',
     'if (!taken.contains(number)) return number;'),
    # A counter that always moves on, so the loop still passes a taken
    # number or an unsaid check character and returns: the tests, not a
    # hang, must decide.
    ('numbers count up', CORE,
     "  while (true) {\n"
     "    final digits = random.nextInt(10000000).toString().padLeft(7, '0');",
     "  for (var k = taken.length; ; k++) {\n"
     "    final digits = k.toString().padLeft(7, '0');"),
    ('check character ignores the phone code', CORE,
     "final check = checkCharacter('$phoneCode$digits');",
     'final check = checkCharacter(digits);'),
    ('phone code left off', CORE,
     "        '$phoneCode-${digits.substring(0, 3)}-${digits.substring(3)}-$check';",
     "        '${digits.substring(0, 3)}-${digits.substring(3)}-$check';"),
    ('any phone code accepted', CORE,
     "if (!RegExp(r'^\\d{2}$').hasMatch(phoneCode)) {",
     'if (false) {'),
    ('a temporary name reused', CORE,
     'if (!used.contains(name)) out.add(name);', 'out.add(name);'),
    ('no names left: none given', CORE,
     'for (var n = 2; ; n++) {', 'for (var n = 2; n < 3; n++) {'),
    ('a typed age of 1000 years accepted', CORE,
     'return b.isBefore(oldest) ? null : b;', 'return b;'),
    ('an estimate of 1000 years accepted', CORE,
     'return years > oldestAgeYears ? null : n;', 'return n;'),
    ('no name accepted', CORE,
     'if (!f.noName && f.given.trim().isEmpty) RegisterError.name,', ''),
    ('impossible dates accepted', CORE,
     'if (b.year != y || b.month != m || b.day != d) return null;', ''),
    ('future dates accepted', CORE,
     'if (b.isAfter(now)) return null;', ''),
    ('adults asked about caregivers', CORE,
     'return y != null && y < 18;', 'return true;'),
    ('pregnancy asked of girls under 10', CORE,
     '(y == null || y >= 10)', '(y == null || y >= 0)'),
    ('pregnancy recorded for anyone', CORE,
     'recordsPregnancy && pregnant != null && f.asksPregnancy(today)',
     'pregnant != null && f.asksPregnancy(today)'),
    ('caregiver kept for an adult', CORE,
     'caregiver: child && carer != null', 'caregiver: carer != null'),
    ('estimate in months saved as years', CORE,
     "code: FhirCode(f.ageUnit == AgeUnit.months ? 'mo' : 'a'),",
     "code: FhirCode('a'),"),
    ('temporary name not an alias', CORE,
     '      if (temp != null)\n        Identifier(',
     '      if (false)\n        Identifier('),
    ('pregnancy asked of registration', FORM,
     "_store.allows(Interaction.create, 'Observation');", 'true;'),
    ('no cursor on the first error', FORM,
     '_focus[first]!.requestFocus();', ''),
    ('a wrong date puts the cursor nowhere', FORM,
     '      e == RegisterError.birthDateWrong ? RegisterError.birthDateMissing : e;',
     '      e;'),
    ('the first error not scrolled to', FORM,
     'await Scrollable.ensureVisible(at, alignment: 0.2);', ''),
    ('Month and Year not marked', FORM,
     'errorText: marked || (error != null && _has(error))',
     'errorText: (error != null && _has(error))'),
    ('records saved one by one', FORM,
     '      await _store.createAll(all);',
     '      for (final r in all) {\n        await _store.create(r);\n      }'),
    ('a temporary name given before is given again', CORE,
     '    ...x.aliases,\n', ''),
    ('typing a child\'s birth year does not bring the caregiver question',
     FORM, 'onChanged: (_) => setState(() {}),',
     'onChanged: null,'),
    ('no same-person check', FORM,
     '    final match = _f.noName\n',
     '    final match = true\n'),
    ('"Same person" saves anyway', FORM,
     '      if (same) {', '      if (same && false) {'),
    ('caregiver not saved', FORM,
     '      if (carer != null)\n        carer(id)',
     '      if (carer != null && false)\n        carer(id)'),
    ('no note to tell the number', HUB,
     '        if (justRegistered && number != null)',
     '        if (false)'),
    ('list not refreshed after saving', HUB,
     'if (outcome is NewPatient) ref.invalidate(allPatientsProvider);', ''),
    ('New patient for every role', HUB,
     'if (_tab == _Tab.patients && !_mayRegister) return null;', ''),
    ('a number said without its phone code finds nobody', FACTS,
     "n.toUpperCase().replaceAll('-', '').contains(qid)",
     "n.toUpperCase().replaceAll('-', '').startsWith(qid)"),
    ('a spaced number ending in a letter finds nobody', FACTS,
     r"RegExp(r'(?<!\S)(\d{7,})[\s-]+([A-Za-z])(?!\S)')",
     r"RegExp(r'(?!)')"),
]


def main() -> None:
    out = open(sys.argv[1], 'w')
    saved = {f: pathlib.Path(f).read_text() for f in {m[1] for m in MUTATIONS}}
    # Every target first, so a stale one stops the run before any test.
    for name, path, old, _ in MUTATIONS:
        assert saved[path].count(old) == 1, name
    try:
        for name, path, old, new in MUTATIONS:
            original = saved[path]
            pathlib.Path(path).write_text(original.replace(old, new))
            # A mutation can make the code loop for ever; a test run that
            # never ends has not passed, so it counts as caught, marked.
            # Its own process group, so a timeout also ends flutter_tester.
            proc = subprocess.Popen(
                ['flutter', 'test', *TESTS], stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL, start_new_session=True)
            try:
                code = proc.wait(timeout=TIMEOUT_S)
                verdict = 'caught' if code != 0 else 'MISSED'
            except subprocess.TimeoutExpired:
                os.killpg(proc.pid, signal.SIGKILL)
                proc.wait()
                verdict = 'caught (hung)'
            pathlib.Path(path).write_text(original)
            out.write(f'{verdict}\t{name}\n')
            out.flush()
            print(verdict, name, flush=True)
    finally:
        for f, text in saved.items():
            pathlib.Path(f).write_text(text)


if __name__ == '__main__':
    main()
