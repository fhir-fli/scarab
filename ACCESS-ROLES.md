# Who may see what on a shared phone, and the log of who looked

Draft for Grey, 2026-12-05. Nothing here is built. Grey decided on 2026-12-05
("I think so, yes") to keep **one encrypted database per phone**, shared by
everyone who signs in on it, as bumblebee `docs/spec/SECURITY-MODEL.md` §4.1
already says. This file is the rest of that decision: the roles, the log of
every chart opened, and opening a chart outside your role in an emergency.
Restricted records (sexual violence, protection) are not covered here: they
stay on protection-role phones only (SECURITY-MODEL §4.2), and who on such a
phone may read them (§7.12) is designed separately.

## What is required

| Source | Text (read 2026-12-05 unless stated) | What it asks of us |
|---|---|---|
| HIPAA 45 CFR 164.308(a)(4)(ii)(B) | "Access authorization (Addressable). Implement policies and procedures for granting access to electronic protected health information, for example, through access to a workstation, transaction, program, process, or other mechanism." (law.cornell.edu) | Access can be limited by the program itself. No storage layout is required. |
| HIPAA 164.514(d)(2) | identify the persons or classes of persons who need access, the categories of information each needs, and make "reasonable efforts" to limit access to that (read 2026-12-04) | A role list, each with the categories it sees. |
| HIPAA 164.312(a)(2)(ii) | "Emergency access procedure (Required)" (read 2026-11-19, `EMERGENCY-ACCESS.md`) | A way to open a record outside your role when a patient needs it. |
| HIPAA 164.312(b) | audit controls that "record and examine activity" (read 2026-12-04) | A log, and someone who reads it. |
| HL7 EHR-S FM 2.1.1, TI.1.2#03 | "The system SHALL provide the ability to manage roles (e.g., clinician versus administrator) and contexts (e.g., legal requirements versus emergency situations) for authorization" (package `hl7.ehrs.uv.ehrsfmr2` 2.1.1, `tool/ehrsfm`) | Roles, plus an emergency context. |
| EHR-S FM TI.1.3#06 | "SHOULD provide the ability to control-access to data, and/or functionality according to scope of practice, organizational policy" | Roles limit both what you see and what you can do. |
| EHR-S FM TI.1.3.1#01–#07 | emergency access rules; categories (single entry, single patient, one session, whole site); "SHALL provide the ability to maintain emergency access time limits"; "SHALL provide the ability to capture a reason for emergency access"; "SHALL provide the ability to render an after action report" | Emergency access is per patient, time-limited, with a reason, and reported afterwards. |
| EHR-S FM RI.1.1.5.1#01, #03, #04, #06, #07, #10 | "The system SHALL audit each occurrence when Record Entry content is viewed/accessed", capturing the patient, the user, view/access as the event type, date and time, and what was viewed; #09 MAY capture the reason (e.g. emergency access) | Every chart opened is logged. |
| IHE Basic Audit Log Patterns (BALP) 1.1.4, profile `IHE.BasicAudit.PatientRead` | "A basic AuditEvent profile for when a RESTful Read action happens successfully, and where there is an identifiable Patient subject associated with the read Resource" (profiles.ihe.net/ITI/BALP) | The shape of each log entry. |
| HHS breach guidance, 74 FR 42740 (2009, E9-20169) | encrypted data is not "unsecured" if the key "has not been breached", and "decryption tools should be stored on a device or at a location separate from the data" (federalregister.gov) | A stolen phone is protected by encryption, never by roles. Roles protect against people who are allowed to sign in. |

## What other systems do

| System | How roles work (source) |
|---|---|
| DHIS2 | A role is a set of "authorities"; a user may hold several and gets their sum. Its guide: "Create one user role for each position within the organisation … Only give the user roles the exact authorities they need to perform their job, not more." (docs.dhis2.org, Users, Roles and Groups, read 2026-12-05) |
| Community Health Toolkit | Roles in its app settings, each with named permissions such as `can_view_contacts`, `can_view_reports`, `can_export_all`; offline users carry their data on the phone and the app enforces the permissions (docs.communityhealthtoolkit.org, read 2026-12-05) |
| fhirant (our server) | `admin`, `clinician`, `readonly`, each with default SMART scopes (`fhirant_server/lib/src/auth/account_rules.dart`, `utils/smart_scopes.dart`) |
| Scarab today | One role flag: **lead**, who adds people and resets PINs (Grey 2026-11-25; `account_registry.dart`). Everyone else can do everything else. |

