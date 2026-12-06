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

## How roles are supposed to be built

The method healthcare uses comes from the Healthcare RBAC Task Force (VA,
DoD, IHS, Kaiser, with HL7): *RBAC Role Engineering Process* v3.0, SAIC,
11 May 2004 (PDF read 2026-12-05 from the Wayback Machine copy of
va.gov/RBAC/docs/HealthcareRBACTFRoleEngineeringProcessv3.0.pdf). It became
the basis of the HL7 permission catalog (ANSI/HL7 V3 RBAC R1-2008 and R2-2010,
now the *Healthcare Security and Privacy Access Control Catalog* R3, which
adds attribute- and relationship-based rules; read in full 2026-12-05, see
the next section). In short:

1. **Start from the work, not from job titles.** Write down usage scenarios
   ("Create a new patient record"), each as explicit steps, "with the
   assistance of health-care domain experts like physician, nurse, and
   hospital clerk" (§6.4.1.2).
2. **Each step needs permissions.** A permission is "at least one operation
   and one object" (create, read, update, delete, execute on a kind of
   health data), and must be "Auditable" (§6.4.2.1).
3. **Two kinds of role.** *Basic* (structural) roles place people "into
   categories of personnel warranting differing levels of access control"
   by job or position; *functional* roles are "all the permissions … needed
   to perform a task", and a person may hold several (§5.1, §6.2.3). The
   basic role names come from ASTM E1986-09(2013), *Standard Guide for
   Information Access Privileges to Health Information*, withdrawn 2017 with
   no replacement; no copy found.
4. **Then constraints:** limits such as time, place, or who may not hold two
   roles at once (§6.4.3).

