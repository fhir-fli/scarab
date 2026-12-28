# Allergies (deep dive)

Roadmap stage 2, first screen ("allergies (coded substance, reaction,
certainty, source; 'none known' kept apart from 'not asked')"). Started
2026-12-28 for the Miami demo (Grey 2026-12-28: demo for Miami, through
Android internal testing and TestFlight). Every line names its source;
"unknown" means unknown.

**Status 2026-12-28.** Research done; no prototype yet. One open
decision (section 5).

## 1. What this screen has to do

1. Say which of NICE's three drug allergy states the patient is in, and
   a fourth the record itself can be in (section 2, NICE CG183 1.2.1,
   which is about drug allergy; food, latex and other allergies are
   recorded the same way here, by our choice):
   - allergies recorded (then list them);
   - none known;
   - unable to ascertain (reasons from bumblebee `bumblebee-allergy-asked`:
     unconscious, no shared language, no time; NICE gives none);
   - not yet recorded (nobody has answered).
   An empty list never reads as "none known" (bumblebee
   `bumblebee-allergy` description; OpenMRS keeps "Unknown" apart from
   "No known allergies", section 3).
2. For each drug allergy, at least: the drug, the reaction (signs and
   symptoms), how severe, and when it happened (NICE 1.2.2). Free text
   allowed for the substance ("a rash from an injection"): bumblebee
   `bumblebee-allergy` `code` short.
3. Who said so and how sure (verificationStatus, asserter; bumblebee
   profile MS; ROADMAP "certainty, source").
4. Add, change, mark no longer active, and mark entered in error. Never
   delete (the same rule as signed notes).
5. Stay visible to anyone prescribing (NICE 1.2.5), dispensing or giving
   a drug (NICE 1.2.6): the
   banner already carries the button (Tinkering visit-v47, accepted;
   `lib/features/chart/widgets/chart_banner.dart`).
