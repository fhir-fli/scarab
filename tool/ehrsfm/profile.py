"""Scarab's draft functional profile of the HL7 EHR System Functional Model.

Reads tool/ehrsfm/functions.tsv (built by functions.py) and gives every one
of the 349 functions a stage from ROADMAP.md, with the reason. The rules are
by id prefix; the longest matching prefix wins, so a child inherits its
parent's stage unless it has its own rule. "Evidence of ..." children
(RI.1.1.x.1) follow their event.

Stages (ROADMAP.md section 3):
  1    sign in, find and register a patient
  2    one visit, start to finish (the first version people use)
  3    orders, results, medicines given, sync between devices
  4    later: named, wanted, not yet scheduled
  out  proposed as not scarab's; Grey decides

Approved with ROADMAP.md by Grey, 2026-11-25 ("Seems reasonable for now").

Each function also gets one column per other system (tool/ehrsfm/systems.tsv,
Grey 2026-11-29): "yes" or "partial" when that system's sources name a feature
mapped to it, blank when they do not (blank is "not listed", never "absent").
Features the HL7 model has no function for are added as NEW: rows with stage
"?" for Grey to stage. "flag" marks a function staged 4 or out that another
system has, for Grey to restage or confirm.

Run: python3 tool/ehrsfm/profile.py
Writes: tool/ehrsfm/profile.tsv and prints the count per stage and the flags.
"""
import csv
from collections import Counter
from pathlib import Path

HERE = Path(__file__).parent
IN = HERE / 'functions.tsv'
OUT = HERE / 'profile.tsv'
SYSTEMS = HERE / 'systems.tsv'
SYSTEM_NAMES = ('partner', 'o3', 'bahmni', 'connect2', 'icrc', 'omrs_android')

