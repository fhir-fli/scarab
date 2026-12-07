# Sync plan: every phone and the site server hold the same records

Status: **approved by Grey 2026-12-06; being built.** fhirant: F1 merged
(#148); field stamps, the later save winning (#149); one-scan join (Grey
2026-12-07, branch phone-join).

## What a person sees

The site runs fhirant on one phone, the site server. Every other phone runs
Scarab.

1. **Joining.** Phone A is set up once at the site. It learns the site
   server's address and the fingerprint of its certificate (shown beside
   its address on the server phone), and signs in to the server as itself,
   the same way a phone already sends its access log (fhirant #146).
2. **First copy.** Phone A downloads every record from the server. On a
   929k-record store, server to server, this took 6,091 s (fhirant
   `tool/sync_cost_2026-11-20/RESULTS.md`); a site's store will be far
   smaller, and the phone's time is to be measured.
3. **A save.** A nurse saves a blood pressure on Phone A. It is saved on
   Phone A first, so the screen never waits for the network. Phone A then
   sends it to the server straight away.
4. **Everyone else.** The server saves it and sends the record itself to
   every other phone that is connected (Phone B). Phone B saves it and its
   open screens redraw. No phone waits for a timer.
5. **Same record, two phones.** A nurse on Phone A changes a patient's
   phone number while a clerk on Phone B changes the same patient's
   address. Both changes are kept. If both changed the same field, the
   later save is kept and the other value stays in the record's history.
   Nobody is asked to choose (Grey 2026-11-19).

## When the network drops

- Phone A keeps working on its own copy. Its changes wait on the phone.
- When the network comes back, Phone A sends its waiting changes first,
  then downloads every change made since it last heard from the server.
  This is what Simple, SORMAS and DHIS2 do. A download never overwrites a
  change Phone A has not sent yet: the merge keeps both, by the rule in
  step 5.
- There is no timer. Phone A keeps its connection to the server open and
  listens, in the background too, through a foreground service (the
  notice Android requires), as fhirant's server already does. It catches
  up only on an event: the connection opening again, the app opening, or
  a numbered message arriving with a gap before it (a message sent while
  a phone is disconnected is not kept for it).
- Android may still kill a background app. fhirant measured this on a
  OnePlus (Android 16, `tool/background_survival/RESULTS.md`): plugged in,
  never killed; unplugged and not locked in Recents, killed 5-7 minutes
  later in 3 of 4 runs; locked in Recents, alive in both runs (36 and 69
  minutes). After a kill, the phone catches
  up when it reconnects. Battery cost of an open connection: unmeasured.

## What is not copied

- **Restricted records** (sexual violence). They live on the site server,
  one protection-role backup phone, and the cloud (SECURITY-MODEL §4.2,
  bumblebee, Grey 2026-12-06). The server must not give them to any other
  phone. That needs the records labelled, and the label code is not yet
  chosen: SECURITY-MODEL §3 says only that we intend to use HL7 Data
  Segmentation for Privacy labels. **Until a label is chosen and enforced,
  restricted records must not be entered on a phone that syncs.**
- **Access logs.** Each phone sends its own to the server, kept on the
  phone until the server has it (IHE ITI-20; fhirant #146). Sync leaves
  them alone, as it does now.

## How it is built: reuse fhirant's sync, do not write a second one

Scarab already keeps its records in fhirant's own store (`FhirAntDb`,
`lib/core/fhir/fhir_store.dart`). fhirant already has a working,
measured sync between two stores (`$sync`): it sends what changed, reads
what the other side changed, and merges field by field. It reaches each
side through fhirant's own request handling, and fhirant's app already runs
that handling on a phone with no network port (`DeviceConsole`), which can
start a sync with a token for the other server (`startSync`).

So Scarab runs the same code against its own store. One merge rule, in one
place, already tested both ways. A second sync written for Scarab would be
a second copy of the merge rule, and the two would drift apart.

**Probe, 2026-12-06** (scratch copy of Scarab at `791b72f`, not committed):
Scarab with `fhirant_server` added, both fhirant packages pinned to the same
fhirant commit (`97c61e3`; two different refs of one repository are
refused by pub), resolved; `flutter analyze` found no error in `lib/`
(five errors in three test files, which use `const` choice-type
constructors that fhir_r4 0.15.0 removed; `main` already moved to
fhir_r4 0.15.0 in #28); and `flutter build apk --debug` for arm64 built,
with fhirant's Rust library (`libfhirant_crypto.so`) inside. Not run on a
device.

### fhirant work (needs Grey's go)

| # | Change | Why |
|---|---|---|
| F1 | A phone registered at the site may get a token that reads and writes records (`system/` scopes), not only send its access log | today the device sign-in is used for `system/AuditEvent.c` only (`audit_forwarder.dart`) |
| F2 | Live updates follow HL7's Subscriptions R5 Backport 1.1.0 for R4B: websocket bound by `$get-ws-binding-token`, the changed record inside the message (`full-resource`), every message numbered so a phone sees a gap | today fhirant sends the older R4 bare "ping" (`websocket_subscriptions.dart`); Medplum sends the record the same way |
| F3 | The server serves restricted records only to the backup phone | SECURITY-MODEL §4.2; blocked on the label code |

### Scarab work

| # | Change |
|---|---|
| S1 | Depend on `fhirant_server`, both fhirant packages pinned to one commit |
| S2 | Join screen: site address, certificate fingerprint, the phone's sign-in (reuses fhirant #146's device identity) |
| S3 | Keep the connection open in a foreground service; send after each save; catch up on reconnect, app open, or a gap in message numbers. No timer |
| S4 | Screens watch the store, so a record that arrives redraws them |
| S5 | A line on screen: when the phone last reached the server, and how many changes wait to be sent |

The web build (PR #25, demonstration data only) cannot use fhirant's server
code, which needs `dart:io`; there, sync is left out by a conditional import.

## How it will be proved

Each test is seen failing first. A site server and two phones, in one test
process, each with its own store:

- a record new on each phone reaches the other;
- an edit on one phone reaches the other;
- different fields of one record changed on two phones: both kept;
- the same field changed on two phones: the later save kept, both ways round;
- a delete against an edit: the later kept;
- edits made offline on both phones, then reconnected: nothing lost;
- a download never overwrites a change not yet sent;
- a live message missed while disconnected is caught by the next sync;
- (after F3) a restricted record never reaches a phone that is not the
  backup phone.

Then measured, and the numbers reported: the time from a save on Phone A to
it showing on Phone B, on the emulator against a server in the same
machine; then on two real phones and a server phone on one Wi-Fi.

## Known risk, to measure, not decide now

Every phone holds a full copy. Simple stopped putting a whole district on
each phone when low-end phones slowed past 250 MB; a district of 50,000
patients was 400-500 MB (simple-server `doc/arch/014-region-level-sync.md`).
We will measure Scarab's store size and speed against record count.

## What other groups do (read 2026-12-06)

Every one follows the same pattern: a full or partial copy on each device,
a list of unsent changes, send first, then download what changed since the
last time, and one fixed rule for a clash. They differ in the clash rule:

| Group | Clash rule |
|---|---|
| Android FHIR SDK, Simple | the whole record, newer or chosen side wins |
| SORMAS | field by field; same field: the server wins, logged |
| CommCare | changed fields only, in the order the server received them |
| ODK Central | in the order received; same-time changes flagged for a person |
| CouchDB (CHT) | one whole copy, by a fixed arbitrary rule |
| fhirant `$sync` (ours) | field by field; same field: the later save wins |

No Drift or Dart package was found that merges inside a stored record:
`sqlite_crdt`/`drift_crdt` keep the newer whole row; PowerSync, Couchbase
Lite and SQLite Sync each need their own server.

## OpenEvidence ruling, 2026-12-07

Asked: how offline health record systems settle two devices changing one
record, harm reports, guidelines, a 5-minute clock limit; and how the Red
Cross Red Crescent Health Information System (RCHIS) does it. Answer, in
short (citations are OpenEvidence's; abstracts checked: Clarke 2015, PMID
25095271; Vos 2020, PMID 32698807, whose abstract does not mention record
locking, so that claim is unchecked):

- No study compares clash rules for offline health records, and no
  guideline requires or forbids settling them automatically. FHIR leaves
  the policy to the implementer.
- Per-field later-save-wins is acceptable for single-valued demographic
  and administrative fields. Unsafe in four cases:
  1. lists (allergies, medicines, problems): each entry its own record;
     removal a status change, never a delete;
  2. fields that only make sense together (dose, unit, route,
     frequency): merge as one unit;
  3. "no known allergies" against a new allergy: the positive entry wins
     and is flagged for review;
  4. events and notes (vitals, administrations, free text): append-only;
     duplicates (two records of one dose) need a visible flag.
- A clash on a safety-critical field should leave a visible, non-blocking
  marker that a value was superseded. History alone alerts nobody.
- No harm report is specific to sync overwrites; the hazard class is real
  (Martin 2019: 2,627 health IT incidents, 4% moderate, 1% severe harm).
  A silent overwrite is unlikely to be reported. It belongs in the hazard
  log (DCB0129 / ISO 14971).
- Clock: 5 minutes is generous for drift (50 ppm quartz takes about 69
  days) and right as a gate against wrong settings. But refusing strands
  records on one phone; safer to accept them with a time-quality flag and
  let that device win no clash (Clarke 2015 frames timestamp quality).
  Also: a clock wrong during offline work and fixed before sync passes the
  check; log time elapsed since last server contact. The site server, a
  phone, needs a trusted time source.
- RCHIS: only the 2024 paper (PMID 38589881); it does not describe its
  clash rule, the local server's backup, or the platform beyond Azure. The
  authors or the IFRC are the source. The MSF Ebola paired tablet/paper
  check (85% agreement) is a model for checking sync integrity.

## Decided 2026-12-07 (Grey), from the ruling and other systems

- **Clinical records are decided whole.** Only Patient, Practitioner,
  Organization and Location merge field by field; for every other type the
  later save's whole record is kept, the other kept in history. Built:
  fhirant branch phone-join.
- **Orders are never edited in place.** A change, renewal or stop is a new
  MedicationRequest that replaces the old one (`priorPrescription`; FHIR
  request.html: a replaced request "is no longer in force and should have a
  status of completed or cancelled"). This is OpenMRS's rule, in its source:
  "Cannot edit an existing order, you need to revise it instead"; "Cannot
  stop an order that is already stopped, expired or voided"; "Cannot have
  more than one active order for the same orderable and care setting at
  same time". Two phones changing one order then add records and overwrite
  nothing; two active orders show through the duplicate-order check, as
  they would if two clinicians ordered at once online. No review queue.
  Applies when Scarab builds orders.
- **A phone whose clock is more than 5 minutes ahead is not refused.** Its
  records are kept, their time marked untrusted, and they win no clash.
  Built: fhirant branch phone-join.
- Not yet built: logging time since last contact with the site, to catch a
  clock wrong during offline work and fixed before sync (OpenEvidence).
