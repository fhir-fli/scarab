"""Mutation check for the Patients screen (the-tinkering patients-v15).

Each mutation removes one rule from the screen, its search or its rows.
The Patients tests must fail for every one. Run from the repo root:

    python3 -I tool/mutations/patients_mutations.py OUT.tsv

Writes one line per mutation as it finishes; restores each file from the
copy read at the start, after each mutation and at the end.
"""
import pathlib
import subprocess
import sys

FACTS = 'lib/core/fhir/patient_facts.dart'
VIEWS = 'lib/features/patient_list_hub/widgets/patient_views.dart'
SCREEN = 'lib/features/patient_list_hub/screens/patient_list_hub_screen.dart'
PROVIDERS = 'lib/shared/providers/patient_list_providers.dart'
DIALOG = 'lib/features/patient_list_hub/widgets/create_list_dialog.dart'
TESTS = [
    'test/unit/core/fhir/patient_facts_test.dart',
    'test/unit/shared/providers/patient_list_providers_test.dart',
    'test/widget/features/patient_list_hub/patient_list_hub_test.dart',
    'test/widget/features/patient_list_hub/create_list_dialog_test.dart',
]

MUTATIONS = [
    ('birth year does not match', FACTS,
     'if (b != null && b.year == year) return false;', ''),
    ('estimate matches its year only', FACTS,
     'const estimateSlackYears = 5;', 'const estimateSlackYears = 0;'),
    ('phone not searched', FACTS,
     '_digits(ph).contains(d)) {', '_digits(ph) == "never") {'),
    ('number not searched', FACTS,
     "n.toUpperCase().replaceAll('-', '').contains(qid)) {",
     "n.toUpperCase() == 'never') {"),
    ('caregiver not searched', FACTS,
     "[name ?? '', ...aka, ...caregivers, lives ?? '']",
     "[name ?? '', ...aka, lives ?? '']"),
    ('also known as not searched', FACTS,
     "[name ?? '', ...aka, ...caregivers, lives ?? '']",
     "[name ?? '', ...caregivers, lives ?? '']"),
    ('no sound-alike match', FACTS,
     'bool _tokSim(String a, String b) => a == b || _skel(a) == _skel(b);',
     'bool _tokSim(String a, String b) => a == b;'),
    ('accents kept', FACTS,
     ".map((c) => _unaccent[c] ?? c)", ".map((c) => c)"),
    ('no ages in months', FACTS,
     'if (years >= 2) return AgeShown(years, AgeUnit.years);',
     'return AgeShown(years, AgeUnit.years);'),
    ('estimate unit read as years', FACTS,
     '      AgeUnit.of(e),\n', '      AgeUnit.years,\n'),
    ('birth year ignores the unit', FACTS,
     'return a.count * unit.inDays / AgeUnit.years.inDays;',
     'return a.count.toDouble();'),
    ('Arabic letters dropped', FACTS,
     "RegExp(r'[^\\p{L}\\p{N} ]', unicode: true)",
     "RegExp('[^a-z0-9 ]')"),
    ('estimate not marked about', FACTS,
     '      estimated: true,\n', ''),
    ('twin not read', FACTS,
     'FhirBoolean(:final valueBoolean) => valueBoolean ?? false,',
     'FhirBoolean() => false,'),
    ('search not logged', PROVIDERS,
     'logPatientSearch(ref.read(chartLogProvider), query);', ''),
    ('tablet: no phone under where they live', VIEWS,
     '(p) => [line(p.lives ?? l.ptNotRecorded), br, _phone(l, p, dim)],',
     '(p) => [line(p.lives ?? l.ptNotRecorded)],'),
    ('one column per fact on a tablet', VIEWS,
     'const roomyWidth = 1100.0;', 'const roomyWidth = 600.0;'),
    ('no line between phone rows', VIEWS,
     'if (i > 0) const Divider(height: 1),', ''),
    ('similar names not marked on a phone', VIEWS,
     '                if (similar.containsKey(p.id))\n',
     '                if (similar.containsKey(p.id) && false)\n'),
    ('table kept when too narrow for it', VIEWS,
     'if (left - others < _leastName) {', 'if (false) {'),
    ('name column never squeezed', VIEWS,
     'widths[nameAt] = left - others;', ''),
    ('opened row in the narrow rows: no phone', VIEWS,
     'opened!(h.patient, RowLayout.rows),',
     'opened!(h.patient, RowLayout.table),'),
    ('list names compared by the search fold', DIALOG,
     '  return key(a) == key(b);',
     "  String f(String s) => key(s)\n"
     "      .replaceAll(RegExp('[^a-z0-9 ]'), '')\n"
     "      .replaceAllMapped(RegExp(r'(.)\\1+'), (m) => m[1]!);\n"
     '  return f(a) == f(b);'),
    ('Open chart for every role', SCREEN,
     'if (ref.watch(opensChartsProvider))', 'if (true)'),
    ('a clinician\'s list patient does not open the chart', SCREEN,
     'onTap: chart ? (p) => _openChart(p.id) : _toggle,', 'onTap: _toggle,'),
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
            assert original.count(old) == 1, name
            pathlib.Path(path).write_text(original.replace(old, new))
            r = subprocess.run(
                ['flutter', 'test', *TESTS],
                capture_output=True, text=True)
            pathlib.Path(path).write_text(original)
            verdict = 'caught' if r.returncode != 0 else 'MISSED'
            out.write(f'{verdict}\t{name}\n')
            out.flush()
            print(verdict, name, flush=True)
    finally:
        for f, text in saved.items():
            pathlib.Path(f).write_text(text)


if __name__ == '__main__':
    main()
