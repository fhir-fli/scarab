# Scarab rebuild plan

Approved by Grey on 2026-11-21, with the amendments in section 0. The freeze
in section 4 holds until the first redesigned screen replaces the
scaffolding.

## 0. Grey's amendments for round 1 (2026-11-21)

- **Classification:** scarab "probably is a medical device, realistically
  ... Its goal is to be essentially an ehr." We treat it as one. Which
  regulations apply in which country is unknown and will be looked up
  before any clinical use.
- **Reviewers and testers:** for the first round, "its just going to be me,
  possibly me and john reviewing. So we just have to be ok with that, for
  now." Grey is the safety owner for round 1. This is below the guidance:
  5 to 8 users per round, an outside reviewer of the hazard log, a
  human-factors expert, and 15 users per group for validation. The gap goes
  into the hazard log and the safety case as a known limit. The fuller
  testing comes before any clinical use, not in round 1.
- **What designs are based on:**
  - what exists: the Tinkering prototypes, the design log, Grey's and John's
    feedback and design notes;
  - the evidence: UI-EVIDENCE.md and the Tinkering evidence library;
  - EHR designs that are actually good, which are rare. "almost all of
    epic is terrible and should not be a baseline."
- **Scope (Step 1) is already decided** (Grey, 2026-10-30):
  - scarab is the app, and bumblebee becomes its emergency deployment;
  - the shared core is register, search, vital signs, questionnaires,
    physical exam, assessment and plan, then drug and lab orders;
  - stock management is borrowed from another system, not built;
  - the first driver is the disaster-relief partner team (tablet, remote
    consult). Their hardware is unknown until December 2026, so vitals are
    entered by hand.

  The screen order follows that core: register, search, vitals,
  questionnaires, exam, assessment and plan, consult packet, orders.
- **How we work:** screen by screen. I build the prototype, Grey tests the
  workflow and gives feedback, and I change it until it is right.


## 1. What went wrong

All facts below were checked in git and the repos on 2026-11-21.

- **The screens:** 11 of the 15 screen files on main come from one scaffold
  Claude wrote on 2026-02-25 (commit 50aa733). They include the patient screen
  and its six tabs. Three more (the patient list hub and its dialog and sheet)
  come from 2026-03-16 (9cb50e9). The commit calls that hub "from Epic/OpenMRS
  research", which means vendor screens, not measurements.
- **The spec:** Claude wrote SPEC.md as well. It took the scaffold in as the
  "Existing Shell" without anyone reviewing it.
- **The tests:** they were written from that spec, so the screen tests prove
  only that the code matches a spec I wrote.
- **The citations:** SPEC.md cites 14 papers. Nothing shows any of them was
  checked against what the paper says. None of them supports splitting the
  chart into tabs.
- **The Tinkering prototypes:** the-tinkering holds Grey's and John's
  prototypes and design log from May and June 2026. None of it was carried
  into scarab.
- **UI-EVIDENCE.md:** it was written on 2026-11-01 and stayed off main until
  2026-11-21.
- **No stop:** nothing in the process stopped a screen that had no design
  behind it.
- **Today's first plan:** add checks, then fix the screens to pass them. That
  would have polished screens nobody designed.

The root cause: I treated my own scaffold and my own spec as decisions. Our
code has no authority. A decision comes from Grey (and John on his thread),
from a source someone has read, or from a measurement.

## 2. The gates every piece of work passes, in order

Each pull request lists, for each gate, the link or the words that meet it.
A pull request that misses one does not merge.

