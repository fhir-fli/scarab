# How clinical software should be designed and built: the guidance

Collected 2026-11-21 for REBUILD-PLAN.md. Each entry says where it was read.
**[READ]** means I read the text myself. **[SECONDARY]** means a reliable
summary, not the standard itself. **[NOT READ]** means it is paywalled or
blocked, and only its name and scope are known.

## 1. NIST, user-centred design for EHRs [READ]

Source: Schumacher RM, Lowry SZ. *NIST Guide to the Processes Approach for
Improving the Usability of Electronic Health Records.* NISTIR 7741, 2010.
Read in full from nvlpubs.nist.gov/nistpubs/Legacy/IR/nistir7741.pdf
(downloaded, converted to text with pdftotext). Page numbers are the
document's own.

The six principles (§6, p.23):
1. "Understand user needs, workflows and work environments"
2. "Engage users early and often"
3. "Set user performance objectives"
4. "Design the user interface from known human behavior principles and
   familiar user interface models"
5. "Conduct usability tests to measure how well the interface meets user
   needs"
6. "Adapt the design and iteratively test with users until performance
   objectives are met"

The passages that bear directly on what went wrong in scarab:
- §6.2, p.26: "In some design groups, the design team simply begins
  designing screens prior to spending time listening to and observing users.
  This can result in a user interface design that gets solidified before all
  of the thinking has a chance to get realized in the system. In the UCD
  process, design begins in the field by learning about users, their goals,
  and their environments long before any screens are built."
- §6.2, p.26: "users are rarely designers ... However, users are very good at
  reacting to designs." Early prototypes go to "a small number of users
  (e.g., fewer than ten)" for formative testing.
- §6.3, p.27: core tasks get numeric targets, for example "time to update
  blood pressure on a particular screen ... less than 20 seconds by 90% of
  first-time users". Page 29: "the interface is not released until all
  goals have been reached simultaneously."
- §6.6, p.30: "In many cases, much of the UCD process is conducted before a
  single line of application code is written."
- §6.7, pp.31–33, the order of the work:
  1. requirements;
  2. workflows, giving the information architecture;
  3. low-fidelity prototypes with informal tests;
  4. an executable prototype;
  5. formal usability testing.
  The fidelity of the prototype and the number of users both rise with each
  round.
- §8.3, p.39: clinicians on the team are "important and necessary, but it is
  often insufficient". Mature teams add human-factors and usability experts
  and visual designers to "a cross-functional team".

## 2. US certification, safety-enhanced design [SECONDARY]

ONC 45 CFR 170.315(g)(3). Read in search summaries of healthit.gov's test
method and the HHS companion guide (updated 2024-03-11):
- the developer documents the user-centred design process for each covered
  function;
- summative testing uses at least 10 participants who represent the
  intended users;
- results are reported in the NISTIR 7742 format.

The covered functions include order entry, drug-allergy checks, medication
list reconciliation and decision support. Scarab is not seeking
certification, so this is a benchmark, not a duty. A 2026 proposed rule may
remove criteria. I did not read it.

## 3. FDA, human factors for medical devices [READ]

Source: *Applying Human Factors and Usability Engineering to Medical
Devices*, FDA guidance, 2016. Downloaded from fda.gov/media/80481/download.
- **Critical task (§3):** "A user task which, if performed incorrectly or
  not performed at all, would or could cause serious harm to the patient or
  user, where harm is defined to include compromised medical care."
- **Order of work:**
  1. Define users, use environments and the user interface (§5).
  2. Identify critical tasks by task analysis, heuristic and expert review,
     contextual inquiry, interviews and formative tests (§6).
  3. Remove or reduce use-related hazards (§7).
  4. Run validation testing with "at least 15 participants from each user
     population" (§8.1.1).

Whether any part of scarab is a regulated device has not been checked. EHR
functions are generally outside FDA device rules, and decision support may
not be.

## 4. WHO SMART Guidelines, the Digital Adaptation Kit [READ]

