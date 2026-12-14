# Who may see what on a shared phone, and the log of who looked

Draft for Grey, 2026-12-05 (updated the same evening after reading HL7 member documents, ASTM E2147, ISO/IEC 19941 and NIST SP 1800-3). Nothing here is built. Grey decided on 2026-12-05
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
| ASTM E2147-18, *Audit and Disclosure Logs for Use in Health Information Systems* (current; read in full 2026-12-05 from a licensed copy, not reproduced) | Log simple viewing, not only changes; a minimum set of fields per entry; log searches by their criteria; an emergency opening carries the user's reason; the log is on by default and cannot be altered; the patient may have their own access log on request; kept as long as the record | Fields and rules for the log below. |
| ANSI/HL7 PSIM R1-2021, *Privacy and Security Logical Data Model* (current normative; read in full 2026-12-05, not reproduced) | §5 separates structural roles (what you are) from functional roles (what you are doing), and the functional role decides access; every request carries the person's location and purpose of use | The log names both roles, the phone, and the purpose. |
| NIST SP 1800-3 (2nd draft, 2017), *Attribute Based Access Control*, Vol C §8.2.1 (public) | "any time a user, resource, or environment attribute does not comply with a whitelisting sub-policy to allow access, the access decision will default to deny" | Deny unless a rule allows. |

## What other systems do

| System | How roles work (source) |
|---|---|
| DHIS2 | A role is a set of "authorities"; a user may hold several and gets their sum. Its guide: "Create one user role for each position within the organisation … Only give the user roles the exact authorities they need to perform their job, not more." (docs.dhis2.org, Users, Roles and Groups, read 2026-12-05) |
| Community Health Toolkit | Roles in its app settings, each with named permissions such as `can_view_contacts`, `can_view_reports`, `can_export_all`; offline users carry their data on the phone and the app enforces the permissions (docs.communityhealthtoolkit.org, read 2026-12-05) |
| fhirant (our server) | `admin`, `clinician`, `readonly`, each with default SMART scopes (`fhirant_server/lib/src/auth/account_rules.dart`, `utils/smart_scopes.dart`) |
| Scarab today | One flag: who can add people and reset PINs (Grey 2026-11-25, then called "lead"; no title since Grey 2026-12-14; `account_registry.dart`). Everyone else can do everything else. |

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

## What HL7's other access-control documents add (read in full 2026-12-05)

Grey supplied these from HL7 membership and the Security Work Group's
Confluence. They are cited, never copied: the notes stay off every
repository. Status matters, so it comes first.

