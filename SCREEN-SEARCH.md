# Screen 2: find a patient (deep dive)

Roadmap stage 1, screen 2. Started 2026-11-29; brought up to date
2026-12-18. Every line names its source; "unknown" means unknown.

**Status 2026-12-18.** The screen is built. Grey accepted Tinkering
`prototypes/patients-v15.html` on 2026-12-13 ("Yeah, that's probably ok"),
and `lib/features/patient_list_hub/` builds it. Sections 1–3 are the
evidence the design rests on and stay as written on 2026-11-29. Section 4
is what main (35f5f7e) does today against each need; section 6 is what is
still open.

## 1. What this screen has to do

1. Open here after sign-in: the patients you saw last are listed before
   you type anything (Grey 2026-11-22: "patients first"; ICRC, OpenMRS 3,
   OpenMRS Android and Bahmni Connect all do this, section 3).
2. Find someone already seen on this device from a few letters of a name,
   an also-known-as name, a caregiver's name, or a number.
3. Narrow by where they live, birth date (any part) or age range, sex,
   phone; every field filled must match (patients-v1).
4. Tell two similar people apart before opening the wrong one.
5. Not found: "Register a new patient", carrying what was typed into the
   form. Registration is never offered before a search (SAFER 2.1; ROADMAP
   stage 1: "search forced before create").
6. Seen before, but on another device: until sync (stage 3) the record is
   not here. Say so on the screen ("only patients on this device"), so a
   duplicate is made knowingly. See decision 2.
7. Patients who have died are shown as such (SAFER 2.6).
8. Patient lists: open one, add and take off (patients-v1). Lists are part
   of this screen in patients-v1; who sees a list is unknown.

## 2. Evidence

**Guideline [read 2026-11-22, Tinkering DESIGN-LOG]:** ONC SAFER Patient
Identification guide (August 2024). Its update is now published:
Weatherford 2026, JAMIA Open 9(1):ooaf160, PMID 41502534, Table 1 read
2026-11-29 (PMC12772641). For this screen:
- Rec 1.6 (medium): users warned "when a patient search result returns
  multiple patients with the same or similar names".
- Rec 1.2 (strong): "patient names on adjacent lines of the EHR are
  displayed in a visually distinct manner".
- Rec 1.3 (strong): identifying information "clearly displayed on all
  portions of the EHR user interface".
- Rec 2.5 (strong): photographs collected at registration and "displayed
  in multiple places".
- Rec 2.2 (required): temporary unique IDs, merged later, when
  registration is unavailable.
- Rec 2.6 (medium): deceased clearly identified.
- The update deleted the 2016 rule limiting open records to one, after an
  RCT found no difference (Adelman 2019, JAMA, PMID 31087021: 90.7 vs 88.0
  wrong-patient sessions per 100,000).

**Photographs [abstracts read 2026-11-29]:** wrong-patient orders fell
when the photo was shown in the banner: adjusted OR 0.57 (95% CI
0.52–0.61), 2.56 million orders, Boston ED (Salmasian 2020, JAMA Netw Open,
PMID 33175173); aOR 0.60 (0.48–0.75) for retract-and-reorder, pediatric
inpatients, Atlanta (Rzewnicki 2024, JAMIA Open, PMID 38957593). Both
cohort studies, not trials. So the result row shows the photo when there is
one.

**Choosing from a result list:** Sopan 2014 (AMIA, PMID 25954415, full
text read 2026-11-29 through PMC4420010) catalogues 27 techniques. For
this screen: incremental filtering as you type; full name never cut off;
a mark on look-alike names; taller rows and space between rows; photo and
context to recall the patient; sort. The authors say "the new techniques
we propose have not been tested in clinical situations".

**Matching [read 2026-11-22, Tinkering DESIGN-LOG]:** ONC Patient
Identification and Matching Final Report (2014): name, birth date and sex
are the usual three; last name alone gave 98% false matches, 33% with
birth date added (RAND, p. 24). Month spelled out to avoid day-month swaps
(p. 14).

**Names outside English [abstracts read 2026-11-29]:** in the Western Cape
master index, 10–20% of records were duplicates, mostly from spelling;
first name and surname differed for the same person in about 22% of
duplicates, and "algorithms that have been developed and validated on
anglicised names ... might not work well for local names" (Mutemaringa
2023, IJPDS, PMID 37636832). Duplicates were more likely with unknown
demographics, Black race (OR 1.35) and Hispanic ethnicity (OR 1.48)
(Sahin 2025, Appl Clin Inform, PMID 39333060; 3 million patients, Houston).
Which matcher works for Kreyòl, French, Spanish and Arabic names: unknown;
not yet researched (section 6, item 1).

**Disaster setting [abstracts read 2026-11-29]:** visual identification and
personal effects have caused mistaken identity in major incidents;
children and incapacitated patients cannot confirm who they are (Osborn
2019, PMID 29956642). Haiti (Mirebalais) uses stickers for patient
identification in mass casualties (Rouhani 2022, PMID 33691825). NYU's
paper tracker does "post-triage identity reconciliation" (Maimone 2026,
PMID 42091884).

## 3. What the other systems do on this screen

From `tool/ehrsfm/systems.tsv` sources, read 2026-11-29:

| System | How you search | Before you type | Also |
|---|---|---|---|
| OpenMRS 3 | one box, "name or identifier number"; "Refine search": sex, day/month/year of birth, age, postcode, attributes | recently viewed patients | at least N letters; "Try to search again using the patient's unique ID number" |
| Bahmni | by ID, or by name with address and a configurable attribute | Connect: patients from the last 14 days | — |
| ICRC OpenMRS Android | one box: name, identifier or phone; sort by name or age | recent patients first | **"Identify later"**: a patient on the server but not on the tablet, offline, gets a note and is matched when connected, "Do not register them again" |
| OpenMRS Android client | patient name | last viewed patients | similar-patient warning at registration |
| Bahmni Flutter prototype | one box, "Name or Identifier" | patient lists | — |

## 4. What exists, and what is missing (main 35f5f7e, 2026-12-18)

Read from `lib/core/fhir/patient_facts.dart` (`searchPatients`,
`similarNames`), `lib/features/patient_list_hub/` and
`lib/core/security/chart_audit.dart`.

| Need | Source | Now |
|---|---|---|
| Patients listed before typing | five systems, section 3 | done differently: everyone on the phone is listed, in name order (patients-v15). No "recent" order. |
| Name, also-known-as, caregiver, where they live, number, phone in one box | patients-v1; ICRC adds phone | done: one box (`PatientFacts.match`). But a phone row shows no phone and no also-known-as (`RowLayout.rows`), so a hit on either shows nothing that matched until the row is opened; patients-v15's phone rows are the same. |
| Birth date (any part), age range, sex | ONC 2014 p. 6; Grey 2026-11-22 | **partly**: a 4-digit birth year only (`_matchWord`). No day or month, no age range, no sex. patients-v15 `matchWord` has the same gaps. |
| Every word typed must match | ONC 2014 p. 24 | done |
| Estimated ages found by birth year (±5 years, marked) | patients-v1 (5 is unmeasured) | **partly**: found (±5), and the age reads "about N years". Not marked as found only by an estimate: `SearchHit.estimated` is never read in lib/, where patients-v15 adds "(estimated)". The 5 is still unmeasured. |
| Similar names marked in results | SAFER 1.2, 1.6; Sopan | done: "Similar name" on the row |
| Photo in each row | SAFER 2.5; Salmasian 2020; Rzewnicki 2024 | **partly**: the row has the place, but `PatientPhoto.build` (patient_views.dart) draws only initials, with no image branch, and registration writes no `Patient.photo` (grep, 2026-12-18). Grey decided 2026-12-10 that Scarab takes and stores photos. |
| Full name never cut off; works at 200% text | Sopan; UI-EVIDENCE rule 9 | **unmeasured** in Scarab: no test sets 200% text on Patients. patients-v15's flow check ran at 390, 820 and 1440 px without 200% text; its table ran off the screen at 600–760 and 1120–1200 px (fixed in sync-v1). |
| "New patient" carrying what was typed | SAFER 2.1; patients-v1 | done |
| Deceased shown | SAFER 2.6 (medium) | **missing**, in patients-v15 too. `Patient.deceased[x]` is not read on this screen. |
| Names that sound alike or are spelled differently | Mutemaringa 2023 | **stand-in only**: after folding accents and doubled letters, two words match if equal or if they are the same once vowels, h and y after the first letter are dropped (`similarNames`, `_skel`). Not tested against Kreyòl, French, Spanish, Arabic or East African names. |
| Every search is recorded (who looked for whom) | ACCESS-ROLES "The log of who looked" | done: DICOM PS3.15 A.5.3.10 Query AuditEvent (`chart_audit.dart`) |
| Speed with a full phone | bumblebee day: ~1,000 visits | **unmeasured**: no test with 10,000 patients |

## 5. Hazards (for the hazard log)

| Hazard | Cause | Mitigation, design first |
|---|---|---|
| Wrong patient opened | look-alike names, rows too close, name cut off | photo, birth date with age, sex, place in each row; similar names marked; tall rows; full names |
| Duplicate record made | patient not found: spelling, other device, name changed | search before register; sounds-alike matching; "only on this device"; temporary ID and merge later (register screen, stage 3) |
| Patient not found when they are here | spelling variant; estimated age outside the range | also-known-as; sounds-alike; estimated ages marked |
| Record exposed to someone looking over a shoulder | results list on screen in a crowded clinic | unknown; ask |

## 6. Still open

Decided, and no longer open:
- Grey's react to the design: patients-v15 accepted 2026-12-13.
- A patient seen on another phone: the records sync (SYNC-PLAN, approved
  2026-12-06) brings them once both phones have reached the main server.
  Out of range, they are not on this phone until then.

Open, one at a time:
1. **Deceased.** SAFER 2.6 asks for it; neither the prototype nor the app
   shows it. Needs a design (row and patient page) before it is built.
2. **Name matcher.** The research owed for 2026-12-02 was not done. Today's
   rule is the stand-in above. Needed: a test set of real spelling variants
   in the languages served, and the matcher's misses and false matches on
   it.
3. **Speed** with 10,000 patients on the Pixel 7.
4. **Photos**: taking and storing them (Grey 2026-12-10), and drawing them in the row.
5. **Search by birth day or month, age range and sex** (section 1, need 3), and showing on a phone row what matched.
6. **Mark a patient found only by an estimated age**, as patients-v15 does.
7. **200% text** on Patients, tested in Scarab.
