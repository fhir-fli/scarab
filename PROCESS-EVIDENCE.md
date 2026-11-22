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