| Document | Status | What we take from it |
|---|---|---|
| PSIM R1-2021 (logical data model) | Current ANSI/HL7 normative | Structural vs functional roles (§5, from ISO 21298). Access is decided by three schemes together: roles, labels against clearance, and the person's relationship to the patient. A record with no label must be told apart from a record judged to need none (§5.8). A "Restricted" banner on screen is a display mark, not a control (Appendix 4). |
| PASS Access Control R1-2017 | Retired by HL7, 2026 ("not widely used") | The most detailed treatment of break-glass we have. Break-glass is one person overriding policy for a stated reason; an emergency *condition* is a separate fact about the site (use case AC-1, glossary, Table 12). Audit records may be cached locally and sent later (AC-4). If a required step such as writing the log cannot be done, access is refused, except under break-glass (§2.6.2.3.1). Surge staffing, lost credentials and a network-wide outage are worked scenarios (§2.3.5–2.3.7). |
| RBAC Permission Catalog R2-2010 | Superseded by the catalog above (also retired) | Print, copy, export and forward are separate permissions from read. Creating an order and signing it are separate. An emergency opening is a "conditional permission": a normal permission switched on by a context such as an attested emergency and a time limit (§7, after Strembeck and Neumann 2004). |
| Security and Privacy Domain Model v1.0 (Davis, 2018) | Work Group concept paper, not a standard | Recommends a single "Restricted" level covering every protected category, sharing with protections rather than withholding, and letting safety checks use restricted data in an emergency (§4.5). |
| HIMSS 2019 "Sharing with Protections" demonstration (Jafari, VA) | Demonstration report | A clinician who cannot see a sensitive medicine still got a drug-interaction warning, without the medicine being named; break-glass lasted one visit. |
| NIST SP 1800-3 (public) | NIST practice guide, draft | Deny by default. Names "unanticipated users" (people who arrive and need access before anyone can set them up) and "dynamic access" (rules that change when conditions change, its example "Code Red") as recognised access-control risks (Vol B §4.4.2). |
| ISO/IEC 19941:2017 (cloud portability) | International standard, licensed copy | Little on roles. One place controls who exists, so removing a person removes them everywhere (§5.3.3). Logs of user activity may have their own retention rule, separate from the data (§8.5). |
| NIST SP 800-162, *Guide to Attribute Based Access Control* (2014, updated 2019; public) | NIST guide | Role-based control is a special case of attribute-based control, where the attribute is the role (§2). Every access must still be tied to one named person, or accountability is lost (§2.3). A phone that is often offline must cache who has which role, and a removed person keeps access until the phone next updates; that is a risk to weigh, not a flaw to hide (§3.3.1). Access logs need protecting, because the pattern of allowed and refused access reveals people's roles (§3.2.1.6). Someone refused in a critical job needs a way to ask for an exception (§3.2.1.5). A local site must not loosen the overall policy (§3.2.1.2). Roles make "who can open this chart?" easy to answer; pure attribute rules make it hard (§3.1.2.3). |
| HL7 Data Access Policies IG, 0.1.0 continuous build (Security Work Group incubator; build of 2026-12-01; public) | Draft, not a publication | Its examples start from deny-all and add permits; every permit carries an audit obligation. Break-glass is the purpose of use `ETREAT` (emergency treatment) on a rule over Restricted-labelled data. How break-glass is declared, ended and timed out is listed as an open issue. It says nothing on offline enforcement. |
| FHIR Access Control IG (MITRE, A. Watson, 2022–2024; not an HL7 publication) | Draft; the build HL7's Confluence links to is gone (404 on 2026-12-05); read from its GitHub source | About turning patient consents into access lists. Its scenario is a domestic-violence shelter after a hurricane, where another resident picks up a phone and tries to open someone else's record. Its method is a bank of negative tests: each user asks for records they must not get, and gets nothing. |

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

Three label rules follow from the sources:

- **No label is not the same as "normal".** A record made in scarab gets an
  explicit confidentiality when saved. A record arriving without one is
  treated as not yet judged, and the rule for it is written down (PSIM §5.8;
  the FHIR R6 snapshot security-labels page, read 2026-12-05, asks each
  profile to say what happens with a label it does not recognise).
- **The "Restricted" banner on screen is only a display.** Access is decided
  by the label, never by the banner (PSIM Appendix 4, "privacy mark").
- **Fake patients carry `HTEST`,** the HL7 label for test data, so a demo
  record on a real phone can never be taken for a real one (FHIR R6 snapshot
  security-labels page).

The "Break the Glass" section left the FHIR security-labels page in the R6
snapshot and moved to the security page, §6.1.0.10 (issue FHIR-53885; read
2026-12-05 at build.fhir.org/security.html, build of 2026-12-02). It defines
no policy, only what each system must settle: when and how break-glass starts,
that it is authorised, and that it is logged.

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
| **Can add people and set PINs** (exists today; not a title, Grey 2026-12-14) | Nothing extra | Adds people, gives and takes roles, resets PINs | It does not open charts; someone who has it and is also a clinician has both |
| **Protection** | Restricted records, on protection-role phones only | As SECURITY-MODEL §4.2 | Designed separately (§7.12) |

