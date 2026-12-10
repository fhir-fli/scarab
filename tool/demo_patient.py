#!/usr/bin/env python3
"""Write assets/demo_patient.json: the fake patient of the-tinkering
prototype visit-v44.html as FHIR R4 records.

Each value is checked against the prototype: the HTML around it (SHOWN)
must appear there word for word, and the vitals must equal its vitals table
cell for cell. Times are the prototype's, on 2026-12-06 to 2026-12-08, at
-06:00 (Honduras, where the fake phone numbers are). Dates and times the
prototype leaves out come from its own notes (NOTES in its script).

Every record is labelled fake twice: the HL7 test-data label (HTEST) and
bumblebee's deployment tag DEMO, so one search finds all of them.

Unit labels and codes follow the R4 vital-signs examples.

Usage: python3 -I tool/demo_patient.py ../the-tinkering/prototypes/visit-v44.html
"""
import base64
import json
import re
import sys
import uuid

BASE = 'https://fhir-fli.dev/scarab/demo/'
BB = 'http://fhir-fli.dev/bumblebee/StructureDefinition/'
LOINC, SCT, UCUM = 'http://loinc.org', 'http://snomed.info/sct', 'http://unitsofmeasure.org'
SHOWN = []
HTEST = {'system': 'http://terminology.hl7.org/CodeSystem/v3-ActReason',
         'code': 'HTEST', 'display': 'test health data'}
DEMO = {'url': BB + 'deployment-tag', 'valueIdentifier': {
    'system': 'http://fhir-fli.dev/bumblebee/deployment', 'value': 'DEMO'}}


def P(text, html=None):
    """A value the prototype shows, inside [html] when the value alone is too
    short to find (a digit, a year)."""
    SHOWN.append(html or text)
    return text


def rid(key):
    return str(uuid.uuid5(uuid.NAMESPACE_URL, BASE + key))


def at(day, hm):
    return f'2026-12-{day:02d}T{hm}:00-06:00'


def ref(kind, key):
    return {'reference': f'{kind}/{rid(key)}'}


def rec(kind, key, profile, **body):
    r = {'resourceType': kind, 'id': rid(key),
         'meta': {'profile': [BB + profile], 'security': [HTEST]}}
    r.update(body)
    r['extension'] = [*body.get('extension', []), DEMO]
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
            'text': P('Man', "['gender','Gender','Man']")}}]}],
    identifier=[{'system': 'http://fhir-fli.dev/bumblebee/mrn',
                 'value': P('1205-306-K', 'No. <strong class="mono">1205-306-K</strong>')}],
    name=[{'use': 'official', 'family': P('Ramírez'), 'given': [P('Jefferson')]}],
    gender=P('male', 'Sex <strong>male</strong>'),
    birthDate=P('1982-03-11', 'DOB <strong>1982-03-11</strong>'),
    # Demographics (the prototype's DEM). "Spanish; speaks some English":
    # Spanish preferred, English also spoken; R4 has no element for how
    # well, so "some" is not recorded.
    telecom=[{'system': 'phone', 'value': P('+504 9812 4471', "['phone','Phone','+504 9812 4471']")}],
    address=[{'text': P('Barrio La Ceiba, house 14')}],
    communication=[
        {'language': {'coding': [{'system': 'urn:ietf:bcp:47', 'code': 'es', 'display': 'Spanish'}],
                      'text': P('Spanish', "'Spanish; speaks some English'")},
         'preferred': True},
        {'language': {'coding': [{'system': 'urn:ietf:bcp:47', 'code': 'en', 'display': 'English'}],
                      'text': 'English'}}],
    contact=[{
        'relationship': [{'coding': [{'system': 'http://terminology.hl7.org/CodeSystem/v3-RoleCode',
                                      'code': 'WIFE', 'display': 'wife'}],
                          'text': P('wife', 'Lucía Ramírez, wife,')}],
        'name': {'family': 'Ramírez', 'given': ['Lucía']},
        'telecom': [{'system': 'phone', 'value': P('+504 9812 4470', 'wife, +504 9812 4470')}]}],
)

# Arrival: the Dec 6 emergency note, "Arrived 08:05 by private car".
stay = rec(
    'Encounter', 'stay', 'bumblebee-encounter',
    status='in-progress',
    **{'class': {'system': 'http://terminology.hl7.org/CodeSystem/v3-ActCode',
                 'code': 'IMP', 'display': 'inpatient encounter'}},
    subject=PT,
    period={'start': at(6, P('08:05', 'Arrived 08:05'))},
)


def status(code):
    return {'coding': [{'system': 'http://terminology.hl7.org/CodeSystem/condition-clinical',
                        'code': code}]}


def category(code):
    return [{'coding': [{'system': 'http://terminology.hl7.org/CodeSystem/condition-category',
                         'code': code}]}]


