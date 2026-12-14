# Screen: join the main server (deep dive)

Sync plan item S2. Started 2026-12-07. Every line names its source;
"unknown" means unknown.

Words: "the main server" is the fhirant phone or computer that holds the
clinic's records and that every phone syncs with. Screens never say "site"
(Grey 2026-12-08: it reads as a website), and neither does this document,
except where it names code (`SiteSync`) or quotes a source. Nor is there a
"lead" (Grey 2026-12-14: "calling it a lead is confusing"; no title at all):
the person who may join a phone is "someone who can add people on this
phone", which on a phone with one person is that person.

## 1. What this screen has to do

1. Someone who can add people on this phone joins it to the main server:
   scans the QR code the main server shows, and the phone registers itself
   there.
2. The camera is refused.
3. The code is used, expired, or not a main server's code.
4. The main server cannot be reached, or answers with another certificate.
5. Already joined: which main server, and when the phone last reached it (S5).
6. Leaving a main server: its administrator removes the phone on the main
   server's Apps tab (fhirant). Whether Scarab also needs a "leave" here: unknown.

## 2. Who uses it, where

- On the main server: its administrator holds the main server's phone
  (fhirant), taps
  "Add a phone", types the phone's name, and shows the QR code (built,
  fhirant PR #154).
- On the phone: someone who can add people (Grey 2026-12-14 dropped the
  title "lead"; the-tinkering people-v2, join-v2). Joining gives the phone
  every record of the main server, which is device set-up, and Grey decided
  2026-11-25 that only those who set devices up add people ("whoever sets
  up the device is its lead; only leads add people or reset PINs",
  `account_registry.dart`, before the rename). Limiting joining to them is
  derived from that rule; Grey 2026-12-14 kept it ("The workflow is fine").
- Both phones are in the same room: the code is shown, not sent.

## 3. Evidence

**The pattern: ODK.** ODK Central's app-user QR code "contains information
about how to find your ODK Central server" and "how to prove to the server
that the mobile device belongs to a valid App User"
(docs.getodk.org/central-users, read 2026-12-07). In ODK Collect: "When you
first launch Collect, tap on Configure with QR code"; "Position the QR code
in the center of the camera field"; then "Collect will apply the settings
from the code and move you to the Main Menu" (docs.getodk.org/collect-connect,
read 2026-12-07). Later: "Tap the Project icon … Tap Add project … Scan a QR
code or tap Manually add project details" (docs.getodk.org/collect-projects).
ODK says "Settings QR codes generally include confidential information and
should be kept private" (docs.getodk.org/collect-import-export). ODK's pages
do not document error messages or camera permission.

**Camera permission: Android's own guidance** (developer.android.com/
training/permissions/requesting, read 2026-12-07):
- "Ask for a permission in context, when the user starts to interact with
  the feature that requires it."
- Explain first: the system dialog "doesn't say why", so explain "before
  you call requestPermissions()".
- If refused: "gracefully degrade", "Be specific. Don't display a generic
  message", "Don't block the user interface", and "Don't link to system
  settings in an effort to convince the user to change their decision."
- Two refusals and "the user will no longer see the system permissions
  dialog."

**The code** (fhirant, built): 128 random bits, works once, lasts 10
minutes (NIST SP 800-63A-4 §3.8 and §3.9). Too long to type, so there is no
typed fallback for the code itself.

**The scan widget**: PR #27 (one person, one id) already reads a QR code
with `mobile_scanner` ^7.5.0 in a square, centred viewfinder with a stand-in
for tests. The join screen uses the same widget once #27 is merged.

## 4. The screen

Material 3, centred column, maximum width 420, as PR #27's scan screen.

| Part | Shows |
|---|---|
| Title | Join the main server |
| Line | "On the main server: Administration, Apps, Add a phone. Then scan the code it shows." |
| Viewfinder | Square camera view; the camera starts only when this screen opens (Android: in context) |
| While joining | "Joining {main server address}…" |
| Done | "Joined {main server address}." Back to Settings |

Errors, each saying what to do:

| Case | Message |
|---|---|
| Camera refused | "Scarab needs the camera to read the main server's code. Without it this phone cannot join." No settings link (Android guidance) |
| Not a main server's code | Ignored while scanning: the camera may pass other codes |
| Code used or expired (401) | "That code has been used or has run out. Ask for a new one on the main server." |
| Certificate does not match | "The main server answered with a different certificate. Do not join; tell its administrator." |
| Main server unreachable | "Could not reach {main server address}. Check both phones are on the same network." |
| Already registered (400) | "This phone is already registered there. Remove it on the main server's Apps tab, then scan a new code." (the main server's own answer says the same, `device_join.dart`) |

Whether a wrong certificate and an unreachable main server can be told apart from
the error `SiteSync.join` raises (pinned client, `AuditForwarder.pinnedClient`):
unknown until it is tested; if not, one message covers both.

## 5. Where it lives

In a Settings screen, under "Main server", shown to anyone who can add
people on this phone (Grey
2026-12-08: it is changed, not set once, and people who move between
locations connect to different servers). ODK does the same: the server is
changed later through "Reconfigure with QR code in Project Management
settings" (docs.getodk.org/collect-import-export, read 2026-12-07).
Scarab has no Settings screen yet; this is its first entry.

The entry shows the main server the phone is joined to and when it last
reached it (S5). Tapping it opens the scan.

**Moving between main servers: each one gets its own store on the phone.**
Records from one main server never go to another. Two systems built for
workers who move between servers do this:
- ODK Collect keeps each project's forms and filled-in forms in its own
  folder, `projects/<project id>/instances` (`StoragePathProvider.kt`,
  getodk/collect master, read 2026-12-08). The docs give the reason: "An
  enumerator working on different data collection efforts across different
  servers" (docs.getodk.org/collect-projects).
- DHIS2's Android app opens one database per server address and user name
  (`MultiUserDatabaseManager.kt`, dhis2/dhis2-android-sdk, read 2026-12-08:
  "Loads an existing database … or creates a new database", keyed by
  `serverUrl` and `username`).

So in Scarab: choosing another main server opens that server's store
(fhirant_db, encrypted, one file each). Changes not yet sent stay in their
own store and go when the phone is back on that server.

**Records made before a phone joined any main server: a setting on the
main server, default "accept, held for the administrator"** (Grey
2026-12-08: "keep this as a setting that can be changed. Some systems may
allow it, others won't"; default from the OpenEvidence ruling below).

OpenEvidence, 2026-12-08: "Accept the records, but only as quarantined,
visibly labelled, provisionally attributed data. Neither silent merging nor
outright refusal is the safer design." Joining before use stays the
default way to deploy, "but a hard block is not safer for disaster relief."
It found no WHO, HL7 or ONC guidance on records made before enrolment, and
no published incident specific to it. Safeguards it named, which the
"accept" setting builds:
- the first upload after joining is held apart; the administrator accepts
  or refuses it as one batch, and the decision goes in the audit log;
- creates only: an update to, or an identifier clash with, a record the
  server already has is refused;
- each record keeps a permanent mark: made on a phone that had not
  joined, the phone's id, the phone's time, the time received, who
  accepted it;
- the author stays unconfirmed until someone at the clinic confirms them
  in person and links the phone's account to a server account;
- duplicate-patient checks against the clinic's patients, never merged
  automatically;
- a clinician reviews an item before it becomes an active allergy,
  medication, diagnosis or result; until then it shows, labelled;
- the phone's times are its word, not checked.
The other setting, "refuse", is what DHIS2 and CommCare do.

Sources checked (2026-12-08). Kenny 2020 (PMID 32087731, abstract): runs
fully offline collection and names "disaster relief settings". CHEST 2014
(PMID 25144857, full text, Grey's PDF, p. e113S): "the benefit of sending
each patient's important information with him/her during transport
outweighs this risk", and suggestion 13: "store health information when
hospital systems are not available, and be able to rapidly upload and
download clinical information once connections are re-established". ACP
2015 (PMID 25581028, full text, Grey's PDF): "EHR systems must facilitate
the integration of patient-generated data and must maintain the identity
of the source", and "Systems will need to record and manage the provenance
of all data in the clinical record along with the data". All three hold.

OpenEvidence also suggested organisation-issued, signed health-worker
credentials, so a later server can check who wrote a record. Not decided.

- The usual case: a phone joins before it is used. Settled.
- A phone with unsent records from server A joins server B: B gets a new,
  empty store; A's records stay for A. Settled (Grey 2026-12-08).
- A phone used before it joined anything, then joined: open.

What other systems do:
- DHIS2 Android: "The users will need to have access to the internet for
  the first login of each account" (docs.dhis2.org/en/use/android-app/
  android-specific-features.html, "Offline multi-user", read 2026-12-08).
- CommCare: "The first time you log in, you must have internet
  connectivity" (dimagi.atlassian.net, Navigating Your CommCare Mobile App,
  "Logging in as a Mobile User", read 2026-12-08). Offline, a forum answer
  (forum.dimagi.com/t/using-commcare-exclusively-offline/1783, 2015) offers
  Demo Mode, a backup image, or a local server, and says "demo users can't
  restore cases or other persistent data".
- ODK Collect: a server first, on first launch (above).
- Community Health Toolkit: lists "Logging in" among the tasks that need a
  connection (docs.communityhealthtoolkit.org, offline-first, read
  2026-12-08); it does not say whether a first login is required.

What the server can tell: everything in a phone's first upload after it
joins was on the phone before it joined, so that upload can be held for the
administrator to accept or refuse. What it cannot tell: who entered those
records; the phone's accounts were made on the phone, not issued by the
server.

## 6. How it will be proved

- Widget tests with the scanner stand-in: each row of section 4's error
  table, seen failing first.
- One test joins a real in-process fhirant main server through `SiteSync.join`
  with a code made by `POST /admin/device-invitations`.
- On the emulator against a fhirant server on the same machine, then two
  real phones on one Wi-Fi.

## 7. People's accounts and the main server (proposed 2026-12-08)

Today a Scarab account (name, PIN) is made on the phone; the main server
never sees it, and sync signs in as the phone. So the server knows which
phone sent a record, but who wrote it is the phone's word.

What others do and require:
- DHIS2 Android: "The users will need to have access to the internet for
  the first login of each account" (docs.dhis2.org, "Offline multi-user").
  The account is the server's; the phone keeps it for offline sign-in.
- CommCare: "The first time you log in, you must have internet
  connectivity. CommCare will update your phone's information with the
  server." (Navigating Your CommCare Mobile App, "Logging in as a Mobile
  User").
- HIPAA Security Rule, 45 CFR 164.312(a)(2)(i): "Assign a unique name
  and/or number for identifying and tracking user identity"; 164.312(d):
  "Implement procedures to verify that a person or entity seeking access
  to electronic protected health information is the one claimed"
  (law.cornell.edu, read 2026-12-08).
- ACP 2015: "must maintain the identity of the source" (above).

Proposal: each Scarab account is linked once to a server account, by that
person signing in to the main server with their own server password while
the phone can reach it, as DHIS2 and CommCare do for each account's first
sign-in. After that the PIN works offline as now. Someone who can add people may
still add a person offline (disaster use); until that person links, the records they
write carry "author not confirmed", the same mark as records made before
joining.