Whoever sets up the phone can add people (settled 2026-11-25) and, under
this proposal, is asked which other roles they hold. There is no title for
it (Grey 2026-12-14: "calling it a lead is confusing"; "admin still sounds
too much ... I have epic installed on my phone, I don't consider myself an
admin for it"). On screen it is the switch "Can add people and set PINs",
and a phone with one person shows nothing about it (the-tinkering
people-v2).

These are our local roles. Each person also carries an occupation from the
ILO's ISCO-08 list, entered when they are added, and it goes in each log
entry. Usual occupations per role (the pairing is ours):

| Our role | ISCO-08 |
|---|---|
| Clinician | 2211 generalist doctor, 2212 specialist, 2221 nurse, 2222 midwife, 2240 paramedical practitioner (clinical officer), 3221 nursing associate, 3258 ambulance worker |
| Registration | 3344 medical secretary, 3252 medical records clerk, 4132 data entry clerk, 3253 community health worker |
| Can add people | 1342 health service manager, or any of the above |

How the occupation sits in the AuditEvent is checked when the log entry is
diffed against the BALP example (see "How it will be proved").

Rules that come with the roles:

- **Deny unless allowed.** A screen or action no role grants is refused
  (NIST SP 1800-3 Vol C §8.2.1). A new screen is closed until a role is given it.
- **Read is not print, copy, export or share.** Each is its own permission
  (HL7 RBAC R2 operations, "no presumed subsumption"). Today scarab has no
  print or export; when one is built it gets its own permission and its own
  log entry (E2147 lists print and copy among the actions to log).
- **One person, one identity, on every phone.** Today the same clinician on
  three phones has three unrelated accounts: adding a person creates a
  Practitioner with a name and the store's own id, and nothing else
  (`lib/core/security/session.dart`, `_newAccount`), so the log cannot follow
  one person across phones (found by Grey's HIPAA review, 2026-12-05). What
  the sources ask:
  - HIPAA requires a unique name or number "for identifying and tracking user
    identity" (45 CFR 164.312(a)(2)(i), already cited in the code); one
    person tracked across phones needs one number, not three.
  - FHIR puts the user's id in the log entry's `agent.who.identifier`: "Where
    a User ID is available it will go into who.identifier" (R4B
    AuditEvent.agent.who, comment, read from `profiles-resources` in the
    hl7.fhir.r4b.core 4.3.0 package). IHE BALP's examples carry it as the
    issuer plus the user's id (`ex-auditBasicReadOServer`).
  - The person's record carries "an identifier that applies to this person in
    this role" (R4B Practitioner.identifier), and FHIR's Person resource
    links records "that concern the same actual person" (Person.link), for
    copies made before the phones knew of each other.
  - Identifiers must be stable across systems, and removing a person must
    remove them everywhere (ISO/IEC 19941 §5.3.3); a phone that is offline
    keeps the person until it next updates, a risk to weigh (NIST SP 800-162
    §3.3.1).
  - Every team member is licensed for their tasks (WHO EMT standards 2021,
    standard 26), and the sign and prescribe permissions come from that
    licence (settled below).

  **Design.** The first phone a person is added on gives them a person id, a
  random UUID written as `urn:uuid:...` under the system `urn:ietf:rfc:3986`
  (R4B Identifier.value: "If the value is a full URI, then the system SHALL
  be urn:ietf:rfc:3986"; RFC 9562 §4), in `Practitioner.identifier`. The
  licence number stays off the Practitioner, because that record travels
  with the charts; it comes with the sign and prescribe permissions, kept
  with the account. Adding the same person to another phone starts from
  that id (shown as a QR code on the first phone, or typed), so every phone's
  Practitioner carries the same identifier, and every log entry names the
  person by it in `agent.who.identifier`. Two copies made before that (for
  example, a phone that was offline) are joined by the identifier when the
  phones meet, with a Person record linking them. The search for "everything
  one person opened" runs on the identifier, so it works across phones
  before any sync. Removing a person sets `Practitioner.active` to false;
  each phone then disables that person's account the next time it hears of
  it, and until sync exists someone who can add people removes them on each
  phone. The QR
  hand-over and the join are ours; the identifier, its place in the log and
  the Person link are the standards'. Work items: the identifier and QR
  (scarab), the join (scarab, with sync).

  **Linking a person on a new phone (added 2026-12-06).** As built in scarab
  #27, the person id is not secret (it is in every log entry), and anyone
  setting up a phone, or anyone who can add people, can type another person's id and set a PIN
  they know. That account's log entries then read as the other person's.
  The person never takes part, and nothing on the phone checks for them.

  The standard for this is NIST SP 800-63B rev 4 §4.1.2 (read 2026-12-06 at
  pages.nist.gov/800-63-4/sp800-63b/events/). Adding a sign-in method to an
  existing account requires authenticating with one the person already has,
  and the CSP "SHALL notify the subscriber via a mechanism independent of the
  transaction". "Binding Across Endpoints" covers a new device. An endpoint
  that is already authenticated requests a binding code. The code comes from
  an approved random generator and is at least 112 bits, or 40 bits if the
  person entered an identifier first. It moves only by hand or by "a local
  out-of-band method (e.g., QR code)". It "SHALL be usable only once and
  SHALL be valid for a maximum of 10 minutes". Nothing in §4 lets an
  administrator bind a method on the person's behalf. The CSP (credential
  service provider) is the service that issues and checks sign-ins.

  How it works in Scarab. Person 1 is on Phone A and is being added to
  Phone B. fhirant, the main server, is normally always running, so it does
  the checking; the offline path is only a backup.
  1. Person 1 is signed in on Phone A and taps "Add me to another phone".
  2. Phone A asks for their PIN or password again, or their fingerprint or
     face if they turned that on. This shows it is Person 1 and not whoever
     picked the phone up.
  3. Phone A shows a QR code on its screen. Inside is plain text, not a hash:
     Person 1's person id, their name, a long random number used once (112
     bits), and a time 10 minutes ahead. At the same moment Phone A tells
     fhirant "I made this number for Person 1".
  4. On Phone B, someone who can add people is signed in (Scarab already
     requires one for adding). They tap Add
     person, then "Already signs in on another phone?", and point Phone B's
     camera at Phone A's screen. Nothing passes between the phones over the
     network.
  5. Phone B asks fhirant whether Phone A made this number for Person 1, and
     whether it is unused and under 10 minutes old. If yes, fhirant marks it
     used. If not, Phone B refuses.
  6. Phone B shows Person 1's name from the code, and the person adding checks
     it against the person standing there. Person 1 sets their PIN or password
     for Phone B. Both phones log it.
  7. The next time Person 1 signs in on Phone A, it tells them: "You were
     added to Phone B at [time] by [name]", with a way to say it was
     not them.

  Someone else claiming to be Person 1. Today whoever sets up a new phone
  can add people (Grey, 2026-11-25, session.dart createFirstAccount), and
  scarab #27 lets them, or anyone who can add people, type Person 1's id. So
  Person 2 could set up Phone B, or be added by someone who goes along with
  it, as Person 1.
  The rules that stop it:
  - The only way to join a phone as an existing person is a code Phone A
    made after Person 1 re-entered their PIN, password, fingerprint or face.
    Typing an id is removed. This holds with nobody yet on Phone B
    (its first set-up) and with someone adding who goes along, because neither can make the
    code without Person 1.
  - Phone A signs the code with a key only Phone A has. Every phone gets the
    other phones' checking keys from fhirant. So Phone B can tell a real
    code from a QR someone typed up, even when fhirant is briefly out of
    reach. A phone that has never reached fhirant cannot check, and refuses.
  - Without a valid code, Phone B adds the person as someone new, with a new
    id. Using the same name does not make them the same person; the id does.
    They can be joined later with a fresh code from Phone A.
  - fhirant keeps the list of which phones each person was confirmed on. A
    record that arrives naming Person 1 from a phone not on that list is
    refused and shown to the clinic's security official (see "Open").


  Typing a bare person id is removed. The person id stays public; the
  binding code is the evidence the person took part.
  Work items: steps 1–4, 6 and 7 (scarab); the check in step 5 and the
  later flag (fhirant, which needs the phone-to-server sign-in in fhirant's
  plan).
