"""Mutation check for estimated ages written as an estimated birth date
(bumblebee birth-date-estimated, 2026-12-15).

Each mutation removes one rule: how the birth date is written, how it is
read back, where it is shown. The tests must fail for every one. Run from
the repo root:

    python3 -I tool/mutations/estimated_birth_date_mutations.py OUT.tsv

Writes one line per mutation as it finishes; restores each file from the
copy read at the start, after each mutation and at the end.
"""
import os
import pathlib
import signal
import subprocess
import sys

FACTS = 'lib/core/fhir/patient_facts.dart'
REG = 'lib/core/fhir/registration.dart'
VIEWS = 'lib/features/patient_list_hub/widgets/patient_views.dart'
BANNER = 'lib/features/chart/widgets/chart_banner.dart'
DEM = 'lib/features/chart/screens/demographics_screen.dart'
TIMEOUT_S = 900
TESTS = [
    'test/unit/core/fhir',
    'test/widget/features/patient_list_hub',
    'test/widget/features/chart/chart_screen_test.dart',
]

MUTATIONS = [
    ('registration writes a whole date', REG,
     '? estimatedBirthDate(estimate, f.ageUnit, today)',
     '? FhirDate.fromDateTime(today)'),
    ('registration leaves out the flag', REG,
     '      if (birth == null && estimate != null)\n        FhirExtension(',
     '      if (false)\n        FhirExtension('),
    ('estimated year one too early', FACTS,
     "'${today.year - count}'", "'${today.year - count - 1}'"),
    ('a small child written to the year only', FACTS,
     'if (unit == AgeUnit.years && count > 5) {',
     'if (unit == AgeUnit.years) {'),
    ('estimated month one too late', FACTS,
     'today.month - 1 - months;', 'today.month - months;'),
    ('a flag set false still counts', FACTS,
     '(e.valueX! as FhirBoolean).valueBoolean == true,', 'true,'),
    ('the flag with no birth date counts', FACTS,
     '    p.birthDate != null &&', '    true &&'),
    ('an estimate in months never turns to years', FACTS,
     'return months >= 24', 'return months >= 2400'),
    ('search takes only the estimated year itself', FACTS,
     '(born - year).abs() <= estimateSlackYears', 'born == year'),
    ('the list shows the guessed year as a date', VIEWS,
     '  if (p.birthDateEstimated) return null;\n', ''),
    ('the banner shows the guessed year as a date of birth', BANNER,
     'final birth = estimated ? null : patient.birthDate?.valueDateTime;',
     'final birth = patient.birthDate?.valueDateTime;'),
    ('the banner leaves out the estimated age', BANNER,
     'if (about != null)', 'if (about != null && false)'),
    ('Demographics shows the guessed year as a date', DEM,
     '    if (isBirthDateEstimated(p)) {', '    if (false) {'),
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
