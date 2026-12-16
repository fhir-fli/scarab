#!/usr/bin/env python3
"""Write assets/demo_patients.json: the ten fake patients of the-tinkering
prototype patients-v15.html (accepted by Grey 2026-12-13) as FHIR R4
records, for the Patients screen of a demo build.

The patients are read from the prototype's own BASE array, so nothing here
is typed twice. What the prototype shows, and where it goes:

- given and family name: Patient.name, use official.
- a temporary name (Heron): Patient.name, use temp (R4 NameUse "temp": "A
  temporary name"), no family name.
- also known as: Patient.name, use nickname, as text.
- date of birth: Patient.birthDate. With none, the estimated age, written
  as the birth year it implies on the prototype's TODAY (2026-11-22), and
  bumblebee's birth-date-estimated extension marking it a guess.
- sex: Patient.gender.
- where they live: Patient.address.text (as the chart's fake patient).
- phone: Patient.telecom, system phone.
- number: bumblebee's mrn identifier in Scarab's decided form (Grey
  2026-12-14): phone code 00 (a phone not yet joined), seven digits, and an
  ISO/IEC 7064 MOD 37-2 check character over all nine, "00-482-7153-K".
  The prototype's numbers (M3-A1-0007) predate that decision, so the
  digits are drawn at random, seeded by the prototype's id: the same on
  every run.
- caregiver: a bumblebee RelatedPerson ("a parent, guardian or caregiver
  with the patient") for the patient, with their name. The prototype does
  not say how they are related, so relationship is left out.
- twin: Patient.multipleBirthBoolean.

The prototype's photos are drawn initials, not photographs, so no
Patient.photo is written.

Every record is labelled fake twice, as tool/demo_patient.py does: the HL7
test-data label (HTEST) and bumblebee's deployment tag DEMO.

Usage: python3 -I tool/demo_patients.py ../the-tinkering/prototypes/patients-v15.html
"""
import json
import random
import re
import sys
import uuid

BASE = 'https://fhir-fli.dev/scarab/demo/'
BB = 'http://fhir-fli.dev/bumblebee/StructureDefinition/'
MRN = 'http://fhir-fli.dev/bumblebee/mrn'
HTEST = {'system': 'http://terminology.hl7.org/CodeSystem/v3-ActReason',
         'code': 'HTEST', 'display': 'test health data'}
DEMO = {'url': BB + 'deployment-tag', 'valueIdentifier': {
    'system': 'http://fhir-fli.dev/bumblebee/deployment', 'value': 'DEMO'}}
SEX = {'Female': 'female', 'Male': 'male', 'Other': 'other', 'Not known': 'unknown'}
KEYS = {'id', 'given', 'family', 'temp', 'aka', 'dob', 'est', 'sex', 'where',
        'caregiver', 'phone', 'photo', 'twin'}
# The prototype's TODAY (patients-v15: new Date('2026-11-22')): its
# estimated ages are as of that day.
TODAY_YEAR = 2026
ALNUM = '0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ*'


def check_char(s):
    """ISO/IEC 7064 MOD 37-2, as the prototype's checkChar."""
    p = 0
    for c in s.replace('-', '').upper():
        p = ((p + ALNUM.index(c)) * 2) % 37
    return ALNUM[(38 - p) % 37]


def record_number(seed):
    """Scarab's record number, as newRecordNumber makes it, for phone 00:
    never a check character of O, I or *."""
    r = random.Random(seed)
    while True:
        d = f'{r.randrange(10 ** 7):07d}'
        c = check_char('00' + d)
        if c not in 'OI*':
            return f'00-{d[:3]}-{d[3:]}-{c}'


def rid(key):
    return str(uuid.uuid5(uuid.NAMESPACE_URL, BASE + key))


def rec(kind, key, profile, **body):
    r = {'resourceType': kind, 'id': rid(key),
         'meta': {'profile': [BB + profile], 'security': [HTEST]}}
    r.update(body)
    r['extension'] = [*body.get('extension', []), DEMO]
    return r


def people(html):
    """The prototype's BASE array, one dict per patient."""
    m = re.search(r'const BASE = \[(.*?)\n\];', html, re.S)
    if not m:
        sys.exit('no BASE array in the prototype')
    out = []
    for obj in re.findall(r'\{[^{}]*\}', m.group(1)):
        js = re.sub(r"'((?:[^'\\]|\\.)*)'", lambda q: json.dumps(q.group(1)), obj)
        js = re.sub(r'([{,]\s*)(\w+):', r'\1"\2":', js)
        p = json.loads(js)
        unknown = set(p) - KEYS
        if unknown:
            sys.exit(f'{p["id"]}: fields this script does not place: {unknown}')
        out.append(p)
    return out


def patient(p):
    key = 'patient-' + p['id']
    names = ([{'use': 'temp', 'given': [p['given']]}] if p.get('temp')
             else [{'use': 'official', 'family': p['family'], 'given': [p['given']]}])
    if p['aka']:
        names.append({'use': 'nickname', 'text': p['aka']})
    body = {
        'identifier': [{'system': MRN, 'value': record_number(p['id'])}],
        'name': names,
        'gender': SEX[p['sex']],
    }
    ext = []
    if p['dob']:
        body['birthDate'] = p['dob']
    elif p['est']:
        n, unit = p['est'].split(' ')
        if unit != 'years':
            sys.exit(f"{p['id']}: estimated age in {unit}")
        body['birthDate'] = f'{TODAY_YEAR - int(n):04d}'
        ext.append({'url': BB + 'birth-date-estimated', 'valueBoolean': True})
    if p['phone']:
        body['telecom'] = [{'system': 'phone', 'value': p['phone']}]
    if p['where']:
        body['address'] = [{'text': p['where']}]
    if p.get('twin') or p['id'] in TWIN_TOO:
        body['multipleBirthBoolean'] = True
    out = [rec('Patient', key, 'bumblebee-patient', extension=ext, **body)]
    if p['caregiver']:
        given, family = p['caregiver'].rsplit(' ', 1)
        out.append(rec('RelatedPerson', key + '-caregiver', 'bumblebee-related-person',
                       patient={'reference': f'Patient/{rid(key)}'},
                       name=[{'family': family, 'given': [given]}]))
    return out


# patients-v15 marks only Wisline Pierre as a twin; her sister Jeanne has
# the same date of birth, caregiver, phone and address, and a twin is a
# twin both ways. Marked here, not in the accepted prototype.
TWIN_TOO = {'M3-A1-0021'}


def main(prototype):
    html = open(prototype, encoding='utf-8').read()
    ps = people(html)
    records = [r for p in ps for r in patient(p)]
    bundle = {'resourceType': 'Bundle', 'type': 'collection',
              'entry': [{'fullUrl': f"{BASE}{r['resourceType']}/{r['id']}", 'resource': r}
                        for r in records]}
    with open('assets/demo_patients.json', 'w', encoding='utf-8') as fh:
        json.dump(bundle, fh, ensure_ascii=False, indent=1)
        fh.write('\n')
    print(f'{len(ps)} patients, {len(records)} records, from {prototype}', flush=True)


if __name__ == '__main__':
    main(sys.argv[1])