# Acute: what is being treated in this stay (bumblebee: a diagnosis made at
# this visit). Chronic and past: standing problems, active or resolved.
# Onsets from the notes: the fall "around 07:30" (Dec 6 emergency note);
# the tension pneumothorax "At 08:35" (procedure note), decompressed 08:40.
conditions = [
    rec('Condition', 'pneumothorax', 'bumblebee-diagnosis',
        clinicalStatus=status('active'), category=category('encounter-diagnosis'),
        code={'text': P('Left tension pneumothorax, needle decompression',
                        '<span class="p">Left tension pneumothorax, needle decompression</span>')},
        subject=PT, encounter=ENC, onsetDateTime=at(6, P('08:35', 'At 08:35'))),
    rec('Condition', 'rib-fractures', 'bumblebee-diagnosis',
        clinicalStatus=status('active'), category=category('encounter-diagnosis'),
        code={'text': P('Left rib fractures 7–9, fall from roof',
                        '<span class="p">Left rib fractures 7–9, fall from roof</span>')},
        subject=PT, encounter=ENC, onsetDateTime=at(6, P('07:30', 'around 07:30'))),
    rec('Condition', 'hypertension', 'bumblebee-problem',
        clinicalStatus=status('active'), category=category('problem-list-item'),
        code={'text': P('Hypertension')}, subject=PT,
        onsetString=P('about 2018', '<span class="p">Hypertension</span><span class="d">since about 2018</span>')),
    rec('Condition', 'pneumonia-2019', 'bumblebee-problem',
        clinicalStatus=status('resolved'), category=category('problem-list-item'),
        code={'text': P('Community-acquired pneumonia')}, subject=PT,
        onsetDateTime=P('2019', "['Community-acquired pneumonia','2019']")),
    rec('Condition', 'wrist-fracture-2015', 'bumblebee-problem',
        clinicalStatus=status('resolved'), category=category('problem-list-item'),
        code={'text': P('Left wrist fracture')}, subject=PT,
        onsetDateTime=P('2015', "['Left wrist fracture','2015']")),
]


# The prototype says "Updated" with a date; R4 has no such element (meta
# lastUpdated is set by the store), so the date is kept as recordedDate.
def allergy(key, what, reactions, severity, recorded):
    P(what, f'<div class="a">{what}</div><div class="r">{", ".join(reactions)} · '
            f'{severity}</div><div class="u">Updated {recorded}</div>')
    return rec(
        'AllergyIntolerance', key, 'bumblebee-allergy',
        clinicalStatus={'coding': [{
            'system': 'http://terminology.hl7.org/CodeSystem/allergyintolerance-clinical',
            'code': 'active'}]},
        code={'text': what}, patient=PT, recordedDate=recorded,
        reaction=[{'manifestation': [{'text': x} for x in reactions],
                   'severity': severity}])


allergies = [
    allergy('penicillin', 'Penicillin', ['Hives', 'throat swelling'], 'severe', '2024-07-02'),
    allergy('sulfamethoxazole', 'Sulfamethoxazole', ['Rash'], 'mild', '2019-11-18'),
]

# Vitals table: time -> BP, HR, RR, SpO2 and air, temperature, pain.
# The table shows times only. The first four are Dec 6 (the emergency and
# procedure notes quote 08:16, 08:35 and 08:50). The last, "now" column
# equals the Dec 8 07:40 progress note's examination, so it is Dec 8. The
# 10:00 values equal the 11:20 ward-arrival set in the Dec 6 nursing note;
# the time is kept as the table shows it.
VITALS = [
    ('08:16', '138/86', '96', '24', ('95', 'RA'), '36.9', '7'),
    ('08:35', '92/58', '128', '34', ('84', 'RA'), None, '9'),
    ('08:50', '118/74', '104', '24', ('94', 'O₂'), None, '6'),
    ('10:00', '124/78', '98', '22', ('96', 'O₂'), '37.1', '5'),
    ('12:00', '128/80', '92', '20', ('97', 'O₂'), '37.0', '4'),
]
def loinc(*codes):
    return {'coding': [{'system': LOINC, 'code': c, 'display': d} for c, d in codes]}


# The prototype shows RA or O₂. What was breathed, as US Core's pulse
# oximetry components (3150-0 concentration, 3151-8 flow), from the notes:
# air at 08:16 and 08:35; "15 L by mask" at 08:50; "with oxygen", flow not
# written, at the 11:20 ward arrival that the 10:00 column copies; "2 L
# nasal cannula" on Dec 8.
def flow(litres):
    c = {'code': loinc(('3151-8', 'Inhaled oxygen flow rate'))}
    if litres is None:
        c['dataAbsentReason'] = {'coding': [{
            'system': 'http://terminology.hl7.org/CodeSystem/data-absent-reason',
            'code': 'unknown'}]}
    else:
        # US Core 3.1.0 pulse oximetry fixes the code l/min.
        c['valueQuantity'] = {'value': litres, 'unit': 'l/min', 'system': UCUM,
                              'code': 'l/min'}
    return c


AIR = {'code': loinc(('3150-0', 'Inhaled oxygen concentration')), 'valueQuantity': {'value': 21, 'unit': '%', 'system': UCUM, 'code': '%'}}
OXYGEN = {'08:16': AIR, '08:35': AIR, '08:50': flow(15), '10:00': flow(None),
          '12:00': flow(2)}