- **People who arrive mid-response.** Volunteers arriving after setup are the
  "unanticipated users" risk (NIST SP 1800-3 Vol B §4.4.2.3). Someone who can add people adds
  them on the phone, as today; no outside directory is needed offline.
- **A lost PIN.** Today someone who can add people resets it. PASS AC §2.3.6
  describes a second, known colleague vouching for the person; we propose
  that reset stays the only path and is logged.
- **Changes to roles are logged.** Giving or taking a role is an
  access-control change and gets a log entry (PASS AC requirement ACG-3).

### Opening a chart outside your role

Anyone signed in may open one patient's chart beyond their role after giving a
reason (a short list plus free text). It lasts for that patient until they
sign out, and never longer than 72 hours. The figure is the VA's: emergency
access to a patient's information lasts "for a period not to exceed 72
hours" and "is cleared following the user logoff" (Davis, *Healthcare
Requirements for Emergency Access*, Department of Veterans Affairs for HL7
Security, 2009, §4.1, read verbatim from the HL7 public document centre copy
archived 2026-01-19). It is the only figure found for opening a patient's
record: EHR-S FM, E2147, PASS AC, PSIM and NIST SP 1800-3 require a limit
without setting one, and Yale's HIPAA procedure gives "8 hours or 1 day" for
pre-staged emergency accounts, a different mechanism. The same paper says a
clinician who saw a patient in an emergency keeps a legitimate need to know
about that patient afterwards (§4.1); in scarab a clinician already sees every
ordinary chart, so this matters only for registration and restricted records. The log entry carries the reason, it
is reviewed on the main server, and the person is reminded that it was logged. This follows
EHR-S FM TI.1.3.1 ("single patient" category, time limit, reason, after-action
report) and is what HL7 calls break-glass (PASS AC glossary; E2147 uses the
same word).

