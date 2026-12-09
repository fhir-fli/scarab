#!/usr/bin/env python3
"""Write assets/demo_patient.json: the fake patient of the-tinkering
prototype visit-v44.html as FHIR R4 records.

Every text shown in the prototype is passed through P(), and --check makes
sure each one is found in the prototype, so a typo here cannot drift from
the design. Times are the prototype's, on 2026-12-06 to 2026-12-08, at
-06:00 (Honduras, where the fake phone numbers are).

Unit labels and codes follow the R4 vital-signs examples.

Usage: python3 -I tool/demo_patient.py ../the-tinkering/prototypes/visit-v44.html
"""
import json
import sys
import uuid

BASE = 'https://fhir-fli.dev/scarab/demo/'
BB = 'http://fhir-fli.dev/bumblebee/StructureDefinition/'
LOINC, SCT, UCUM = 'http://loinc.org', 'http://snomed.info/sct', 'http://unitsofmeasure.org'
SHOWN = []


def P(text):
    """Text the prototype shows."""
    SHOWN.append(text)
    return text


def rid(key):
    return str(uuid.uuid5(uuid.NAMESPACE_URL, BASE + key))


def at(day, hm):
    return f'2026-12-{day:02d}T{hm}:00-06:00'


def ref(kind, key):
    return {'reference': f'{kind}/{rid(key)}'}


def rec(kind, key, profile=None, **body):
    r = {'resourceType': kind, 'id': rid(key)}
    if profile:
        r['meta'] = {'profile': [BB + profile]}
    r.update(body)
    return r


PT = ref('Patient', 'patient')
ENC = ref('Encounter', 'stay')

patient = rec(
    'Patient', 'patient', 'bumblebee-patient',
    extension=[{
        'url': 'http://hl7.org/fhir/StructureDefinition/individual-genderIdentity',
        'extension': [{'url': 'value', 'valueCodeableConcept': {
            'coding': [{'system': SCT, 'code': '446151000124109',
                        'display': 'Male gender identity'}],
            'text': P('Man')}}]}],
    identifier=[{'system': 'http://fhir-fli.dev/bumblebee/mrn',
                 'value': P('1205-306-K')}],
    name=[{'use': 'official', 'family': P('Ramírez'), 'given': [P('Jefferson')]}],
    gender='male',
    birthDate=P('1982-03-11'),
)

# Arrival is not in the prototype; the first record of the stay is the
# 08:16 vitals set, so the stay starts there (derived).
stay = rec(
    'Encounter', 'stay', 'bumblebee-encounter',
    # bumblebee requires the deployment that made the record; this one is
    # the demo. The system follows bumblebee's mrn and alias systems.
    extension=[{'url': BB + 'deployment-tag', 'valueIdentifier': {
        'system': 'http://fhir-fli.dev/bumblebee/deployment', 'value': 'DEMO'}}],
    status='in-progress',
    **{'class': {'system': 'http://terminology.hl7.org/CodeSystem/v3-ActCode',
                 'code': 'IMP', 'display': 'inpatient encounter'}},
    subject=PT,
    period={'start': at(6, '08:16')},
)


def status(code):
    return {'coding': [{'system': 'http://terminology.hl7.org/CodeSystem/condition-clinical',
                        'code': code}]}


def category(code):
    return [{'coding': [{'system': 'http://terminology.hl7.org/CodeSystem/condition-category',
                         'code': code}]}]


# Acute: what is being treated in this stay (bumblebee: a diagnosis made at
# this visit). Chronic and past: standing problems, active or resolved.
conditions = [
    rec('Condition', 'pneumothorax', 'bumblebee-diagnosis',
        clinicalStatus=status('active'), category=category('encounter-diagnosis'),
        code={'text': P('Left tension pneumothorax, needle decompression')},
        subject=PT, encounter=ENC, onsetDateTime=at(6, '08:40')),
    rec('Condition', 'rib-fractures', 'bumblebee-diagnosis',
        clinicalStatus=status('active'), category=category('encounter-diagnosis'),
        code={'text': P('Left rib fractures 7–9, fall from roof')},
        subject=PT, encounter=ENC, onsetDateTime=at(6, '08:16')),
    rec('Condition', 'hypertension', 'bumblebee-problem',
        clinicalStatus=status('active'), category=category('problem-list-item'),
        code={'text': P('Hypertension')}, subject=PT, onsetString=P('about 2018')),
    rec('Condition', 'pneumonia-2019', 'bumblebee-problem',
        clinicalStatus=status('resolved'), category=category('problem-list-item'),
        code={'text': P('Community-acquired pneumonia')}, subject=PT,
        onsetDateTime=P('2019')),
    rec('Condition', 'wrist-fracture-2015', 'bumblebee-problem',
        clinicalStatus=status('resolved'), category=category('problem-list-item'),
        code={'text': P('Left wrist fracture')}, subject=PT, onsetDateTime=P('2015')),
]