VITAL_CAT = [{'coding': [{'system': 'http://terminology.hl7.org/CodeSystem/observation-category',
                          'code': 'vital-signs'}]}]


def qty(value, unit, code):
    return {'value': float(value) if '.' in value else int(value), 'unit': unit,
            'system': UCUM, 'code': code}




def vital(key, hm, code, profile='bumblebee-vital-signs', **value):
    if profile == 'bumblebee-vital-signs':
        value['category'] = VITAL_CAT
    return rec('Observation', key, profile, status='final', code=code, subject=PT,
               encounter=ENC, effectiveDateTime=at(8 if hm == '12:00' else 6, hm), **value)


vitals = []
for hm, bp, hr, rr, (spo2, air), temp, pain in VITALS:
    # The prototype's RA or O₂ must agree with what was breathed.
    assert (OXYGEN[hm] is AIR) == (air == 'RA'), hm
    sys_, dia = bp.split('/')
    vitals += [
        vital(f'bp-{hm}', hm, loinc(('85354-9', 'Blood pressure panel with all children optional')),
              component=[
                  {'code': loinc(('8480-6', 'Systolic blood pressure')),
                   'valueQuantity': qty(sys_, 'mmHg', 'mm[Hg]')},
                  {'code': loinc(('8462-4', 'Diastolic blood pressure')),
                   'valueQuantity': qty(dia, 'mmHg', 'mm[Hg]')}]),
        vital(f'hr-{hm}', hm, loinc(('8867-4', 'Heart rate')),
              valueQuantity=qty(hr, 'beats/minute', '/min')),
        vital(f'rr-{hm}', hm, loinc(('9279-1', 'Respiratory rate')),
              valueQuantity=qty(rr, 'breaths/minute', '/min')),
        vital(f'spo2-{hm}', hm, loinc(
            ('2708-6', 'Oxygen saturation in Arterial blood'),
            ('59408-5', 'Oxygen saturation in Arterial blood by Pulse oximetry')),
            valueQuantity=qty(spo2, '%', '%'), component=[OXYGEN[hm]]),
        vital(f'pain-{hm}', hm, loinc(('72514-3', 'Pain severity - 0-10 verbal numeric rating [Score] - Reported')),
              profile='bumblebee-pain-score', valueQuantity=qty(pain, 'score', '{score}')),
    ]
    if temp:
        vitals.append(vital(f'temp-{hm}', hm, loinc(('8310-5', 'Body temperature')),
                            valueQuantity=qty(temp, 'C', 'Cel')))

# History: family and social, as the History page shows them. Neither the
# prototype nor the notes date the family history, so it has no date.
# Social history is the Dec 6 emergency note's "Social:" line (08:25).
def years(n):
    return {'value': n, 'unit': 'yr', 'system': UCUM, 'code': 'a'}


def relative(key, code, name, conditions, shown, **life):
    P(name, shown)
    return rec('FamilyMemberHistory', key, 'bumblebee-family-history',
               status='completed', patient=PT,
               relationship={'coding': [{
                   'system': 'http://terminology.hl7.org/CodeSystem/v3-RoleCode',
                   'code': code, 'display': name.lower()}], 'text': name},
               condition=conditions, **life)


family = [
    relative('mother', 'MTH', 'Mother', [{'code': {'text': 'Type 2 diabetes'}}],
             "['Mother','Type 2 diabetes','living, 70']",
             deceasedBoolean=False, ageAge=years(70)),
    relative('father', 'FTH', 'Father', [
        {'code': {'text': 'Hypertension'}},
        {'code': {'text': 'Myocardial infarction'}, 'onsetAge': years(58)}],
        "['Father','Hypertension; myocardial infarction at 58','died at 64']",
        deceasedAge=years(64)),
]


def social(key, item, code, display, text, coding=None):
    P(text, f"['{item}','{text}']")
    return rec('Observation', key, 'bumblebee-social-history', status='final',
               category=[{'coding': [{
                   'system': 'http://terminology.hl7.org/CodeSystem/observation-category',
                   'code': 'social-history'}]}],
               code=loinc((code, display)), subject=PT,
               effectiveDateTime=at(6, P('08:25', '"t": "08:25"')),
               valueCodeableConcept={**({'coding': [coding]} if coding else {}), 'text': text})


# Sexual history was not asked: no record (the prototype's null).
P('', "['Sexual history',null]")
socials = [
    social('tobacco', 'Tobacco', '72166-2', 'Tobacco smoking status',
           'Former smoker, quit 2016, about 10 pack-years',
           {'system': LOINC, 'code': 'LA15920-4', 'display': 'Former smoker'}),
    social('alcohol', 'Alcohol', '11331-6', 'History of Alcohol use', '2–3 beers on weekends'),
    social('drugs', 'Other drugs', '11343-1', 'History of Other nonmedical drug use', 'None'),
    social('occupation', 'Occupation', '11341-5', 'History of Occupation', 'Roofer'),
]