How it works, and where each part comes from:

- **It is a normal permission with conditions**, not a separate role: the
  clinician permission, switched on for one patient by a stated reason and
  ended by the time limit (HL7 RBAC R2 §7, "conditional permission").
- **Two separate things.** One person opening one chart is break-glass. A clinic
  in crisis is an *emergency condition*, which someone would declare and which
  changes the rules for everyone. HL7 keeps them as two fields (PASS AC
  use case AC-1 and Table 12). This proposal builds only the first. Whether
  scarab needs the second is open.
- **Logged the way FHIR's own example logs it.** The published example
  `AuditEvent/example-breakglass-start` (R5 and R6 examples, diffed from the
  examples zip) records the start as a "Security Alert" (DICOM 110113) of
  subtype "Emergency Override Started" (DICOM 110127), with purpose
  `ETREAT` (emergency treatment). Its text says a second entry marks the end
  when the system can tell it ended; ours can, at the time limit or sign-out,
  so the end is logged too. Each chart read inside the opening is an ordinary
  read entry with purpose `ETREAT`; outside it, `TREAT`. The Data Access
  Policies draft uses `ETREAT` the same way. Scarab is on R4B, where the
  purpose goes in `AuditEvent.purposeOfEvent`; R4B publishes no break-glass
  example, so the R5 one is the model.
- **The screen says break-glass is possible.** When a chart is outside
  someone's role, the refusal says more is available by emergency opening,
  as FHIR's example `OperationOutcome/break-the-glass` does (issue code
  `suppressed`, reason `BTG`).
- **PIN again.** Opening asks for the person's PIN, so a phone left signed in
  cannot be used for it. This is ours, by analogy with step-up sign-in for
  risky actions (NIST SP 1800-3 Vol C §2.8).
- **The log entry is written with the opening, or not at all,** except here:
  if the log cannot be written, an emergency opening still goes ahead and the
  failure is shown and flagged. Normal access whose log fails is refused
  (PASS AC §2.6.2.3.1 and its Appendix C on obligations done with the action).
- **It is reported at once and reviewed afterwards.** The VA paper asks for
  immediate notice to the security officer naming the user, the place and
  the patient (EMERG007, §4.1), and a debrief of the clinician after the
  emergency (§3.2 case a); hospitals using Epic send the compliance office a message
  (University of Iowa Epic support pages). Both are central: the person who
  reviews is not on the device where the chart was opened. So in scarab
  openings are reviewed on the main server, not on a phone (Grey 2026-12-13:
  "Most devices are only going to have one user"; on a one-person phone
  nobody else is ever signed in to see it). Each phone's log reaches the
  main server (see "Not in this proposal": the scarab sender); there the
  reviewer sees each opening, naming who, whose chart, when and why, and
  clears it at the end-of-shift handover. Nobody clears their own opening;
  it waits for the security official. Who the reviewer is on the main
  server: Open item 1. Until the sender is built, no one can review an
  opening.

### The log of who looked

- **When:** each time a chart, or a part of a chart, is shown on screen. Not
  every database read (one screen reads many records), and not a list of
  names. RI.1.1.5.1#10 asks for what was viewed, so the entry names the
  section shown (summary, vitals, notes).
- **Searches too.** A search is logged by what was searched for, not by the
  list it returned (E2147 §3.1.18.1). This corrects the earlier draft, which
  logged no lists and so no searches.
- **Shape:** an AuditEvent following IHE BALP `PatientRead`: who, which
  patient, when, which phone, what was shown, and the reason when it was an
  emergency opening. Also, from E2147 §7.1 and PSIM: the person's occupation
  (ISCO-08) and their role in the app, the purpose (treatment, or emergency),
  how they signed in (PIN or PIN plus fingerprint), and when the chart was
  closed. E2147 asks for the time spent on each item; we log open and close
  per screen and say so.
- **Where it lives:** in the same database, written in the same step as the
  read. It is kept on the phone until it can be sent (PASS AC use case AC-4
  allows this).