def allergy(key, what, reactions, severity, recorded):
    return rec(
        'AllergyIntolerance', key, 'bumblebee-allergy',
        clinicalStatus={'coding': [{
            'system': 'http://terminology.hl7.org/CodeSystem/allergyintolerance-clinical',
            'code': 'active'}]},
        code={'text': P(what)}, patient=PT, recordedDate=P(recorded),
        reaction=[{'manifestation': [{'text': P(x)} for x in reactions],
                   'severity': P(severity)}])


allergies = [
    allergy('penicillin', 'Penicillin', ['Hives', 'throat swelling'], 'severe', '2024-07-02'),
    allergy('sulfamethoxazole', 'Sulfamethoxazole', ['Rash'], 'mild', '2019-11-18'),
]

# Vitals table: time -> BP, HR, RR, SpO2 and air, temperature, pain.
VITALS = [
    ('08:16', '138/86', '96', '24', ('95', 'RA'), '36.9', '7'),
    ('08:35', '92/58', '128', '34', ('84', 'RA'), None, '9'),
    ('08:50', '118/74', '104', '24', ('94', 'O₂'), None, '6'),
    ('10:00', '124/78', '98', '22', ('96', 'O₂'), '37.1', '5'),
    ('12:00', '128/80', '92', '20', ('97', 'O₂'), '37.0', '4'),
]
VITAL_CAT = [{'coding': [{'system': 'http://terminology.hl7.org/CodeSystem/observation-category',
                          'code': 'vital-signs'}]}]


def qty(value, unit, code):
    return {'value': float(value) if '.' in value else int(value), 'unit': unit,
            'system': UCUM, 'code': code}


def loinc(*codes):
    return {'coding': [{'system': LOINC, 'code': c, 'display': d} for c, d in codes]}


def vital(key, hm, code, profile='bumblebee-vital-signs', category=VITAL_CAT, **value):
    return rec('Observation', key, profile, status='final', category=category,
               code=code, subject=PT, encounter=ENC, effectiveDateTime=at(6, hm), **value)


vitals = []
for hm, bp, hr, rr, (spo2, air), temp, pain in VITALS:
    sys_, dia = P(bp).split('/')
    vitals += [
        vital(f'bp-{hm}', hm, loinc(('85354-9', 'Blood pressure panel with all children optional')),
              component=[
                  {'code': loinc(('8480-6', 'Systolic blood pressure')),
                   'valueQuantity': qty(sys_, 'mmHg', 'mm[Hg]')},
                  {'code': loinc(('8462-4', 'Diastolic blood pressure')),
                   'valueQuantity': qty(dia, 'mmHg', 'mm[Hg]')}]),
        vital(f'hr-{hm}', hm, loinc(('8867-4', 'Heart rate')),
              valueQuantity=qty(P(hr), 'beats/minute', '/min')),
        vital(f'rr-{hm}', hm, loinc(('9279-1', 'Respiratory rate')),
              valueQuantity=qty(P(rr), 'breaths/minute', '/min')),
        # RA or O₂ is all the prototype says; the flow is not recorded.
        vital(f'spo2-{hm}', hm, loinc(
            ('2708-6', 'Oxygen saturation in Arterial blood'),
            ('59408-5', 'Oxygen saturation in Arterial blood by Pulse oximetry')),
            valueQuantity=qty(P(spo2), '%', '%'),
            note=[{'text': 'room air' if P(air) == 'RA' else 'on oxygen'}]),
        vital(f'pain-{hm}', hm, loinc(('72514-3', 'Pain severity - 0-10 verbal numeric rating [Score] - Reported')),
              profile='bumblebee-pain-score', category=None,
              valueQuantity=qty(P(pain), 'score', '{score}')),
    ]
    if temp:
        vitals.append(vital(f'temp-{hm}', hm, loinc(('8310-5', 'Body temperature')),
                            valueQuantity=qty(P(temp), 'C', 'Cel')))
for v in vitals:
    if v.get('category') is None:
        del v['category']

RECORDS = [patient, stay, *conditions, *allergies, *vitals]


def main(prototype):
    html = open(prototype, encoding='utf-8').read()
    missing = [t for t in SHOWN if t not in html]
    if missing:
        sys.exit(f'not in {prototype}: {missing}')
    bundle = {'resourceType': 'Bundle', 'type': 'collection',
              'entry': [{'fullUrl': f"{BASE}{r['resourceType']}/{r['id']}", 'resource': r}
                        for r in RECORDS]}
    with open('assets/demo_patient.json', 'w', encoding='utf-8') as fh:
        json.dump(bundle, fh, ensure_ascii=False, indent=1)
        fh.write('\n')
    print(f'{len(RECORDS)} records, {len(SHOWN)} texts found in the prototype', flush=True)


if __name__ == '__main__':
    main(sys.argv[1])
