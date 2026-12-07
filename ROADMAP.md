# Scarab roadmap

**Approved by Grey on 2026-11-25: "Seems reasonable for now."** It was
revised that day with OpenEvidence's ruling (PROCESS-EVIDENCE.md section
10). Later stages will change as we learn. How it was built is in PROCESS-EVIDENCE.md section 9. How each piece of
work is gated is in REBUILD-PLAN.md; this file says *what* gets built and in
what order, not how.

## 1. Vision

An electronic health record a clinician can use for a real visit, on a
phone, tablet or laptop, with or without a network. Scarab is the app.
Bumblebee is scarab set up for disaster relief: offline, phone to phone,
with a restricted store for survivors of sexual and gender-based violence
(Grey, 2026-10-30). The first users are the disaster-relief partner team,
on a tablet, with remote consults.

## 2. How we work

- One screen at a time. For each: a deep dive (design, interface,
  interaction, background, data, workflows, security, and whatever else
  the screen needs), then build it, Grey walks through it, change it until
  it is right, then the next screen (Grey, 2026-11-24).
- The prototype is built in scarab, to the standard of real code, and
  improved in place. A throwaway sketch only when it answers a question
  faster than code can, labelled as one (Grey, 2026-11-24).
- Newest research first; say when only old work exists (Grey, 2026-11-24).
- Every screen passes the six gates in REBUILD-PLAN.md section 2.

## 3. Stages

Each stage has one goal and one measure. Later stages are less certain and
will change.

| Stage | Goal | Screens, in order | Measured by |
|---|---|---|---|
| 1 | A clinician signs in, finds a patient, or registers a new one, safely | sign-in (with password reset, recovery, lock-out, emergency access); search; register (search forced before create, probable-match warning, photograph, a wristband or card identifier, identifiers that cannot collide between offline devices); triage and acuity; a patient banner with two identifiers and the photograph on every screen | Grey, then John, do each task on a tablet with the network off, without help. Errors counted and each traced to its cause |
| 2 | One whole visit, start to finish: the first version people use | allergies (coded substance, reaction, certainty, source; "none known" kept apart from "not asked"); current medications; weight; vital signs (typed by hand); questionnaires; physical exam; assessment and plan, including drugs given or dispensed; consult packet sent to a remote clinician; backup or export of the device store; the WHO Emergency Medical Team daily report, built from the record | The same, for a full simulated visit; time and errors set against the paper baseline once REBUILD-PLAN Step 2 has measured it (unmeasured now) |
| 3 | Orders, results, medicines given, and two devices that agree | drug orders, lab orders, results, medication given, sync between devices, duplicate-patient merge and unmerge. Until sync ships, one device per site | Two devices offline, then reconnected: no record lost; where both changed the same clinical record, the later save is kept whole and both versions stay in its history; only Patient, Practitioner, Organization and Location merge field by field (Grey 2026-11-19: nobody settles a clash by hand; 2026-12-07: whole records, per OpenEvidence) |
| 4 | Later: wanted, not scheduled | ward and inpatient work, immunisations schedule, patient access, population health | set when it is scheduled |

Stage 2 is the first version in users' hands. Each stage must close a
whole workflow, so nothing is left half on paper, and a stage ships when
it passes its measure, not on a date (OpenEvidence 2026-11-25). The US
Digital Services Playbook's three months would put Stage 2 at about
2027-02-25; that is a target, not a gate, and is unmeasured. The hazard
log opens before Stage 1, because identity hazards start at search and
registration. Whatever stays on paper during Stage 2 (orders, for
instance) carries the same patient identifier as the record.

## 4. What is in scope: a functional profile

The HL7 EHR System Functional Model (ISO/HL7 10781, release 2.1.1) lists
349 functions an EHR system can have. Each is given a stage in
`tool/ehrsfm/profile.tsv`, built by `tool/ehrsfm/profile.py`, with a reason
on every row:

| Stage | Functions |
|---|---|
| 1 | 48 |
| 2 | 56 |
| 3 | 83 |
| 4 | 140 |
| proposed not scarab's | 22 |

Corrected 2026-11-29 after reading each function's own text: three
functions had been staged for the wrong reason. TI.1.10 is service-level
agreements (working offline is RI.1.1.1, criterion 05); CPS.9.6 is views set
by user preference (patient search is CPS.1.1, the banner CPS.1.2); CPS.3.12
is medical spelling and text shortcuts (record completeness is RI.1.4). All
three moved to stage 4. Nothing we planned to build moved; only the labels.

Scarab is meant to cover what the disaster-relief partner, OpenMRS and Bahmni need (Grey,
2026-11-29). So each function also says which of six others have it:
the partner's 2022 request, OpenMRS 3, Bahmni, Bahmni's Flutter prototype, the
ICRC OpenMRS Android app and the OpenMRS Android client. The evidence, one
row per feature with its source, is `tool/ehrsfm/systems.tsv`. A blank
means the sources read do not list it, not that the system lacks it.
It is read one screen at a time: each screen's deep dive looks up what
these systems do on that screen. It is not a list to decide all at once
(Grey, 2026-11-29: "per screen, build per screen, plan per screen").

## 5. What we are not doing

Proposed, for Grey to confirm:
- insurance, claims, eligibility, billing codes, cost (the model's AS.9,
  AS.8.2, AS.8.3, AS.7.3, CPS.2.6, CPS.2.7);
- legal hold on records;
- bed assignment;
- organ and tissue donor management;
- research protocols;
- credentialing of clinicians (the deploying organisation does that);
- stock management (borrowed from another system, Grey 2026-10-30);
- legal hold is out, but entries are never silently changed: amendments
  and the audit trail stay (stage 2), which survivor care needs;
- tick boxes for the daily report inside the clinical screens: the report
  is derived from what the clinician records (bumblebee already does this;
  Grey: bumblebee is an EHR, not a report);
- connecting to the partner team's devices before their hardware is known
  (December 2026).

## 6. Risks (NASSS framework, Greenhalgh 2017)

Projects that are complex in several of these at once "rarely, if ever,
became mainstreamed". Each stage should keep the number of complex domains
low.

| Domain | Our risk now |
|---|---|
| The condition | Disaster care: anything can walk in. Cyclone Idai data: 56.5% of events fit no report box (bumblebee) |
| The technology | Offline sync between devices; an encrypted store on a phone; AI-written code |
| The value | Unproven until Stage 2 is used |
| The adopters | Two reviewers in round 1; no outside users yet |
| The organisation | The partner team, hardware unknown until December 2026 |
| The wider context | Which country's device rules apply is unknown (REBUILD-PLAN section 0) |
| Change over time | Two people maintain it |

## 7. What a regulated plan needs, and where it lives

FDA's 2023 guidance on device software lists these. We keep each at a size
two people can maintain.

| Element | Where |
|---|---|
| Software description | this file, sections 1 and 3 |
| Risk management file | hazard log (REBUILD-PLAN Step 1; not yet opened) |
| Requirements, traced to risks and tests | per screen, signed by Grey, in its pull request |
| Architecture | CLAUDE.md, Architecture |
| Development and configuration plan | REBUILD-PLAN.md and this file |
| Testing | `test/`; each requirement has a test seen failing once |

## 8. What changes elsewhere because of this

- REBUILD-PLAN Step 5 and gate G3 say prototypes are made in the-tinkering.
  Grey's rule of 2026-11-24 puts them in scarab. Section 0 of REBUILD-PLAN
  now records that.
- Sign-in is stage 1, screen 1, ahead of the 2026-10-30 order that started
  with register (Grey, 2026-11-24: "the login screen ... then ... search").