# Medicines: the prototype's MEDS, field for field (each row is checked
# against it as written). n medicine and form, d dose, r route, f how
# often, why, st status, from home or here, start the first dose here,
# at its time, by who ordered, on when ordered, last when last given;
# for the held one, note why, resume what next, heldAt when held.
MEDS = [
    {'n': 'paracetamol – tablet', 'd': '1 g', 'r': 'oral', 'f': 'every 6 hours', 'why': 'rib fracture pain', 'st': 'active', 'from': 'here', 'start': 'Dec 6', 'at': 'Dec 6 12:00', 'by': 'Dr. B. Osei', 'on': 'Dec 6 11:00', 'last': 'Dec 8 12:00'},
    {'n': 'paracetamol – injection', 'd': '1 g', 'r': 'intravenous', 'f': 'every 6 hours when required', 'why': 'fever', 'st': 'active', 'from': 'here', 'start': 'Dec 7', 'at': 'Dec 7 23:10', 'by': 'Dr. K. Boateng', 'on': 'Dec 7 23:10', 'last': ''},
    {'n': 'morphine – injection', 'd': '2.5 mg', 'r': 'intravenous', 'f': 'every 2 hours when required', 'why': 'rib fracture pain', 'st': 'active', 'from': 'here', 'start': 'Dec 6', 'at': 'Dec 6 11:00', 'by': 'Dr. B. Osei', 'on': 'Dec 6 11:00', 'last': 'Dec 8 08:35'},
    {'n': 'enoxaparin – injection', 'd': '40 mg', 'r': 'subcutaneous', 'f': 'once a day', 'why': 'clot prevention', 'st': 'active', 'from': 'here', 'start': 'Dec 7', 'at': 'Dec 7 09:00', 'by': 'Dr. B. Osei', 'on': 'Dec 7 08:15', 'last': 'Dec 8 09:00'},
    {'n': 'amlodipine – tablet', 'd': '5 mg', 'r': 'oral', 'f': 'once a day', 'why': 'hypertension', 'st': 'active', 'from': 'home', 'start': 'Dec 7', 'at': 'Dec 7 09:00', 'by': 'Dr. B. Osei', 'on': 'Dec 7 08:15', 'last': 'Dec 8 09:00'},
    {'n': 'senna – tablet', 'd': '15 mg', 'r': 'oral', 'f': 'at night', 'why': 'constipation on morphine', 'st': 'active', 'from': 'here', 'start': 'Dec 8', 'at': 'Dec 8 22:00', 'by': 'Dr. B. Osei', 'on': 'Dec 8 07:40', 'last': ''},
    {'n': 'ibuprofen – tablet', 'd': '400 mg', 'r': 'oral', 'f': 'when required', 'why': 'back pain', 'st': 'held', 'note': 'on enoxaparin', 'resume': 'restart when enoxaparin stops', 'heldAt': 'Dec 7 08:15', 'by': 'Dr. B. Osei', 'on': 'Dec 7 08:15', 'from': 'home', 'start': '', 'last': ''},
]
for m in MEDS:
    P(m['n'], '{' + ','.join(f"{k}:'{v}'" for k, v in m.items()) + '}')

SCT_ROUTE = {'oral': ('26643006', 'Oral route'), 'intravenous': ('47625008', 'Intravenous route'),
             'subcutaneous': ('34206005', 'Subcutaneous route')}
GTS = 'http://terminology.hl7.org/CodeSystem/v3-GTSAbbreviation'
# How often, as R4 Timing (repeat) with the words kept as the code's text.
# Q6H, Q2H, QD: v3 GTSAbbreviation; at night: event timing HS (before sleep).
TIMING = {
    'every 6 hours': ({'coding': [{'system': GTS, 'code': 'Q6H'}]}, {'frequency': 1, 'period': 6, 'periodUnit': 'h'}),
    'every 2 hours': ({'coding': [{'system': GTS, 'code': 'Q2H', 'display': 'every 2 hours'}]}, {'frequency': 1, 'period': 2, 'periodUnit': 'h'}),
    'once a day': ({'coding': [{'system': GTS, 'code': 'QD'}]}, {'frequency': 1, 'period': 1, 'periodUnit': 'd'}),
    'at night': ({}, {'when': ['HS']}),
}
WHEN_REQUIRED = ' when required'


def when(text):
    """'Dec 6 12:00' as a dateTime on that day."""
    _, day, hm = text.split()
    return at(int(day), hm)


def dosage(m, first=None):
    often = m['f'].removesuffix(WHEN_REQUIRED).removesuffix('when required').strip()
    value, unit = m['d'].split()
    route, route_name = SCT_ROUTE[m['r']]
    d = {'route': {'coding': [{'system': SCT, 'code': route, 'display': route_name}], 'text': m['r']},
         'doseAndRate': [{'doseQuantity': {'value': float(value) if '.' in value else int(value),
                                           'unit': unit, 'system': UCUM, 'code': unit}}]}
    if often:
        code, repeat = TIMING[often]
        if first:
            repeat = {'boundsPeriod': {'start': first}, **repeat}
        d['timing'] = {'repeat': repeat, 'code': {**code, 'text': often}}
    elif first:
        d['timing'] = {'repeat': {'boundsPeriod': {'start': first}}}
    if m['f'].endswith('when required'):
        d['asNeededBoolean'] = True
    return d