| Gate | Met when | Who |
|---|---|---|
| G1 Decided | What it is for and who uses it is written down, dated, in Grey's words (or John's, on his thread). Every requirement is signed by a clinician | Grey, John |
| G2 Sourced | Every requirement either cites a source I opened (quoted, with where it was read), or is marked as Grey's decision, or is marked "unknown" | me, checked by the reviewer |
| G3 Designed | A Tinkering prototype at phone, tablet and desktop size that Grey or John reacted to, with the reaction logged in `the-tinkering/docs/DESIGN-LOG.md` | Grey, John |
| G4 Measured | Each core task meets its target from Step 4, tested with representative users. Every error on a critical task is traced to its cause, and the hazard log is updated. Anything not yet tested is marked "unmeasured" | me, with the users tested; safety owner |
| G5 Built test-first | Tests from the decided spec, each seen failing once. The checks from UI-EVIDENCE.md section 0 pass | me |
| G6 Reviewed | An independent review with fresh context is given the code and the spec, not my conclusions. Its findings are fixed or answered. Clinical content is checked by a clinician | reviewer agent, Grey or another clinician |

## 3. Steps

Revised twice on 2026-11-21. The first revision drew on NIST's guidance on
user-centred design for EHRs (NISTIR 7741), FDA's human-factors guidance,
the WHO Digital Adaptation Kit and the NHS clinical safety standard DCB0129.
The second drew on OpenEvidence's answer to the six questions in
`OPENEVIDENCE.md`. Both are recorded in `PROCESS-EVIDENCE.md`.

NIST says design "begins in the field by learning about users, their goals,
and their environments long before any screens are built" (§6.2). Each step
ends with a result Grey can check, and no step starts until the one before
it is accepted.

**Step 0. Approve this plan.** Grey approves it, changes it, or rejects it.

**Step 1. Scope, safety owner, classification.**
- **Scope:** which health services and settings scarab serves first (WHO
  component 1). The Tinkering work has two threads, the ward clinician with
  the 12-problem patient and the low-resource clinic on a phone. Q21 asks
  whether one shell serves both. It was parked on 2026-06-05 (DESIGN-LOG.md)
  and is still open in QUESTIONS.md.