# id prefix -> (stage, reason)
RULES: dict[str, tuple[str, str]] = {
    # Overarching criteria apply to everything built.
    'OV': ('1', 'overarching criteria apply to every function built'),

    # ---- Trust infrastructure
    'TI': ('4', 'infrastructure not needed by the first stages'),
    'TI.1': ('1', 'security: needed before any record exists'),
    'TI.1.1': ('1', 'sign-in (login screen)'),
    'TI.1.2': ('1', 'who may do what (roles)'),
    'TI.1.3': ('1', 'access control'),
    'TI.1.3.1': ('1', 'emergency access (break-glass); EMERGENCY-ACCESS.md'),
    'TI.1.4': ('4', 'patients reading their own record'),
    'TI.1.5': ('2', 'who wrote and signed each entry'),
    'TI.1.6': ('2', 'consult packet leaves the device'),
    'TI.1.7': ('3', 'routing between devices and servers'),
    'TI.1.8': ('1', 'privacy; restricted records (bumblebee ADR-012)'),
    'TI.1.9': ('4', 'system measurements'),
    # Corrected 2026-11-29 on reading the function text: TI.1.10 is
    # service-level agreements; working offline is RI.1.1.1 criterion 05.
    'TI.1.10': ('4', 'service-level agreement information'),
    'TI.1.11': ('3', 'trusted exchange between devices'),
    'TI.2': ('1', 'audit: sign-in, password, access and break-glass events'),
    'TI.2.1.3': ('3', 'system events (backup, maintenance)'),
    'TI.2.1.3.1': ('1', 'system event audit, base'),
    'TI.2.1.3.2': ('1', 'app start is audited'),
    'TI.2.1.3.16': ('1', 'data corruption is audited'),
    'TI.2.1.4': ('3', 'clinical alerts audit, comes with decision support'),
    'TI.3': ('1', 'directory of users and places on the device'),
    'TI.4': ('2', 'coded data (SNOMED CT, LOINC, UCUM) from the first visit'),
    'TI.4.3': ('4', 'mapping between terminologies'),
    'TI.5': ('3', 'FHIR exchange beyond the device'),
    'TI.5.1.2': ('2', 'consult packet as a structured document'),
    'TI.5.4': ('4', 'interchange agreements with other organisations'),
    'TI.5.5': ('4', 'integration with other systems'),
    'TI.6': ('3', 'business rules, with decision support'),
    'TI.7': ('4', 'workflow engine'),
    'TI.8': ('2', 'backup before first clinical use (OE 2026-11-25; SAFER)'),
    'TI.9': ('4', 'system operations'),
    'TI.10': ('2', 'FHIR R4 resources as the clinical model'),
    'TI.10.3': ('4', 'mapping between clinical models'),

    # ---- Record infrastructure
    'RI': ('2', 'record lifecycle for clinical entries'),
    'RI.1.1.1': ('1', 'record created (registration); entries made offline (criterion 05)'),
    'RI.1.1.5': ('1', 'every view is recorded'),
    'RI.1.1.26': ('1', 'store is encrypted'),
    'RI.1.1.27': ('1', 'store is encrypted'),
    'RI.1.1.10': ('4', 'de-identification for research'),
    'RI.1.1.11': ('4', 'pseudonymisation for research'),
    'RI.1.1.12': ('4', 're-identification for research'),
    'RI.1.1.13': ('4', 'extraction for other use'),
    'RI.1.1.14': ('4', 'archive'),
    'RI.1.1.15': ('4', 'restore from archive'),
    'RI.1.1.16': ('3', 'destruction; cryptographic erase needs the key store'),
    'RI.1.1.19': ('3', 'merging duplicate patients'),
    'RI.1.1.20': ('3', 'undoing a merge'),
    'RI.1.1.21': ('3', 'linking records'),
    'RI.1.1.22': ('3', 'unlinking records'),
    'RI.1.1.23': ('out', 'legal hold: no legal department in a field clinic'),
    'RI.1.1.24': ('out', 'legal hold: no legal department in a field clinic'),
    'RI.1.1.6': ('3', 'output events, with print and export'),
    'RI.1.1.7': ('2', 'disclosure: the consult packet is a disclosure'),
    'RI.1.1.8': ('2', 'transmit: the consult packet'),
    'RI.1.1.9': ('3', 'receive from another device'),
    'RI.1.2.2': ('out', 'legal hold'),
    'RI.2': ('3', 'sync between devices (bumblebee phone to phone)'),
    'RI.3': ('4', 'archive and restore'),

    # ---- Care provision support
    'CPS': ('4', 'later'),
    'CPS.1.1': ('1', 'a patient record exists; search by identifier (criterion 12)'),
    'CPS.1.2': ('1', 'demographics (register screen); banner with photo (criterion 05)'),
    'CPS.1.3': ('1', 'quick registration (register screen)'),
    'CPS.1.4': ('4', 'referral request intake'),
    'CPS.1.5': ('2', 'the encounter itself'),
    'CPS.1.6': ('4', 'relationships between patients'),
    'CPS.1.6.1': ('3', 'family links (children with a parent)'),
    'CPS.1.6.2': ('out', 'related by insurance'),
    'CPS.1.7': ('4', 'preferences, directives, consents'),
    'CPS.1.7.3': ('3', 'consent, with the restricted compartment'),
    'CPS.10': ('2', 'help inside the app'),
    'CPS.2': ('4', 'data from outside sources'),
    'CPS.2.6': ('out', 'health data from claims'),
    'CPS.2.7': ('out', 'insurance eligibility and formulary benefit'),
    'CPS.2.8': ('4', 'data from medical devices (partner hardware unknown '
               'until December 2026)'),
    'CPS.3.1': ('2', 'standard assessments (questionnaires screen)'),
    'CPS.3.2': ('2', 'assessments driven by what is already known'),
    'CPS.3.11': ('2', 'encounter documentation'),
    # Corrected 2026-11-29: CPS.3.12 is spelling, thesaurus and text
    # shortcuts, not record quality (that is RI.1.4, stage 2).
    'CPS.3.12': ('4', 'medical spelling and text shortcuts'),
    'CPS.3.5': ('out', 'research protocols'),
    'CPS.3.8': ('3', 'response to decision-support prompts'),
    'CPS.4': ('3', 'ordering support'),
    'CPS.4.5': ('4', 'blood products'),
    'CPS.5': ('3', 'results'),
    'CPS.6': ('3', 'giving medicines and treatments'),
    'CPS.6.3': ('4', 'blood administration'),
    'CPS.6.4': ('4', 'specimen collection'),
    'CPS.9.2.1': ('2', 'consultation request and answer (consult packet)'),
    'CPS.9.3': ('3', 'print or export the record'),
    # Corrected 2026-11-29: CPS.9.6 is user-defined views. Search is
    # CPS.1.1 criterion 12; the banner is CPS.1.2 criterion 05 (both stage 1).
    'CPS.9.6': ('4', 'views set by user preference'),

    # ---- Care provision
    'CP': ('4', 'later'),
    'CP.1.1': ('2', 'history, taken during the visit'),
    'CP.1.2': ('2', 'allergies, needed before any medicine'),
    'CP.1.3': ('2', 'medication list'),
    'CP.1.4': ('2', 'problem list'),
    'CP.1.6': ('3', 'immunisations'),
    'CP.1.9': ('3', 'adverse events'),
    'CP.3.1': ('2', 'assessment (exam screen)'),
    'CP.3.2': ('2', 'clinical measurements (vitals screen, entered by hand)'),
    'CP.3.3': ('2', 'notes'),
    'CP.3.4': ('2', 'the plan of care and treatment (diagnoses are CP.1.4)'),
    'CP.4': ('3', 'orders'),
    'CP.4.1': ('4', 'order sets'),
    'CP.4.5': ('4', 'blood products'),
    'CP.4.6': ('3', 'referral orders'),
    'CP.5': ('3', 'results'),
    'CP.6': ('3', 'medicines and treatments given'),
    'CP.8.1': ('3', 'written instructions for the patient'),
    'CP.9.1': ('2', 'summary of care (consult packet)'),
    'CP.9.2': ('2', 'WHO EMT daily report, derived from the record (OE 2026-11-25)'),

    # ---- Administrative support
    'AS': ('4', 'later'),
    'AS.1.1': ('1', 'list of clinicians on the device (sign-in)'),
    'AS.1.8': ('out', 'credentialing is the deploying organisation\'s'),
    'AS.2': ('1', 'patient demographics and location'),
    'AS.2.2': ('4', 'location inside a facility'),
    'AS.2.4': ('out', 'bed assignment (inpatient)'),
    'AS.2.6': ('3', 'privacy consent, with the restricted compartment'),
    'AS.3': ('4', 'personal health records'),
    'AS.4.4': ('out', 'provider-employer communication'),
    'AS.6.4': ('1', 'triage category, with registration (OE 2026-11-25)'),
    'AS.6.6': ('1', 'acuity, with triage (OE 2026-11-25)'),
    'AS.7.2': ('2', 'encounter documentation'),
    'AS.7.3': ('out', 'financial reporting'),
    'AS.7.4': ('2', 'remote care (partner remote consult)'),
    'AS.8.2': ('out', 'billing codes'),
    'AS.8.3': ('out', 'cost information'),
    'AS.9': ('out', 'insurance and claims (CLAUDE.md: billing not a priority)'),

    # ---- Population health
    'POP': ('4', 'later'),
    'POP.5': ('out', 'organ and tissue donor management'),
    'POP.8': ('4', 'de-identified data requests'),
    'POP.2.1': ('2', 'surveillance data for the EMT daily report (OE 2026-11-25)'),
}