MED_CODE = {'system': 'http://terminology.hl7.org/CodeSystem/medicationrequest-category',
            'code': 'inpatient'}
medicines = []
for m in MEDS:
    key = 'med-' + m['n'].split(' ')[0] + ('-iv' if 'injection' in m['n'] and 'paracetamol' in m['n'] else '')
    home = None
    if m['from'] == 'home':
        # The Dec 6 emergency note: "Medicines: amlodipine 5 mg daily.
        # Ibuprofen 400 mg as needed for back pain." (08:25)
        home = rec('MedicationStatement', key + '-home', 'bumblebee-medication-taken',
                   status='active', medicationCodeableConcept={'text': m['n']}, subject=PT,
                   context=ENC, dateAsserted=at(6, '08:25'), informationSource=PT,
                   reasonCode=[{'text': m['why']}], dosage=[dosage(m)])
        medicines.append(home)
    order = rec('MedicationRequest', key, 'bumblebee-medication-order',
                status={'active': 'active', 'held': 'on-hold'}[m['st']], intent='order',
                category=[{'coding': [MED_CODE]}],
                medicationCodeableConcept={'text': m['n']}, subject=PT, encounter=ENC,
                authoredOn=when(m['on']), requester={'display': m['by']},
                reasonCode=[{'text': m['why']}],
                dosageInstruction=[dosage(m, when(m['at']) if m['st'] == 'active' else None)])
    assert (m['start'] == '') == (m['st'] != 'active') and (not m['start'] or m['at'].startswith(m['start'])), m
    if home:
        order['supportingInformation'] = [ref('MedicationStatement', key + '-home')]
    if m['st'] == 'held':
        assert m['heldAt'] == m['on'], m
        order['statusReason'] = {'coding': [{
            'system': 'http://terminology.hl7.org/CodeSystem/medicationrequest-status-reason',
            'code': 'sddi', 'display': 'Drug interacts with another drug'}], 'text': m['note']}
        order['note'] = [{'text': m['resume']}]
        # When it was held: R5 MedicationRequest.statusChanged, in R4 by its
        # cross-version extension (hl7.fhir.uv.xver-r5.r4 0.1.0).
        order['extension'].insert(0, {
            'url': 'http://hl7.org/fhir/5.0/StructureDefinition/extension-MedicationRequest.statusChanged',
            'valueDateTime': when(m['heldAt'])})
    medicines.append(order)
    if m['last']:
        d = dosage(m)
        medicines.append(rec(
            'MedicationAdministration', key + '-last', 'bumblebee-medication-given',
            status='completed', medicationCodeableConcept={'text': m['n']}, subject=PT,
            context=ENC, effectiveDateTime=when(m['last']), request=ref('MedicationRequest', key),
            dosage={'route': d['route'], 'dose': d['doseAndRate'][0]['doseQuantity']}))

# Social needs (the prototype's SN): one AHC screening answer per question
# asked, as US Core 6.1.0's screening examples; the transportation need in
# its own words as a health concern pointing at its answer. The prototype
# gives a day only, so the date is a day. Its "Has a steady place to live"
# is answer LA31993-1, kept in the tool's words; the tool's second living
# question (problems with the place) is answered None of the above, as
# "No need" needs both answered. Food, utilities and safety were not
# asked: no record.
SDOH = {'coding': [{'system': 'http://hl7.org/fhir/us/core/CodeSystem/us-core-category',
                    'code': 'sdoh', 'display': 'SDOH'}]}
P('', "['food','Food',null,'','']")
P('', "['utilities','Utilities',null,'','']")
P('', "['safety','Safety',null,'','']")


def answer(key, question, name, value, day, shown):
    P(value[1], shown)
    return rec('Observation', key, 'bumblebee-screening-answer', status='final',
               category=[SDOH, {'coding': [{
                   'system': 'http://terminology.hl7.org/CodeSystem/observation-category',
                   'code': 'survey', 'display': 'Survey'}]}],
               code=loinc((question, name)), subject=PT,
               effectiveDateTime=f'2026-12-{day:02d}', performer=[PT],
               valueCodeableConcept={'coding': [{'system': LOINC, 'code': value[0], 'display': value[2]}],
                                     'text': value[2]})


needs = [
    answer('sn-living', '71802-3', 'Housing status',
           ('LA31993-1', 'Has a steady place to live', 'I have a steady place to live'), 6,
           "['living','Living situation','no','Has a steady place to live','Dec 6']"),
    answer('sn-living-place', '96778-6', 'Problems with place where you live',
           ('LA9-3', 'no', 'None of the above'), 6,
           "['living','Living situation','no','Has a steady place to live','Dec 6']"),
    answer('sn-transport', '93030-5',
           'Has lack of transportation kept you from medical appointments, meetings, work, or from getting things needed for daily living',
           ('LA33-6', 'need', 'Yes'), 7,
           "['transport','Transportation','need','No way home from the hospital; lives 2 hours away','Dec 7']"),
    rec('Condition', 'sn-transport-need', 'bumblebee-social-need',
        clinicalStatus=status('active'),
        verificationStatus={'coding': [{'system': 'http://terminology.hl7.org/CodeSystem/condition-ver-status',
                                        'code': 'confirmed'}]},
        category=[{'coding': [{'system': 'http://hl7.org/fhir/us/core/CodeSystem/condition-category',
                               'code': 'health-concern', 'display': 'Health Concern'}]}, SDOH],
        code={'coding': [{'system': SCT, 'code': '713458007',
                          'display': 'Lack of access to transportation'}],
              'text': P('No way home from the hospital; lives 2 hours away')},
        subject=PT, recordedDate='2026-12-07',
        evidence=[{'detail': [ref('Observation', 'sn-transport')]}]),
]