Source: smart.who.int/ig-starter-kit/v2.0.0/l2_dak_authoring.html.
- **Nine components:** "(1) health interventions and recommendations; (2)
  generic personas; (3) user scenarios; (4) generic business processes and
  workflows; (5) core data elements; (6) decision-support logic; (7)
  scheduling logic; (8) indicators and performance metrics; and (9)
  high-level functional and non-functional requirements."
- **The order:** component 1 first, "to establish scope". Personas come
  before the scenarios and workflows. "it is important to clearly define the
  workflow first", and the data elements and decision logic hang off the
  workflow.
- **The working cycle:** iterative sprints of "(1) Fill in DAK components,
  (2) Validate with SMEs, (3) Incorporate feedback", where SMEs are subject
  experts.

This is the WHO method for turning clinical guidelines into software in
low- and middle-income countries.

## 5. NHS clinical safety, DCB0129 [SECONDARY]

The standard itself (digital.nhs.uk) and NHS England's review page both
blocked automated reading. Read instead: *Clinicians Who Code, the
Opinionated Handbook*, "Clinical Safety" chapter
(pacharanero.github.io/clinicians-who-code-the-opinionated-handbook).

The standard requires:
- a named Clinical Safety Officer;
- a clinical risk management plan;
- a hazard log, listing each hazard "with severity, likelihood,
  mitigations, and residual risk";
- a clinical safety case.

Every release is signed off by the Clinical Safety Officer, and every
safety-relevant change updates the hazard log. The current version number
was not confirmed.

## 6. Principles for Digital Development, 2024 [NOT READ, search summary only]

Nine principles. Among them are "Understand the existing ecosystem",
"Share, reuse, and improve", "Design with people", "Design for inclusion",
"Anticipate and mitigate digital harms" and "Use evidence to improve
outcomes". The official PDF was blocked.

## 7. How others did it

- **OpenMRS 3 [SECONDARY, vendor case study]:** the design partner, Sonder
  Collective (sonderdesign.org), mapped the daily work of clinicians,
  nurses and registration clerks at clinics in Kenya, Uganda, Haiti and
  South Sudan. Only then did it design, and it tested prototypes with
  clinicians. I found no peer-reviewed usability study of OpenMRS 3.
- **OpenMRS 1.6, 2010 Indiana University usability report [NOT READ,
  search summary]:** personas, and a lab test with 10 users.

## Not read, and why

- ISO 9241-210:2019, human-centred design for interactive systems, and IEC
  62366-1, usability engineering for medical devices: both paywalled. NIST
  cites ISO 9241-210 as the basis of its process (NISTIR 7741, p.23,
  footnote 24).
- IEC 62304, the software life cycle for medical devices, and ISO 14971,
  risk management for medical devices: paywalled, not searched.

## 8. OpenEvidence ruling, 2026-11-21 [SECONDARY, a synthesis with 45 references]

We asked six questions: is the order right, what is the evidence, how many
participants, what is the minimum for a small team, what about AI-written
code, and what are the benchmarks. The answer, with the numbers I checked
against PubMed abstracts on 2026-11-21:

**Order.** It is broadly right, with one structural error: validation has
to run on the production build, so building cannot come last. Missing from
our order:
- observing users in the field;
- a clinical content specification (WHO level 2, reusing existing kits);
- a safety owner named from the start;
- a hazard log that runs the whole time and chooses what each round tests;
- expert inspection before user testing;
- watching for problems after release;
- an early check on whether it is regulated as a medical device.

Critical tasks get no pass rate. This matches the FDA guidance I read, which
says validation is not for establishing "acceptability with respect to
numerical acceptance criteria".

**Evidence.** No randomised trial compares an EHR built with a user-centred
process against one built without. The evidence is about usability itself:
- **Mazur 2019, JAMA Netw Open (simulation):** abnormal results managed
  correctly 68% with the baseline EHR and 98% with the improved one.
  Abstract checked. The 37% → 77% figure for patients who did not come back
  is not in the abstract, not checked.
- **Ratwani 2018, JAMIA (4 sites):** up to 9-fold differences in task time
  and 8-fold in clicks. Errors on a Tylenol order ranged 0–30%, on a taper
  16.7–50%. Abstract checked.