- **Clinical safety owner:** named now, not at the end (OpenEvidence: "an
  owner who first appears at final sign-off cannot influence design"). If
  it is Grey, an outside clinician also reviews the hazard log, because the
  author of a design should not be its only reviewer.
- **Classification:** whether any function, decision support especially,
  makes scarab regulated medical-device software, and where.
- **Hazard log:** opened now. It stays open for the life of the product and
  is updated after every round below.

The result is Grey's written scope, a named owner, a classification answer
with its sources, and an empty hazard log.

**Step 2. Context of use, by observation.** For that scope:
- watch the work where it happens, and interview the people doing it;
- add Grey's and John's own experience;
- write down who the users are, where they work, what tools and paper they
  use now, and their workflows.

OpenEvidence noted that vendors weak in user-centred design struggled most
with this, and that usability work in Africa clusters late in development.
**Measure the current paper workflow:** time and errors for the core tasks.
That becomes the baseline the targets are set from.

The result is personas, scenarios, workflows and a paper baseline, each
line naming its source and confirmed by the people observed.

**Step 3. Clinical content, WHO level 2.** For each service in scope:
- reuse the WHO Digital Adaptation Kit where one exists (for example,
  antenatal care);
- otherwise write the same parts: workflows, data dictionary, decision
  logic, functional requirements.

Decision logic gets its own test cases, separate from usability testing.
Clinicians author the requirements. I may draft from sources, but a
requirement stands only when a clinician has signed it. The result is a
specification each line of which carries its source and its signer.

**Step 4. Critical tasks, hazards, targets.**
- **Critical tasks:** every task where a mistake could harm a patient (FDA's
  definition) gets a hazard-log entry with severity, likelihood and
  mitigation. Mitigations are ranked: change the design first, then add a
  protective measure, then training.
- **Offline hazards always on the list:** wrong patient, sync conflict and
  lost data, stale data, wrong unit or default.
- **Targets for core tasks:** no slower and no more error-prone than the
  paper baseline, plus the UI-EVIDENCE.md checks.
- **Critical tasks get no pass rate.** Every error seen is traced to its
  cause and its remaining risk (FDA guidance: validation is not meant to
  "establish acceptability with respect to numerical acceptance criteria").

The result is the hazard log and a target table Grey agrees to.

**Step 5. Design, inspect, test, build in increments.** In Tinkering:
1. Sketches become clickable mock-ups.
2. Before users see them, expert inspection: a heuristic review by 3 to 5
   evaluators, and a cognitive walkthrough.
3. Then rounds of 5 to 8 representative users per user group, timed, with
   errors counted. Several small rounds are better than one large one.
4. Fidelity rises each round.

Scarab is built in increments alongside the later rounds. A prototype cannot
show offline sync, lag or data loss, so the working build is tested too. Each
increment passes gates G5 and G6, and deletes the undesigned screens it
replaces. The result is prototypes, logged reactions, the target table
filled in round by round, and the hazard log updated.

**Step 6. Validation on the production build,** not a prototype. At least
15 users from each user group (FDA §8.1.1), all critical tasks performed,
realistic conditions. Its limit is written into the report: with 15 users,
a problem that affects 1 user in 100 has about a 14% chance of being seen
even once. The result is a report on every target and every remaining
risk, and the clinical safety owner's sign-off.

**Step 7. After release, watch.**
- clinicians can report a problem from inside the app;
- every incident is reviewed against the hazard log;
- any bug that touches safety gets a test that would have caught it.

**The protected compartment (bumblebee ADR-012)** enters at Step 1 as one
of the services in scope, and goes through every step.

**Controls on code written mostly by an AI assistant, every step.**
OpenEvidence found no study of the safety of such clinical software. It
found that the commonest failure in a biomedical coding benchmark was code
that ran without error and gave the wrong answer. So:
- clinicians write the requirements; I do not write my own spec;
- tests are built from those requirements, with reference cases for every
  dose, unit, decision rule and sync conflict;
- a person reviews every safety-relevant change;
- each hazard is traced to a requirement and a test;
- every build runs static analysis and a dependency scan;
- IEC 62304, the software life-cycle standard for medical software, is the
  framework. I have not read it (paywalled).

**Running alongside Steps 1 to 4:** an audit of the code that has a basis:
- the data store;
- sign-in and emergency access (OWASP MASVS, NIST SP 800-63B-4, HIPAA
  164.312, Grey's choice on 2026-11-09);
- languages and the clock.

For each, every behaviour is traced to its source and an independent
reviewer checks it. Grey then decides keep or rebuild for each part. SPEC.md
is checked the same way: every line is labelled, and all 14 citations are
opened and compared with what the spec says they support.

**What this needs that we do not have:**
- users to observe and test with, beyond Grey and John;
- a human-factors or usability expert (NIST §8.3);
- a clinical safety owner, and an outside clinician to review the hazard
  log;
- 3 to 5 evaluators for the heuristic review.

## 4. Frozen until the first redesigned screen lands

- No new screens and no new features on the 15 undesigned screens.
- Branch `screen-checks` is not merged. Its tests fail on the six tabs.
- The protected-compartment work does not start.
- The app keeps working as it is. Nothing is deleted before its replacement
  passes gate G3.

## 5. Decisions that are Grey's

Each is asked on its own, when its step comes:
1. Approve this plan.
2. Step 1: the scope, and who the clinical safety owner is.
3. Step 2: where we observe and who we test with, and whether to find a
   human-factors expert.
4. Step 3: sign each requirement, or name who signs.
5. Step 4: the targets.
6. From the audit: keep or rebuild each part.
7. Each prototype reaction (G3).

## 6. How to tell this plan is working

- Every merged pull request lists its six gates, and each link opens.
- SPEC.md has no line without a label.
- The count of undesigned screens falls from 15 and never rises.
- Each review's findings are counted and closed, in the pull request.
- If any of these fails, the plan is wrong, and I say so before going on.