RECORDS = [patient, stay, *conditions, *allergies, *vitals, *family, *socials, *needs, *medicines]


def vitals_table(html):
    """The prototype's vitals table as rows of cell text."""
    table = re.search(r'<table class="vit">(.*?)</table>', html, re.S).group(1)
    return [[re.sub(r'<[^>]+>', '', c).strip() for c in re.findall(r'<t[hd][^>]*>(.*?)</t[hd]>', row)]
            for row in re.findall(r'<tr>(.*?)</tr>', table, re.S)]


# Procedures & surgeries (visit-v36): the prototype's PROCS, each row
# checked whole. SNOMED codes and their synonyms read on tx.fhir.org
# 2026-12-09 ($lookup, edition 20260701): the chest tube's note says
# "Connected to underwater seal", and 31198006 has the synonym "Insertion
# of UWSD (underwater seal drain)"; the wrist operation names no bone, so
# the general 133863002 with the words as text.
PROCS = [
    {'t': 'Dec 6, 10:15', 'p': 'Chest tube, left', 'w': 'Emergency department · Dr. A. Mensah', 'note': 'Procedure note', 'nid': 'n3', 'stay': True},
    {'t': 'Dec 6, 08:40', 'p': 'Needle decompression, left chest', 'w': 'Emergency department · Dr. A. Mensah', 'note': 'Procedure note', 'nid': 'n2', 'stay': True},
    {'t': '2015', 'p': 'Open reduction and internal fixation, left wrist', 'w': 'Regional hospital', 'stay': False},
]
PROC_CODES = {
    'Chest tube, left': ('31198006', 'Tube thoracostomy with water seal'),
    'Needle decompression, left chest': ('1290622004', 'Needle chest decompression'),
    'Open reduction and internal fixation, left wrist': ('133863002', 'Open reduction with internal fixation'),
}


def js(v):
    return ('true' if v else 'false') if isinstance(v, bool) else f"'{v}'"


for x in PROCS:
    P(x['p'], '{' + ','.join(f'{k}:{js(v)}' for k, v in x.items()) + '}')
    where, _, who = x['w'].partition(' · ')
    code = {'text': x['p']}
    if x['p'] in PROC_CODES:
        c, name = PROC_CODES[x['p']]
        code['coding'] = [{'system': SCT, 'code': c, 'display': name}]
    if x['stay']:
        day, hm = x['t'].removeprefix('Dec ').split(', ')
        performed = at(int(day), hm)
    else:
        performed = x['t']  # a year: a valid dateTime
    body = dict(status='completed', code=code, subject=PT, performedDateTime=performed,
                location={'display': where})
    if x['stay']:
        body['encounter'] = ENC
    if who:
        body['performer'] = [{'actor': {'display': who}}]
    if 'nid' in x:
        body['report'] = [ref('DocumentReference', 'note-' + x['nid'])]
    RECORDS.append(rec('Procedure', 'proc-' + x['p'], 'bumblebee-procedure', **body))