ISO 21298:2017 (*Health informatics — Functional and structural roles*) was
read in full on 2026-12-05 from a licensed copy kept off every repository. It
separates what a person is (their occupation, coded with the International
Labour Organization's free ISCO-08 list) from what they are doing for a
patient at that moment, wants both in the audit log, expects each site to
define its own roles, and leaves permissions to ISO 22600 (not read).

DHIS2 gives the same advice in plain terms: one role per position, with
"the exact authorities they need to perform their job, not more".

So the role list below is a first draft. The steps that make it right are the
scenarios: the Type 1 stations already in the-tinkering `docs/EVIDENCE.md` §N
(registration, triage, consultation, treatment, observation, discharge
pharmacy), each written as steps and checked by you and John.

## What the HL7 catalog says (read in full 2026-12-05)

*HL7 Version 3 Standard: Healthcare (Security and Privacy) Access Control
Catalog, Release 3* (ANSI/HL7 V3 HACC, R3-2016, reaffirmed 2021; **retired by
HL7 on 2026-06-10**; 60 pages, free HL7 licence, Grey's copy
`~/Downloads/V3_HACC_R3_2016_Retired2026.pdf`). Retired means HL7 no longer
maintains it. Nothing has replaced it that we know of.

- **It names no roles.** "a role definition consists of a name and a
  corresponding set of permissions. In different policy domains, the
  selection of permissions establishing a special role might be different"
  (§2). Roles are local; the shared part is the permissions.
- **A permission is {operation, object}.** 28 operations (P1001–P1028:
  CREATE, READ, UPDATE, APPEND, DELETE, SIGN, PRINT, EXPORT …; "no presumed
  subsumption", so READ does not imply PRINT or EXPORT) and 106 objects
  (B2001–B2105 plus B1026 Signature): record kinds such as Patient
  Identification, Registration, Patient Location Information, Problem List,
  Vital Signs/Patient Measurements, Progress Note, Patient Allergy or Adverse
  Reaction, Laboratory Order, Inpatient Medication Order, Audit Trail.
- **Orders separate writing from signing:** create, change, discontinue,
  sign and release are distinct permissions (Table 4, POE-001 to POE-028),
  and "receiving parties" may refuse a signature right that was not stated
  (§2). That is where a nurse–doctor difference would live.
- **Its permission tables are examples** ("non-normative", Appendix A), each
  tied to a scenario in an *RBAC Healthcare Scenarios* v2.1 document on HL7's
  old gforge server (link in the PDF; gforge is closed, copy not found yet).
- **Sensitive records are an attribute, not a role** (Appendix B): HL7
  sensitivity codes such as SDV ("sexual assault, abuse, or domestic violence
  information sensitivity"), with an example "Nurse Practitioner accesses
  Laboratory Order for patient flagged with … (SDV)". This matches putting a
  security label on restricted records.
- "DELETE signifies to remove from the patient's EHR not to completely delete
  from system" (footnote 9), which matches our history-keeping store.

The catalog's objects are older than FHIR. Each maps to a FHIR resource type,
sometimes narrowed by category, which is what a SMART v2 scope can say:

| Catalog object | FHIR (R4) |
|---|---|
| B2066 Patient Identification, B2063 Demographics | Patient |
| B2089 Registration, B2068 Patient Location, B2038 Encounter Data | Encounter |
| B2077 Problem List | Condition, category `problem-list-item` |
| B2105 Vital Signs/Patient Measurements | Observation, category `vital-signs` |
| B2073 Patient Test Report, B2074 Point of Care Testing | Observation `laboratory`, DiagnosticReport |
| B2061 Patient Allergy or Adverse Reaction | AllergyIntolerance |
| B2049 Inpatient Medication Order, B2058 Outpatient Prescription | MedicationRequest |
| B2054 Medication Administration Record | MedicationAdministration |
| B2078 Progress Note, B2047 History and Physical | DocumentReference / Composition |
| B2051 Laboratory Order, B2086 Radiology Order | ServiceRequest, by category |
| B2012 Audit Trail | AuditEvent |

This mapping is ours, not HL7's; it has not been checked against any
published crosswalk.

## How a role is written down, and how it is enforced

**Written down:** as SMART App Launch v2 scopes, the FHIR standard way to say
"this operation on this kind of resource" (package
`hl7.fhir.uv.smart-app-launch#2.2.0`, read 2026-12-05). A scope is a resource
type and letters for create, read, update, delete, search:
`user/Patient.rs` lets someone read and search patients. Version 2 narrows a
scope with a search: "to request read and search access to laboratory
observations but not other observations, the scope
`patient/Observation.rs?category=http://terminology.hl7.org/CodeSystem/observation-category|laboratory`".
So registration could be `user/Patient.crus` plus the queue's Encounter
fields, and nothing on Observation, Condition, MedicationRequest or notes;
a clinician `user/*.cruds` minus restricted records. fhirant already reads
scopes this way for its own accounts (`smart_scopes.dart`), so the phone and
the server would use the same language. Two gaps there: fhirant's parser
treats any scope with `?category=` as invalid and drops it (letters outside
`cruds*` return null), so narrowed scopes are a fhirant work item; and its
default `readonly` role reads everything.

**Restricted records** are not separated by resource type but by a label on
each record (FHIR `meta.security`, R4 security-labels page, read
2026-12-05: "Security labels are only a device to connect specific
resources … to a wider security framework"). They also live only on
protection-role phones (SECURITY-MODEL §4.2), so the label is a second wall,
not the first.

**Enforced:** in one place. Every read and write scarab makes already goes
through one class, `FhirStore` (`lib/core/fhir/fhir_store.dart`); screens
never touch the database except to close it (`session.dart`, two calls). The
check goes there: before any read, search, create or update, the signed-in
person's scopes are checked against the resource type and, for a narrowed
scope, against the resource itself. Three rules make it hold:

- The database inside `FhirStore` becomes private, so no screen can go
  around the check. A test fails if any file outside it reaches the database.
- Every resource *returned* is checked, not only the type asked for: a
  search can bring back other types (`_include`, `_revinclude`).
- A refused read writes a log entry too (BALP: "Authorization failures
  should follow FHIR core Access Denied").

This stops people who sign in. It does not stop someone who can run their own
code on the phone; only the encryption does (see the breach guidance above).
That is the same for every system in the table.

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

These are our local roles. Each person also carries an occupation from the
ILO's ISCO-08 list, entered when the lead adds them, and it goes in each log
entry. Usual occupations per role (the pairing is ours):

| Our role | ISCO-08 |
|---|---|
| Clinician | 2211 generalist doctor, 2212 specialist, 2221 nurse, 2222 midwife, 2240 paramedical practitioner (clinical officer), 3221 nursing associate, 3258 ambulance worker |
| Registration | 3344 medical secretary, 3252 medical records clerk, 4132 data entry clerk, 3253 community health worker |
| Lead | 1342 health service manager, or any of the above |

How the occupation sits in the AuditEvent is checked when the log entry is
diffed against the BALP example (see "How it will be proved").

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
4. ISO 22600 parts 1-2 (*Privilege management and access control*), where ISO
   puts permissions and policy. Not read.