def rule_for(fid: str) -> tuple[str, str, str]:
    """Return (stage, reason, matched prefix) for a function id."""
    if fid.split('.')[-1].isdigit() and fid.count('.') >= 4 and \
            fid.startswith('RI.1.1.'):
        fid_for_match = fid.rsplit('.', 1)[0]  # Evidence-of child
    else:
        fid_for_match = fid
    parts = fid_for_match.split('.')
    for n in range(len(parts), 0, -1):
        key = '.'.join(parts[:n])
        if key in RULES:
            return (*RULES[key], key)
    raise KeyError(fid)


def load_systems(ids: set[str]) -> dict[str, dict[str, str]]:
    """function id -> {system: 'yes' | 'partial'}; checks every id exists."""
    rows = list(csv.reader(
        (l for l in SYSTEMS.open() if not l.startswith('#')), delimiter='\t'))
    header, rows = rows[0], rows[1:]
    assert header == ['system', 'feature', 'functions', 'cell', 'source',
                      'note'], header
    have: dict[str, dict[str, str]] = {}
    for row in rows:
        assert len(row) in (5, 6), row  # an empty note may lose its tab
        system, feature, functions, cell, source, note = (row + [''])[:6]
        assert system in SYSTEM_NAMES, system
        assert cell in ('yes', 'partial'), (feature, cell)
        assert source, feature
        assert cell == 'yes' or note, f'partial needs a reason: {feature}'
        if functions == '-':
            continue
        for fid in functions.split(','):
            assert fid in ids or fid.startswith('NEW:'), (feature, fid)
            mine = have.setdefault(fid, {})
            if mine.get(system) != 'yes':
                mine[system] = cell
    return have