# Orders (visit-v43, visit-v44): the prototype's CARE, REFS and PENDING,
# each row checked whole. Modelled as in bumblebee's orders.fsh: a
# ServiceRequest per order, grouped by category; where it has got to, a
# Task; the diet a NutritionOrder. Codes looked up on tx.fhir.org
# 2026-12-10; care orders have the team's words only.
CARE = [
    {'o': 'Clamp the left chest tube', 'from': 'Dec 8 10:00', 'd': 'at 10:00; unclamp and call the doctor if short of breath or SpO2 below 92%', 'st': 'Clamped at 10:00', 'on': 'Dec 8 07:40', 'by': 'Dr. B. Osei', 'cur': True},
    {'o': 'Oxygen by nasal cannula', 'd': 'wean to room air, keep SpO2 94% or above', 'st': 'Active', 'on': 'Dec 8 07:40', 'by': 'Dr. B. Osei', 'cur': True},
    {'o': 'Observations', 'd': 'every 4 hours: HR, BP, RR, SpO2, temperature, pain', 'st': 'Active', 'on': 'Dec 7 08:15', 'by': 'Dr. B. Osei', 'cur': True},
    {'o': 'Chest tube on water seal', 'from': 'Dec 7 14:00', 'd': 'check every 4 hours for swing and bubbling; record drainage', 'st': 'Active', 'on': 'Dec 7 08:15', 'by': 'Dr. B. Osei', 'cur': True},
    {'o': 'Incentive spirometer', 'd': '10 times an hour while awake', 'st': 'Active', 'on': 'Dec 6 11:00', 'by': 'Dr. B. Osei', 'cur': True},
    {'o': 'Diet', 'd': 'normal diet', 'st': 'Active', 'on': 'Dec 6 11:00', 'by': 'Dr. B. Osei', 'cur': True},
    {'o': 'Activity', 'd': 'walk with help; no lifting', 'st': 'Active', 'on': 'Dec 7 08:15', 'by': 'Dr. B. Osei', 'cur': True},
    {'o': 'Chest tube to suction', 'd': '−20 cm water', 'st': 'Stopped Dec 7 14:00', 'on': 'Dec 6 10:15', 'by': 'Dr. A. Mensah', 'cur': False},
    {'o': 'Observations', 'd': 'every hour for 4 hours, then every 2 hours', 'st': 'Replaced Dec 7 08:15', 'on': 'Dec 6 11:00', 'by': 'Dr. B. Osei', 'cur': False},
]
REFS = [
    {'o': 'Physiotherapy', 'd': 'chest physiotherapy and mobilising after rib fractures', 'st': 'Requested · to see today', 'on': 'Dec 8 07:40', 'by': 'Dr. B. Osei', 'cur': True},
    {'o': 'Social work', 'd': 'no way home on discharge; lives 2 hours away', 'st': 'Requested', 'on': 'Dec 7 09:00', 'by': 'Dr. B. Osei', 'cur': True},
]
PENDING = [
    {'t': '12-08 14:00', 'p': 'Chest X-ray, portable, after clamping the chest tube', 's': 'Ordered · due 14:00', 'by': 'Dr. B. Osei', 'on': 'Dec 8 07:40'},
    {'t': '12-06 09:05', 'p': 'Urinalysis', 's': 'Collected · in lab'},
    {'t': '12-08 16:00', 'p': 'CBC', 's': 'Ordered · due 16:00'},
    {'t': '12-06 08:25', 'p': 'ECG, 12-lead', 's': 'Cardiology read pending'},
]
for x in CARE + REFS:
    P(x['o'], '{' + ','.join(f'{k}:{js(v)}' for k, v in x.items()) + '}')
for x in PENDING:
    P(x['p'], '{' + ','.join(f'{k}:{js(v)}' for k, v in x.items()) + '}')

CATEGORY = {
    'care': ('9632001', 'Nursing procedure'),
    'lab': ('108252007', 'Laboratory procedure'),
    'imaging': ('363679005', 'Imaging'),
    'evaluation': ('386053000', 'Evaluation procedure'),
    'referral': ('3457005', 'Patient referral'),
}
TEST = {
    'Chest X-ray, portable, after clamping the chest tube': ('imaging', LOINC, '30746-2', 'Portable XR Chest Views'),
    'Urinalysis': ('lab', LOINC, '24356-8', 'Urinalysis complete panel - Urine'),
    'CBC': ('lab', LOINC, '58410-2', 'CBC panel - Blood by Automated count'),
    'ECG, 12-lead': ('evaluation', SCT, '268400002', '12 lead ECG'),
}


def category(kind):
    code, name = CATEGORY[kind]
    return [{'coding': [{'system': SCT, 'code': code, 'display': name}]}]


def order(key, kind, x, code, **more):
    body = dict(status='active', intent='order', category=category(kind), code=code,
                subject=PT, encounter=ENC)
    if x.get('d'):
        body['orderDetail'] = [{'text': x['d']}]
    if x.get('on'):
        body['authoredOn'] = when(x['on'])
    if x.get('by'):
        body['requester'] = {'display': x['by']}
    body.update(more)
    return rec('ServiceRequest', key, 'bumblebee-order', **body)


def progress(key, request, status, words, done=None):
    body = dict(status=status, intent='order', businessStatus={'text': words},
                basedOn=[ref('ServiceRequest', request)], focus=ref('ServiceRequest', request),
                **{'for': PT}, encounter=ENC)
    if done:
        body['executionPeriod'] = {'start': done}
    return rec('Task', key, 'bumblebee-order-progress', **body)


for i, x in enumerate(CARE):
    key = f"order-care-{i}"
    if x['o'] == 'Diet':
        RECORDS.append(rec('NutritionOrder', key, 'bumblebee-diet-order', status='active',
                           intent='order', patient=PT, encounter=ENC, dateTime=when(x['on']),
                           orderer={'display': x['by']}, oralDiet={'type': [{'text': x['d']}]}))
        continue
    more = {}
    if x.get('from'):
        more['occurrenceDateTime'] = when(x['from'])
    if x['st'].startswith('Stopped '):
        more = {'status': 'revoked', 'occurrencePeriod': {
            'start': when(x['on']), 'end': when(x['st'].removeprefix('Stopped '))}}
    elif x['st'].startswith('Replaced '):
        more = {'status': 'revoked'}
        # The current order of the same name, written at that time.
        new = next(i2 for i2, y in enumerate(CARE)
                   if y['o'] == x['o'] and y['cur'] and y['on'] == x['st'].removeprefix('Replaced '))
        replaced_by = f'order-care-{new}'
    else:
        assert x['st'] in ('Active', 'Clamped at 10:00'), x
    r = order(key, 'care', x, {'text': x['o']}, **more)
    RECORDS.append(r)
    if x['st'].startswith('Replaced '):
        r_new = next(y for y in RECORDS if y['id'] == rid(replaced_by))
        r_new['replaces'] = [ref('ServiceRequest', key)]
    if x['st'] == 'Clamped at 10:00':
        RECORDS.append(progress(key + '-progress', key, 'in-progress', x['st'], when(x['from'])))

