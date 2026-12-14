# Build plan: identity across phones, log to the site server, patient keyword

Design and sources: ACCESS-ROLES.md. Each step is its own pull request, gated
by format, analyze and the whole test suite, with a test seen failing first.

## Step 1. One identity per person (scarab)
- `lib/core/security/session.dart` `_newAccount`: the new Practitioner gets
  `identifier` = a random person id, `urn:uuid:...` under `urn:ietf:rfc:3986`
  (R4B Identifier.value). The Practitioner travels with the charts once sync
  exists (fhirant skips only AuditEvent and Subscription), so the licence
  number stays off it. Scarab has no licence field yet; the number comes with
  the sign and prescribe permissions, kept with the account, not in step 1.
  Sign-in data never leaves the phones the person is added to.
- `lib/core/security/sign_in_audit.dart`, `recovery_audit.dart`:
  `agent.who.identifier` = the person id, beside the existing reference.
  `source.observer` today is display text only ("Scarab on this device");
  it gets the device's own id, which step 2 needs.
- Add-person screen (`lib/features/auth/screens/sign_in_screens.dart`): "same
  person as on another phone" takes the person id by QR scan or typing. Needs a
  QR package; none is in `pubspec.yaml` today.
- Search a person's log entries by identifier (`agent:identifier`).
  Opening a chart is not logged yet; that comes with the chart log.
- Proof: tests that two phones' accounts for one person carry one
  identifier, and that every log entry names it.

## Step 2. Log to the site server
- fhirant (worktree only): ITI-20 FHIR Feed endpoint. Batch of AuditEvent
  creates only; refuses update, patch, delete; refuses an entry whose
  `source.observer` is not the sending device; writes its own entry per
  batch. Negative tests for each refusal.
- scarab: a sender that posts waiting entries and keeps any not accepted.
  Scarab has no connection to a site server yet, so this waits on sync.

## Step 3. Patient keyword and consent opening
- Waits on the restricted-record feature itself, which scarab does not have
  yet (no restriction code in `lib/`). Built with it, not before.

## Order
Step 1 now. Step 2's fhirant endpoint can be built now; its scarab sender
waits on sync. Step 3 waits on restricted records.