6. Record that allergies were checked at this visit (NICE 1.2.6: "check
   ... and confirm it ... before prescribing, dispensing or
   administering"; bumblebee VISIT-WALKTHROUGH, step 5 item 6, lines 716-718: "asked again, nothing
   new" is a different fact from "asked once, last week").
7. Entering it is fast: hard limits 100 ms per tap or key, no frame over
   700 ms (Grey 2026-12-23/26).

## 2. Evidence

**Guideline.** NICE CG183, Drug allergy: diagnosis and management
(2014), Recommendations page read 2026-12-28
(https://www.nice.org.uk/guidance/cg183/chapter/Recommendations):
- 1.2.1 "Document people's drug allergy status in their medical records
  using 1 of the following: 'drug allergy' 'none known' 'unable to
  ascertain' (document it as soon as the information is available)."
- 1.2.2 "record all of the following at a minimum: the drug name the
  signs, symptoms and severity of the reaction ... the date when the
  reaction occurred."
- 1.2.3 a new reaction also records strength and formulation, the
  indication, date and time, doses or days before onset, route, and
  "which drugs or drug classes to avoid in future".
- 1.2.5 status "documented separately from adverse drug reactions and
  ... clearly visible to all healthcare professionals who are
  prescribing drugs."
- 1.2.6 check and confirm before prescribing, dispensing or giving.

**Specialty society.** AAAAI work group report on allergy EHR
documentation (Guyer 2022, J Allergy Clin Immunol Pract
10(11):2854-67, PMID 36151034) and AAAAI position statement renaming
the section "alerts" (White 2024, J Allergy Clin Immunol Pract
12(12):3237-41, PMID 39488769). Abstracts read 2026-12-28; full text is
not free (Europe PMC search 2026-12-28: no PMCID, not open access), so their field lists are unread.

**Studies.** PubMed search 2026-12-28 (allergy documentation or status
or "no known (drug) allergies", with EHR terms): 62 results, all titles
read except two with no title in the summary (42462068, 42780795). The
quoted phrase "no known drug allergies" matched nothing, so it added no
results. A probe for a known paper (Topaz 2016, PMID 26578227) was NOT in
the 62, so the search is incomplete. Abstracts read:
- Topaz 2016 (PMID 26578227): 611,192 drug allergy alerts, overrides
  rose from 83.3% to 87.6%; 50.9% of override reasons were "tolerated
  before". Inaccurate entries cost alerts their meaning.
- Wang 2020 (JAMIA, PMID 32417930): a reaction pick list ranked by
  allergen found the right reaction in the top 10 for 76.3% of entries;
  incomplete static pick lists led to free text and missing reactions.
- Kehoe 2026 (Australian Delphi, PMID 41459438): consensus definitions
  for 76 drug allergy terms.

**Standards.**
- FHIR R4B AllergyIntolerance (hl7.fhir.r4b.core 4.3.0, read from the
  package): `clinicalStatus` and `verificationStatus` are modifiers;
  ait-1 "clinicalStatus SHALL be present if verificationStatus is not
  entered-in-error"; `criticality` is "the worst it could be in the
  future" while `reaction.severity` is what happened; omit `type` when it
  is unclear whether it is allergy or intolerance.
- IPS 2.0.1 (hl7.fhir.uv.ips#2.0.1): `code` 1..1 with a preferred (not
  required) binding to a value set of four SNOMED parts: substances
  (descendants of 105590001), products (373873005), allergy conditions
  (420134006) and is-a 716186003 "No known allergy"; WHO ATC is a
  candidate extra binding. Its
  example AllergyIntolerance-eumfh-39-07-1 records none known as an
  AllergyIntolerance with code 716186003, active, confirmed. "No
  information" is a document-level `emptyReason` "unavailable" on the
  Allergies section (example Bundle-bundle-no-info-required-sections),
  not a stored record.
- IPS 1.1.0 had codes `no-allergy-info` and `no-known-allergies`
  (CodeSystem absent-unknown-uv-ips). 2.0.1 dropped that code system:
  none known became SNOMED 716186003, no information became the section
  `emptyReason`.
- Bumblebee (f2d57a3): `bumblebee-allergy` on AllergyIntolerance, and
  `bumblebee-allergy-asked` on Observation for "asked and none known ·
  asked and recorded separately · could not ask". The asked profile has
  no code and no value set bound yet.
- Scarab main today reads none known as an AllergyIntolerance carrying
  one of five SNOMED codes from US Core 3.1.0
  (`lib/features/chart/chart_data.dart`), and the banner says "No known
  allergies" or "No allergies recorded". It has no wording for "unable
  to ascertain".
- **Fault in main (mine to fix):** the five codes include 429625007 "No
  known food allergy", 428607008 "No known environmental allergy" and
  716184000 "No known latex allergy" (hl7.fhir.us.core#3.1.0
  ValueSet-us-core-allergy-substance.json). A patient with only "no known
  food allergy" recorded gets "No known allergies" in the banner,
  although nobody recorded their drug allergy status.

## 3. What other systems record

- OpenMRS core (`Allergies.java`, `Allergy.java`, `AllergenType.java`,
  fetched from the master branch 2026-12-28): a status per patient, "Unknown", "No known
  allergies" or "See list"; adding an allergy sets "See list", removing
  the last one sets "Unknown" (not "No known allergies"). Each allergy:
  allergen (DRUG, FOOD, ENVIRONMENT, OTHER), severity, reactions,
  comments, encounter.
- OpenMRS 3 (openmrs-esm-patient-chart main,
  `esm-patient-allergies-app/.../allergy-form.workspace.tsx`, read
  2026-12-28): allergen required (pick list, or "Other non-coded
  allergen" with a warning), at least one reaction required ("Other
  non-coded allergic reaction" allowed), "Severity of worst reaction"
  required (Mild, Moderate, Severe), comments. No "no known allergies"
  in the form (grep "no known": none). It deletes allergies
  (`delete-allergy.modal.tsx`, "Are you sure you want to delete this
  allergy?").
- OpenMRS Android client (openmrs-contrib-android-client master,
  `AllergyCreate.kt`, `fragment_allergy_info.xml`): allergen with
  category Drug, Food or Other; reactions; severity Mild, Moderate,
  Severe; comment.
- Bahmni wiki, "Capturing Patient allergies" (page 3493822659) and
  "Managing Allergies" (page 5462196225), read 2026-12-28 through the
  Confluence API: allergen by type (Medication, Food, Environmental,
  plus Other in the older page), reactions from a pick list, severity
  Mild, Moderate, Severe, optional notes; stored as FHIR
  AllergyIntolerance at patient level; editable from the dashboard
  without a new consultation; "Edit or remove an allergy" needs the
  "Edit Allergies" privilege. Neither page mentions "no known
  allergies" (searched: no known, NKA, unknown).
- Agreement across the four: substance (by type), reactions, one
  severity (Mild, Moderate, Severe), a note. None records when the
  reaction happened, which NICE 1.2.2 requires. Only OpenMRS core keeps
  "No known allergies" apart from "Unknown".
- The ICRC app is an OpenMRS app (ROADMAP section 4: "the ICRC OpenMRS
  Android app"). Bahmni's Flutter prototype and the partner's 2022
  request: not read for this screen; their sources are in
  `tool/ehrsfm/systems.tsv`.

## 4. What main does against each need

| Need | Main (c893be9) |
|---|---|
| 1 four states | three shown in the banner; "unable to ascertain" missing |
| 2 fields | banner popup shows substance, the first reaction only, its severity, and the date the entry was made (`recordedDate`), not when the reaction happened; no entry screen |
| 3 who and how sure | not shown |
| 4 add, change, retire | not built |
| 5 visible | banner button, red with a warning sign |
| 6 checked this visit | not built |
| 7 speed | not measured |
| Allergies page | "not built" (`ChartSection.allergies`) |

## 5. Where the status is stored (Grey decided 2026-12-28)

One FHIR `List` per patient holds the allergy status. It replaces
bumblebee's `bumblebee-allergy-asked` Observation.

Built like FHIR's published allergy list (`list-example-allergies.json`,
R4 examples): `status` current, `mode` working, `code` LOINC 52472-8
"Allergies and Adverse Drug Reactions", `subject` the patient.

| Element | Holds |
|---|---|
| `entry.item` | each AllergyIntolerance that is in force; for "none known", the one AllergyIntolerance coded SNOMED CT 716186003 |
| `emptyReason` | only when there are no entries (rule lst-1): `unavailable` = unable to ascertain, `notasked` = nobody has asked |
| `emptyReason.text` | the reason for "unable to ascertain" (unconscious, no shared language, no time) |
| `date` | last confirmed |
| `source` | who confirmed it |
| `encounter` | the visit where it was confirmed |

Confirming with nothing new writes a new version: new `date`, `source`
and `encounter`, same contents. Old versions are kept, and every
confirmation stays on record. This covers what the per-visit Observation
was for (VISIT-WALKTHROUGH step 5 item 6). NICE 1.2.6 asks for a check
before every prescription. The screen shows "Last confirmed 28 Dec, by
Dr X".

"None known" is the 716186003 record on the list, not `emptyReason`
`nilknown`. Bumblebee's alignment finding 3 (2026-12-12) showed that a
system reading allergy records the US Core and IPS way sees nothing
otherwise; IPS 2.0.1's example AllergyIntolerance-eumfh-39-07-1 is this
record. FHIR defines `nilknown` as "a positive statement by a clinical
user, and not a default position asserted by a computer system"
(list-empty-reason, hl7.terminology.r4 7.5.0). The same holds for the
716186003 record: Scarab never writes it on its own. When the last
allergy is retired, the list goes back to `notasked` until a person
confirms, as OpenMRS returns to Unknown.

Records from elsewhere: an AllergyIntolerance coded 716186003 (or
409137002) still reads as "none known". Food-only, environment-only or
latex-only "no known" codes no longer read as "no known allergies" (the
fault in main, section 4).