for i, x in enumerate(REFS):
    key = f'order-referral-{i}'
    RECORDS.append(order(key, 'referral', x, {'text': x['o']}))
    status, _, words = x['st'].partition(' · ')
    assert status == 'Requested', x
    if words:
        # Not yet acted on: the request stands, with when it is wanted.
        RECORDS.append(progress(key + '-progress', key, 'requested', words))

for i, x in enumerate(PENDING):
    key = f'order-test-{i}'
    kind, system, code, name = TEST[x['p']]
    month, rest = x['t'].split('-')
    day, hm = rest.split()
    assert month == '12', x
    t = at(int(day), hm)
    status, _, words = x['s'].partition(' · ')
    if status == 'Ordered':
        RECORDS.append(order(key, kind, x, {'coding': [{'system': system, 'code': code, 'display': name}], 'text': x['p']},
                             occurrenceDateTime=t))
        assert words == 'due ' + hm, x
        continue
    RECORDS.append(order(key, kind, x, {'coding': [{'system': system, 'code': code, 'display': name}], 'text': x['p']}))
    # Taken and in the lab: under way; recorded and waiting for its reading:
    # the act is done.
    done = 'in-progress' if status == 'Collected' else 'completed'
    RECORDS.append(progress(key + '-progress', key, done, x['s'].replace(' · ', ' — '), t))


# Notes: taken whole from the prototype's NOTES (type, author, day, time,
# text), so they are its words exactly. Type codes: LOINC document
# ontology, displays as tx.fhir.org $lookup gives them (LOINC 2.83,
# 2026-12-09); progress and procedure
# notes are in US Core 3.1.0's clinical note types.
NOTE_TYPES = {
    'Emergency history and examination': ('78307-6', 'Emergency Department History and Physical Note'),
    'Procedure note': ('28570-0', 'Procedure Note'),
    'Nursing admission note': ('34744-3', 'Nurse Admission Evaluation Note'),
    'Nursing note': ('34746-8', 'Nurse Note'),
    'Progress note': ('11506-3', 'Progress Note'),
}


def notes(html):
    found = json.loads(re.search(r'^const NOTES=(\[.*\]);$', html, re.M).group(1))
    out = []
    for n in found:
        code, name = NOTE_TYPES[n['ty']]
        author, role = n['au'].split(', ', 1)
        out.append(rec(
            'DocumentReference', 'note-' + n['id'], 'bumblebee-note',
            status='current', docStatus='final',
            type={'coding': [{'system': LOINC, 'code': code, 'display': name}], 'text': n['ty']},
            category=[{'coding': [{
                'system': 'http://hl7.org/fhir/us/core/CodeSystem/us-core-documentreference-category',
                'code': 'clinical-note', 'display': 'Clinical Note'}]}],
            subject=PT, date=when(f"{n['d']} {n['t']}"),
            author=[{'display': f'{author}, {role}'}],
            content=[{'attachment': {
                'contentType': 'text/plain; charset=utf-8',
                'data': base64.b64encode(n['tx'].encode('utf-8')).decode('ascii')}}],
            context={'encounter': [ENC]}))
    return out


def main(prototype):
    html = open(prototype, encoding='utf-8').read()
    RECORDS.extend(notes(html))
    missing = [t for t in SHOWN if t not in html]
    if missing:
        sys.exit(f'not in {prototype}: {missing}')
    ours = [[''] + [v[0] for v in VITALS],
            ['BP'] + [v[1] for v in VITALS], ['HR'] + [v[2] for v in VITALS],
            ['RR'] + [v[3] for v in VITALS], ['SpO₂'] + [' '.join(v[4]) for v in VITALS],
            ['Temp'] + [v[5] or '' for v in VITALS], ['Pain'] + [v[6] for v in VITALS]]
    if vitals_table(html) != ours:
        sys.exit(f'vitals differ from {prototype}: {vitals_table(html)}')
    bundle = {'resourceType': 'Bundle', 'type': 'collection',
              'entry': [{'fullUrl': f"{BASE}{r['resourceType']}/{r['id']}", 'resource': r}
                        for r in RECORDS]}
    with open('assets/demo_patient.json', 'w', encoding='utf-8') as fh:
        json.dump(bundle, fh, ensure_ascii=False, indent=1)
        fh.write('\n')
    print(f'{len(RECORDS)} records; {len(SHOWN)} texts and the vitals table match the prototype',
          flush=True)


if __name__ == '__main__':
    main(sys.argv[1])