- **It does not leave the phone today.** Scarab has no sync yet, and fhirant's
  sync deliberately skips AuditEvents (`fhirant_server/lib/src/sync/sync_job.dart`
  line 21, `syncSkippedTypes`: clients may not write them, and copying them
  would loop). So a lost phone takes its log with it, and nobody off the phone
  can review it, which HIPAA's activity review needs (164.308(a)(1)(ii)(D)).
  E2147 also wants the log kept as long as the record. The earlier draft said
  the log synced like the records; that was wrong.

  **How it should leave the phone.** IHE already defines this: the Record
  Audit Event transaction (IHE ITI Supplement "Add RESTful ATNA", Rev 3.6,
  2025-11-25, ITI-20 FHIR Feed, 3.20.4.2 to 3.20.4.5, read 2026-12-06). The phone is the "Secure Application"; the main
  server is the "Audit Record Repository". The phone sends its waiting log
  entries as one batch Bundle of AuditEvent creates (POST only); the server
  "shall validate" each, keeps those it does not discard, and makes them
  searchable (ITI-81). The server answers each entry, and "it is up to the
  client to decide what to do with failures"; ours keeps any entry not
  accepted and sends it again next time. ITI-20 recommends TLS because log
  entries carry patient information, and calls the server's log store "a
  high value target"; fhirant already serves TLS.

  This sits beside fhirant's rule that no client may write an AuditEvent
  (`request_authorization.dart`, "nobody it records may write it"), and does
  not break its purpose: the feed only ever adds. It accepts create, never
  update, patch or delete; it accepts an entry only when its `source.observer`
  is the registered app the device signed in through (the token's
  `client_id`; IHE IUA Rev 2.5, "STX: HTTPS IUA"), so a phone can report
  only its own log; and the server writes its own entry for each entry it
  accepts, as for any create. A
  copy a phone sent is never changed afterwards, so the phone cannot rewrite
  history it has already handed over. Entries stay on the phone until the
  server has accepted them. Work items: the feed endpoint (fhirant, built:
  fhirant pull request 145), the sender (scarab, not built).
- **It reveals who looked at whom,** but every phone already holds the charts
  themselves. The log of restricted records stays restricted (SECURITY-MODEL
  §4.2 rule 3a, settled).
- **Two questions it must answer:** everything one person opened over a
  period, and everyone who opened one patient's chart. The second is also what
  a patient may ask for: E2147 gives the patient their own access log on
  request.
- **Kept separately from the records.** Deleting or merging a patient does not
  delete their access log; log retention is the clinic's rule, as laws on keeping
  activity records differ (ISO/IEC 19941 §8.5, §9.6.2).
- **Can't be changed:** the store already refuses to edit or delete an
  AuditEvent (built 2026-11-25, `SCREEN-SIGN-IN.md`).
- **Who reads it:** the reviewer, on a main-server screen showing each
  emergency opening and who opened which chart, from every phone's log (Grey
  2026-12-13). The phone does not show it. Who the reviewer is, and who
  reviews the reviewer: under HIPAA, the named
  security official (164.308(a)(2)), who is not yet named (hipaa-program).
  SECURITY-MODEL §7.15 raises the same problem for restricted logs.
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
- Negative tests for every role: a request for something the role must not
  see returns nothing, on every route and screen, including ones not built for
  that role (the method of the MITRE FHIR Access Control IG).
- A test that a person removed from the team loses access on a phone the next
  time that phone updates, and a record of how long that took (NIST SP 800-162
  §3.3.1).

## For the restricted-records design (SECURITY-MODEL §7.12)

Out of scope here, but the reading turned these up and §7.12 must answer them:

- **Safety: what the rules and guidelines say** (read 2026-12-05). No source
  read requires a "restricted record exists" banner in so many words, but
  together they settle the design:
  - US law expects restricted information to reach a clinician in an
    emergency. HIPAA lets an agreed restriction be overridden when the
    restricted information is needed for emergency treatment, and the
    receiving clinician must be asked not to pass it on (45 CFR
    164.522(a)(1)(iii)-(iv), eCFR, read verbatim). The substance-use rule
    allows disclosure to medical staff in a real emergency, including a
    declared natural disaster, and requires a record of who received it, who
    gave it, when, and the nature of the emergency (42 CFR 2.51, eCFR, read
    verbatim). Part 2 binds only federally assisted substance-use programmes,
    so for us it is a model for the log, not a duty. Whether HIPAA binds a
    clinic depends on who runs it (see the hipaa-program review).
  - A clinician cannot ask for what they do not know exists. FHIR's own
    example of the reply to a refused read says "additional information may
    be available using the Break-The-Glass Protocol"
    (`OperationOutcome/break-the-glass`). The same pattern was shown by HL7
    and the VA, warning of a drug interaction without naming the drug (HIMSS
    2019).
  - WHO's humanitarian guide gives the survivor the right to decide what goes
    in her record and not to have it disclosed without consent, says records
    let you "alert another provider at later visits", and notes that "some
    health-care facilities use a code or special mark to indicate cases of
    abuse" (WHO, *Clinical management of rape and intimate partner violence
    survivors: developing protocols for use in humanitarian settings*, 2020,
    guiding principles and Part 4 Step 6). In that step, on intimate partner
    violence, it also says health complaints, signs and injuries go in the
    medical record "as you would for any other patient", with her agreement. The UNFPA guidance note on GBV service data (2026, §4.2) asks
    that rape-care records be stored apart from other files, open only to
    authorised staff by role; when consent cannot be had and life or health
    is at imminent risk, share the minimum and record why (Dilemma 1).
  - HL7's retired access-control standard also lets a patient ask that even
    the existence of a record be hidden (PASS AC ACFW-1.4.4.2).
  
  **So:** the marker is the survivor's choice, asked in the consent
  conversation that SECURITY-MODEL §4.2 already requires, because WHO gives
  her the decision over what her record shows. Where she agrees, other phones
  show only "restricted record, ask a protection-role clinician or open in an
  emergency", never the category; the emergency opening fetches the record
  from a protection-role phone over the local network and displays it without
  storing it (SECURITY-MODEL §4.2 rule 2), logs who received it, who holds
  it, when and why (42 CFR 2.51), and reminds the reader not to pass it on
  (164.522(a)(1)(iv)). Medicines and injuries she agrees to have in the
  ordinary record go there, so the ordinary interaction checks see them.
  When she cannot be asked, the marker stays hidden and a designated
  protection-role clinician decides, in writing; a lawful surrogate may decide
  if not the suspected perpetrator (45 CFR 164.502(g)(5)); an adolescent who
  can consent to the care answers herself; a younger child's non-offending
  caregiver decides with the child's assent, and the marker never shows where
  a caregiver can see it. Emergency care meanwhile gets a direct handover from
  the designated clinician (OpenEvidence ruling 2026-12-05, PROCESS-EVIDENCE
  §11). One marker for every restricted category, so it does not name the
  category (Davis §4.5).
  Epic's break-the-glass, as health systems describe it publicly (University
  of Iowa Epic support pages; AMA, *Debunking Regulatory Myths: "Break-the-Glass"
  EHR Functionality*, 2025, read verbatim), asks a user outside the care team
  for a reason and their password again, and alerts the compliance office;
  that is our design. The AMA sheet also says the HIPAA Privacy Rule "does
  not specifically require" break-the-glass, and advises enabling it only for
  patients who asked for a restriction, which matches making the marker the
  survivor's choice.
- **One level.** Davis §4.5 recommends a single "Restricted" label for all
  protected categories.
- **Who may label.** Anyone may mark a record more restricted without reading
  what is restricted; only someone cleared may lower or remove a label. This
  is our conclusion from the Davis model's write-up/read-down rule.
- **Registration sees that a record is restricted, not why.** A restriction's
  reason can itself reveal the diagnosis, and free-text instructions such as
  "do not tell the brother" are what the front desk needs most (HL7 v2.9 ARV
  proposal, 2018).
- **Hiding even the visit.** A patient may ask that even the fact of a visit
  be hidden (PASS AC ACFW-1.4.4.2). That conflicts with the safety marker.

## Settled from the sources (2026-12-05)

These were open questions for Grey; the guidelines answer them.