- **Howe 2018, JAMA:** patient safety reports linking EHR usability to
  possible harm. The abstract has no numbers, so 557 of 1.735 million is not
  checked.

**Participants.** Formative rounds: 5 to 8 per user group, several rounds.
Validation: 15 per group (FDA). Borsci 2014 calls 15 users finding 90–97% of
problems a convention with a thin basis (abstract checked). With 15 users, a
problem that affects 1 user in 100 is seen at least once only 14% of the
time. I worked that out myself: 1 − 0.99^15 = 0.14. That is why watching
after release is in the plan.

**Small team.**
- Use DCB0129 as the template.
- The physician may train as safety owner, but someone outside should review
  the hazard log.
- Use failure mode and effects analysis on each workflow.
- Use heuristic review with 3 to 5 evaluators, and cognitive walkthrough.

Even where DCB0129 is mandatory, only 17.3% of NHS deployments were fully
assured against both standards and 70.1% had no documented assurance
(Oskrochi 2025, abstract checked). OpenEvidence found no published hazard
log or safety case from OpenMRS, CommCare, the Community Health Toolkit or
DHIS2.

**AI-written code.** No study of patient-safety outcomes. The commonest
failure in a biomedical coding benchmark was code that ran and gave the
wrong answer (Wang 2026, not checked). Recommended:
- requirements written by clinicians;
- tests built independently from them;
- a person reviews every safety-relevant change;
- each hazard traced to a requirement and a test;
- static analysis on every build;
- IEC 62304.

**Benchmarks.** None exist for phone EHR tasks in low-resource settings.
Anchors:
- **Vital signs (Wong 2017, JAMIA):** 215 s on paper, 150 s electronic,
  geometric means. Abstract checked.
- **Smartphone forms in Ethiopia (Medhanyie 2017):** error rate 2.8%
  electronic vs 1.1% paper, completeness 99.2% vs 91.3%. Abstract checked.
  More than half the electronic errors came from free-text fields, not
  checked.
- **Phones against desktop (Drews 2018):** phones were slowest and made the
  most errors. Not checked.

Starting target: no slower than our own measured paper baseline.

## 9. How to plan a large project: the roadmap (read 2026-11-24)

Grey, 2026-11-24: one researched roadmap first, checked with OpenEvidence,
then screens one at a time. These are the sources for how that roadmap is
built.