Every system above enforces roles in software over a shared data set. None
gives a role its own copy of the data.

## Proposal

### Roles

A person may hold more than one role and gets the sum (as DHIS2 does). The
roles come from the stations in a Type 1 field team (Singapore EMT, PMID
41703452: "forward screening, triage, consultation, treatment, resuscitation,
observation, maternity care, isolation, discharge pharmacy"; the-tinkering
`docs/EVIDENCE.md` §N).

| Role | Sees | Does | Does not |
|---|---|---|---|
| **Clinician** (doctor, nurse, clinical officer, paramedic) | Every standard chart | Records care: vitals, problems, notes, orders, medicines | Restricted records (protection role only) |
| **Registration** (front desk, forward screening) | Name, date of birth, age, sex, photo, record number, where the patient is (queue, bed) | Registers, finds and merges patients; puts them in the queue | Chart contents: problems, vitals, notes, medicines |
| **Lead** (exists today) | Nothing extra | Adds people, gives and takes roles, resets PINs, reads the access log | Being a lead does not open charts; a lead who is also a clinician has both |
| **Protection** | Restricted records, on protection-role phones only | As SECURITY-MODEL §4.2 | Designed separately (§7.12) |

Whoever sets up the phone is its lead (settled 2026-11-25) and, under this
proposal, is asked which other roles they hold.

### Opening a chart outside your role

Anyone signed in may open one patient's chart beyond their role after giving a
reason (a short list plus free text). It lasts for that patient until they
sign out, or 60 minutes, whichever is first. The 60 minutes is a placeholder:
no source found yet gives a figure. The log entry carries the reason, the lead
sees each one, and the person is reminded that it was logged. This follows
EHR-S FM TI.1.3.1 ("single patient" category, time limit, reason, after-action
report).

### The log of who looked

- **When:** each time a chart, or a part of a chart, is shown on screen. Not
  every database read (one screen reads many records), and not a list of
  names. RI.1.1.5.1#10 asks for what was viewed, so the entry names the
  section shown (summary, vitals, notes).
- **Shape:** an AuditEvent following IHE BALP `PatientRead`: who, which
  patient, when, which phone, what was shown, and the reason when it was an
  emergency opening.
- **Where it lives:** in the same database, so it syncs to every phone like
  the records do. It reveals who looked at whom, but every phone already holds
  the charts themselves. The log of restricted records stays restricted
  (SECURITY-MODEL §4.2 rule 3a, settled).
- **Can't be changed:** the store already refuses to edit or delete an
  AuditEvent (built 2026-11-25, `SCREEN-SIGN-IN.md`).
- **Who reads it:** the lead, on a screen showing each emergency opening and
  who opened which chart. Who reviews the lead is open: SECURITY-MODEL §7.15
  raises the same problem for restricted logs.
- **Size:** unmeasured. The bumblebee 1,000-visit Cyclone Idai day is 6.7 MB
  as a store. The log's size will be measured against it before building.

## How it will be proved

- A test for each role and each kind of chart section: registration sees the
  identity card and nothing else, and every other section is refused.
- A test that an emergency opening needs a reason, expires after the limit,
  and leaves one log entry with the reason.
- A test that every screen showing chart content writes exactly one log
  entry, found by listing those screens from the router (not from memory),
  plus one screen outside the list.
- The log entry diffed both ways against the BALP `PatientRead` example
  (`AuditEvent/ex-auditBasicReadClient`).

## Open

1. Whether nurses and doctors differ in what they may *do* (for example,
   prescribing). This proposal treats all clinicians alike.
2. The emergency time limit (60 minutes is a placeholder).
3. Who reviews the lead (SECURITY-MODEL §7.15).