1. **Nurses and doctors.** Not separate roles. What a person may do comes
   from their own licence and scope of practice: every team member holds a
   current licence for the tasks assigned, and the team leader knows each
   person's scope of practice (WHO, *Classification and Minimum Standards for
   Emergency Medical Teams*, 2021, professional licensing standards 26 and
   28); prescriptions carry the prescriber's name and signature (§5.1.23). So
   scarab keeps one Clinician role and adds two permissions given
   per person, by someone who can add people, from their licence: *sign an order or prescription*, and
   *prescribe controlled medicines*. Anyone in the Clinician role may write an
   order for a named clinician to sign, as a nurse writes a verbal order for
   the physician to countersign (HL7 HACC scenarios SOE-005, POE-017/018;
   RBAC R2 §2, create separate from sign). An emergency never adds the right
   to prescribe: "In no case does this suggest a change in fundamental
   security policies that would allow, for example, persons who would not
   normally possess authorizations to prescribe narcotics to do so" (Davis
   2009, Introduction).
2. **Registration entering orders in a surge.** Yes, for a named clinician
   who is present and calling them out, who signs them; never controlled
   medicines. Four sources describe the same thing: the VA paper's ED case
   where clerks are "deputized" to enter the one doctor's orders, with
   controlled substances still needing the doctor's own credential (Davis
   2009, §3.2 case a); a ward clerk entering and releasing orders during a
   code (HL7 HACC scenario SOE-008); PASS AC §2.3.5; and Yale's HIPAA
   break-glass procedure ("an administrative assistant is entering orders
   during an emergency"). Each such order is logged with both people.
3. **The time limit.** Until sign-out, at most 72 hours (above).
4. **A clinic-wide emergency mode.** Not built. The sources describe it as a
   hospital switching from normal to emergency running: changing the access
   rules, provisioning outside staff fast, notifying authorities, raising
   auditing (Davis 2009, §3 and the Katrina use case; PASS AC use case AC-1;
   NIST SP 1800-3 "dynamic access"). Scarab runs only in emergencies, so its
   ordinary rules are already those: whoever can add people adds arriving
   staff on the phone, registration may enter orders for a present clinician, every read
   is logged. This is our conclusion from those sources, not a source's
   ruling.

5. **The patient opens her own restricted record for this clinician.** Yes,
   as a second way in, separate from the emergency opening. HL7's consent use
   case "Patient provides verbal Privacy Consent at point of service" (HL7
   wiki *Consent Directive Use Cases*, read via the Internet Archive
   2026-12-05; it is the source of PSIM's use case P.12, which originated in
   Canada) runs: the clinician is refused and told more is held back; asks
   the patient what kind of information it is; explains why it is needed;
   the patient agrees out loud; the clinician picks the override reason
   "Patient has provided express Privacy Consent for the temporary
   disclosure"; if the patient set a keyword earlier, she types it herself,
   hidden as she types; the opening is logged. Only that clinician sees it;
   it lasts for a period set by local law and policy, then the record is
   hidden again; the use case says rules are needed on copying what was
   shown. This fits WHO 2020's rule that the survivor decides who sees her
   record. In scarab: the keyword is offered, never required, when the
   restriction is set (PSIM §5.8.1, `keywordDigitalId`, "may be used");
   it is stored like a PIN, never in plain text; the log entry carries the
   consent reason instead of the emergency reason; it lasts until sign-out,
   at most 72 hours, the same limit as an emergency opening (ours: the use
   case leaves the length to local policy); the "do not pass it on" reminder
   is shown as in an emergency opening. The keyword is checked on the
   protection phone that holds the record, since that is where the
   restriction lives (SECURITY-MODEL §4.2).

## Designed, not built

- One identity per person across phones (person id in
  `Practitioner.identifier`, carried to each phone, named in every log entry).
- Each phone's log to the main server (IHE ITI-20 FHIR Feed, add-only, own
  device only): the scarab sender. The fhirant side is built (pull request
  145).
- The patient's keyword and consent opening (settled item 5).

## Open

1. Who reviews emergency openings on the main server, and who reviews that
   person: the HIPAA security official, not yet named.
2. ISO 22600 parts 1-2 (*Privilege management and access control*), where ISO
   puts permissions and policy. No copy found yet (Grey searched, 2026-12-05).
   Second-hand only: its author's 2020 slides to the HL7 Security Work Group
   name four kinds of policy in ISO 22600-2: authorisation, delegation,
   obligation and refrain (Blobel, *Policy Management using ISO DIS 23903,
   ISO 22600, ISO 21298 and HL7 Composite Security and Privacy DAM*, 2020).
   This design has each: roles authorise; registration entering a present
   clinician's orders is delegation; the log is an obligation; "do not pass
   it on" after an emergency opening is a refrain. The standard's own text
   is still to be checked.