def main() -> None:
    rows = list(csv.reader(
        (l for l in IN.open() if not l.startswith('#')), delimiter='\t'))
    header, rows = rows[0], rows[1:]
    assert header == ['id', 'title', 'criteria'], header
    have = load_systems({r[0] for r in rows})
    counts = Counter()
    used = set()
    flags = []
    cols = '\t'.join(SYSTEM_NAMES)
    with OUT.open('w') as out:
        out.write(f'id\tstage\treason\trule\ttitle\tcriteria\t{cols}\tflag\n')
        for fid, title, crit in rows:
            stage, reason, key = rule_for(fid)
            used.add(key)
            counts[stage] += 1
            cells = [have.get(fid, {}).get(s, '') for s in SYSTEM_NAMES]
            flag = ''
            if stage in ('4', 'out') and 'yes' in cells:
                flag = 'restage?'
                flags.append((fid, stage, title,
                              [s for s, c in zip(SYSTEM_NAMES, cells) if c == 'yes']))
            out.write(f'{fid}\t{stage}\t{reason}\t{key}\t{title}\t{crit}\t'
                      + '\t'.join(cells) + f'\t{flag}\n')
            out.flush()
        new = sorted(k for k in have if k.startswith('NEW:'))
        for fid in new:
            cells = [have[fid].get(s, '') for s in SYSTEM_NAMES]
            out.write(f'{fid}\t?\tnot in the HL7 model; Grey stages it\t\t'
                      f'{fid[4:]}\t\t' + '\t'.join(cells) + '\tstage?\n')
            out.flush()
    unused = sorted(set(RULES) - used)
    assert not unused, f'rules that match nothing: {unused}'
    print(f'{sum(counts.values())} functions', flush=True)
    for stage in ('1', '2', '3', '4', 'out'):
        print(f'  stage {stage}\t{counts[stage]}', flush=True)
    for s in SYSTEM_NAMES:
        n = sum(1 for r in rows if have.get(r[0], {}).get(s))
        print(f'  {s}: {n} HL7 functions named', flush=True)
    print(f'{len(new)} NEW rows: {", ".join(n[4:] for n in new)}', flush=True)
    print(f'{len(flags)} staged 4 or out but another system has it:', flush=True)
    for fid, stage, title, who in flags:
        print(f'  {fid}\t{stage}\t{title}\t{",".join(who)}', flush=True)


if __name__ == '__main__':
    main()