**UK Government Digital Service, *Service Manual* [READ]** (gov.uk/service-manual,
"Developing a roadmap", "How the discovery phase works", "How the alpha phase
works"):
- A roadmap "takes you towards a vision, in iterations"; each iteration has
  "a clear goal each time (often a problem to be solved) and an explanation of
  how you'll measure progress".
- "a roadmap also explains what you're not doing."
- "Roadmaps are not the same as backlogs"; they "capture intent, not
  solutions", and "the further into the future a mission will take place, the
  more uncertain it is."
- Order of phases: discovery (understand users and constraints; "You should
  not start building your service in discovery"), alpha (prototypes that test
  "your riskiest assumptions"; "Expect to throw away any code"), then beta (the
  real build).

**US Digital Service, *Digital Services Playbook* [READ]** (playbook.cio.gov),
Play 4: "Ship a functioning 'minimum viable product' (MVP) that solves a core
user need as soon as possible, no longer than three months from the beginning
of the project".

**What an EHR covers: HL7 EHR System Functional Model R2.1.1 [READ, package]**
(ISO/HL7 10781; FHIR package hl7.ehrs.uv.ehrsfmr2 2.1.1). 349 functions with
2,411 conformance criteria in seven sections: Overarching (2), Care Provision
(48), Care Provision Support (79), Population Health Support (20),
Administrative Support (57), Record Infrastructure (68), Trust Infrastructure
(75). The full list is `tool/ehrsfm/functions.tsv` (`tool/ehrsfm/functions.py`
rebuilds it). The model's own way to scope a product is a *functional profile*:
a chosen subset of functions. This is how the roadmap stays complete without
being endless: every function is marked in, later, or not ours.

**What a regulator expects a plan to contain: FDA, *Content of Premarket
Submissions for Device Software Functions* (2023) [READ]**, Table 1: a
software description, a risk management file (plan, assessment, report), a
software requirements specification traceable to risk, design and tests, an
architecture, a development plan and configuration management, and testing. A
declaration of conformity to IEC 62304 may stand in for the development
practices, "including subclauses 5.1.1-5.1.3, 5.1.6-5.1.9" (software
development planning). IEC 62304 itself is paywalled and not read.

**Why large health IT projects fail [abstracts READ]:**
- England's national EHR programme, 12 early-adopter hospitals over 2.5
  years (Sheikh 2011, *BMJ* 343:d6054, PMID 22006942): "slower, with a
  narrower scope and substantially less clinical functionality than was
  originally planned". Delays came from "unrealistic expectations about the
  capabilities of systems; the time needed to build, configure, and customise
  the software; the work needed to ensure that systems were supporting
  provision of care; and the needs of end users for training and support."
- NASSS framework (Greenhalgh 2017, *J Med Internet Res* 19:e367, PMID
  29092808; 400 hours of observation, 165 interviews): programmes with
  complexity "in multiple NASSS domains rarely, if ever, became mainstreamed."
  Seven domains: the condition, the technology, the value proposition, the
  adopters, the organisation, the wider context, and how they adapt over time.

**What this means for scarab's roadmap:**
1. It states the vision and, for each stage, one goal and how it is measured.
2. Its scope is a functional profile of the HL7 model: each of the 349
   functions is marked now, later, or not ours, so nothing is silently left
   out and nothing is added without a reason.
3. The first stage is the smallest thing a clinician can use for a real
   visit, in users' hands within three months, not a complete EHR.
4. Its risks are named per NASSS domain, and the plan keeps the number of
   complex domains low.
5. It carries the plan elements FDA lists (risk file, requirements with
   traceability, architecture, development and configuration plan, testing),
   at a size that fits a two-person team.

**Grey, 2026-11-24, on throwaway prototypes:** "I don't 100% believe in
throaway protoypes ... Sometimes they're necessary, but often times they can be
iterated on, and that's what should happen." Grey also asked for current research, not 1995.
What was found, newest first:
- **Bjarnason, Lang, Mjöberg 2023** (*Empirical Software Engineering*,
  doi:10.1007/s10664-023-10331-w): a mapping study plus a multi-case study of
  prototyping. Open access, but the publisher refused automated download on
  2026-11-24, so its findings are **not read**.
- **Nguyen-Duc, Wang, Abrahamsson 2017** (XP 2017, 20 European startups; read
  in full, arXiv 1712.00674): "both throw-away and evolutionary prototypes"
  were used. The risk it names is building the early version carelessly:
  "quick and dirty experiments without proper architectural designs,
  appropriate coding practices and documents" mean that later changes "could
  lead to the increase of technical debts in later phase." That supports
  Grey's point: build the first version properly, then iterate on it.
- Gordon & Bieman 1995 (*IEEE Software* 12(1):85–95) is the older study often
  cited (22 of 39 cases iterated, 8 threw away; secondary summary only). Too
  old to carry weight on its own. GDS's "expect to throw away
any code" is one government's practice for alpha, not a finding. **Rule for
scarab:** a screen's prototype is built in scarab itself, to the standard of
real code, and iterated until it is right. A throwaway sketch is used only
when it answers a question faster than real code can (for example, a paper
layout before the first build), and is labelled as such.

## 10. OpenEvidence on the roadmap's order and scope (2026-11-25)

Ruling, summarised; the question has been deleted from OPENEVIDENCE.md.
Numbers marked [checked] were matched to the PubMed abstract on 2026-11-25.

- **No guideline sets a build order, and no study compares staged with
  complete release.** McAlearney 2013 (PMID: not checked) found no best
  approach. The risk specific to staging is the paper-plus-EHR hybrid
  (Boonstra 2021), so each stage must close a whole workflow, gated on
  readiness, not a date (Kiazolu 2026, *BMC Health Serv Res*; not found in
  PubMed, untested framework). Go-live: no change in mortality or adverse
  events across 17 US hospitals (Barnett 2016, PMID 27471242); serious
  radiology incidents rose "from 1 before to 12" after one 2026 go-live
  (Jämsä 2026, PMID 42296876) [checked].
- **Moved earlier:** triage and acuity and a physical identifier to Stage
  1 (WIISARD, Lenert 2011, PMID 21709162: missing or duplicated identifiers
  "0% vs 47%" [checked]; OpenMRS emergency build, Mamlin 2021; Beirut,
  Hitti 2025). Duplicate prevention at registration to Stage 1: name plus
  date of birth matched "0.16% to 15.47%" of records across five
  organisations (McCoy 2013, PMID 23362505 [checked]); merge stays Stage 3.
  Photograph in the banner: wrong-patient orders "odds ratio, 0.57; 95% CI,
  0.52-0.61" (Salmasian 2020, PMID 33175173 [checked]). Two identifiers,
  never location (Joint Commission 2026 goals; not opened). Allergies,
  medications, weight to Stage 2 (AAAAI, Guyer 2022, PMID 36151034).
  Backup before first use (SAFER 2025, PMID 40220287). Downtime reports:
  lab orders and results "48.7%", medication "14.5%" (Larsen 2018, PMID
  28575417 [checked]).
- **One open record at a time:** recommended by ONC and the Joint
  Commission on expert opinion; the randomised trial did not show a
  significant reduction (Adelman 2019, PMID 31087021).
- **EMT Minimum Data Set:** activated first for Cyclone Idai, 13 teams,
  18,468 consultations (Kubo 2022, PMID 36325992 [checked]). OE's "85
  items" and tick-box capture are not in the abstract: unverified. OE
  advised tick boxes in the assessment screen. **Not adopted:** the report
  is derived from the clinical record, per Grey's standing rule that
  bumblebee is an EHR, not a report; bumblebee already derives it.
- **Exclusions:** billing, insurance, donor, research and bed assignment
  are not required by humanitarian guidance. Legal hold may go, but record
  immutability and an audit trail may not (survivor care).
- **Until sync ships:** one device per site, since two unsynced devices
  will create duplicates.

## 11. OpenEvidence on the restricted-record marker when the survivor cannot be asked (2026-12-05) [SECONDARY, a synthesis with 28 references]

Question: what the ordinary record shows other clinicians when a sexual
violence survivor cannot be asked whether to show a "restricted record
exists" marker. Ruling, by its own account an inference from consent and
best-interests principles; no guideline or law it found addresses such a
marker:

- **Default hidden.** One of the designated record-holders decides, in
  writing (who, on what basis, when she will be asked). Emergency care gets a
  direct, minimum-necessary handover from that person, not a standing flag.
- **Adult, unconscious:** an earlier answer stands. With none, hidden until a
  designated clinician, or a lawful surrogate who is not the suspected
  perpetrator, decides. Ask her when capacity returns and follow her answer.
- **Adolescent who can lawfully consent to the care:** answers herself.
- **Younger child:** a non-offending caregiver decides with the child's
  assent; with no safe caregiver, the designated clinician in the child's
  best interests, with the child-protection focal point where there is one.
  The marker never appears where a caregiver can see it.
- **Show it only if** non-designated clinicians are treating her within the
  treatment window (HIV prophylaxis within 72 hours, 28 days; emergency
  contraception to 120 hours), a direct handover cannot do the job, and
  nothing suggests the marker would reach the suspected perpetrator. Marked
  by OpenEvidence as expert opinion without a direct source.
- **Neutral marker:** if sexual violence is the only restricted category,
  the marker reveals the category.
- Corrections it made, both already in ACCESS-ROLES: 42 CFR 2.51 covers only
  federally assisted substance-use programmes; HIPAA binds only covered
  entities.

Checked by us: 45 CFR 164.502(g)(5) (eCFR, 2026-12-01, read verbatim) lets a
covered entity decline to treat a person as personal representative on a
reasonable belief of domestic violence, abuse or neglect by that person,
when professional judgment finds it not in the individual's best interest.
Its WHO 2020 positions came from secondary summaries; we read the WHO text
(2020 edition, UNHCR copy) and it agrees on the survivor's control of her
record.
