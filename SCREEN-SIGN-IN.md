# Screen 1: sign-in (deep dive)

Roadmap stage 1, screen 1 (ROADMAP.md, approved 2026-11-25). Started
2026-11-25. Every line names its source; "unknown" means unknown.

## 1. What this screen has to do

The flows, each a separate path through the screen:

1. First use of a device: make the first account, write down the recovery
   code.
2. Sign in: pick yourself, enter your PIN or password, confirm the phone's
   screen lock; or, if you turned it on, your fingerprint or face alone
   (Grey 2026-11-29, below).
3. Wrong PIN; ten wrong in a row stops that PIN.
4. Idle lock (15 min) and overall limit (12 h), then sign in again.
5. Hand the tablet to a colleague: lock, they sign in.
6. Add a colleague to the device.
7. Reset a colleague's PIN.
8. Forgotten PIN with nobody else on the device: the recovery code.
9. Sign out.
10. Notices: someone used the recovery code or reset your PIN.
11. The phone cannot protect the key (no screen lock): the app refuses.
12. Emergency access to a record the user is not normally allowed to see
    (HL7 TI.1.3.1). Not needed until restricted records exist (bumblebee
    ADR-012, roadmap stage 3); written down now so sign-in does not block
    it later.

## 2. Who uses it, where

- Disaster-relief partner team: a tablet, likely shared, remote consult
  (Grey 2026-10-30). How many clinicians share one tablet: unknown.
  Hardware unknown until December 2026.
- Bumblebee: phones, offline, possibly one per clinician: unknown.
- **Grey, 2026-11-25:** "Devices won't normally be shared, although
  occasionally they may be, but rarely." So the usual case is one
  clinician, one device. Sharing is the exception, and when it happens
  each person still has their own account, so entries carry the right
  name.
- Gloves, sunlight, noise, interruptions: likely in the field; not
  measured.

## 3. Evidence

**How clinicians actually sign in [abstracts read 2026-11-25]:**
- When sign-in is slow, people share sessions and work around it.
  "Dozens of ways workers ingeniously circumvent security rules", from
  interviews and shadowing of "hundreds of medical workers" (Koppel 2015,
  PMID 25676976). In an Australian emergency department, "Time to login
  was relatively long for the needs of the ED", and "Workarounds led to
  users being automatically logged out mid-task" (Baysari 2026, PMID
  41794736; 17 interviews). Nurses used "the physician's login account
  for medication access" (Kweon 2021, PMID 34623339; 50 nurses).
- Faster sign-in reduced shared sessions: proximity cards gave "a
  significant decrease in the self-reported occurrence of shared login
  sessions" (Fontaine 2016, PMID 27318066; 71 and 33 survey responses).
- Size of the delay: single sign-on cut a nurse's reconnect by 20.4 s
  (69.9%) and first-of-shift sign-in by 5.3 s (15.3%) (Gellert 2020,
  PMID 32826515). Gellert's studies are written with the vendor's
  employees (2025 paper, PMID 41333334, declares Imprivata authors), so
  the money figures are not used here.
- Shared sign-on fitted offices, not clinical areas, where "the workflow,
  activities, and physical environment ... create increased security
  vulnerabilities" (Heckle 2011, PMID 21398174).

**What this means for the screen:** these studies are of shared hospital
workstations. Scarab's usual device has one user (Grey, 2026-11-25), so:
- with one account on the device, sign-in opens straight to that person's
  PIN, with no list of names to pick from;
- adding a colleague and switching person stay available but off the main
  path;
- when a device does have more than one account, the signed-in name is
  shown on every screen, since shared use is where the studies found
  borrowed sessions;
- a forgotten PIN usually has no colleague on the device to reset it, so
  the recovery code made at setup is the main way back in.
Time to sign in is measured in the walkthrough.

**Rules [read 2026-11-25 unless marked]:**
- NIST SP 800-63B-4 (pages.nist.gov/800-63-4): PINs at least 6 digits
  SHOULD, blocklist SHOULD, 10 failures then disabled (§3.2.10, read
  2026-11-09); "Verifiers and CSPs SHALL NOT impose other composition
  rules"; "SHALL NOT require subscribers to change passwords
  periodically. However, verifiers SHALL force a change if there is
  evidence that the authenticator has been compromised"; biometrics "SHALL
  only be used as part of multi-factor authentication with a physical
  authenticator" and "An alternative non-biometric authentication option
  SHALL always be provided"; timeouts at AAL3 12 h and 15 min (Grey chose
  these 2026-11-09; settled).
- HIPAA Security Rule: the 2025 proposal that would require multi-factor
  authentication is still only proposed (Federal Register, RIN 0945-AA22:
  one document, "Proposed Rule", 2025-01-06; checked 2026-11-25). Current
  rule: automatic logoff, emergency access procedure, audit controls (45
  CFR 164.312).
- HL7 EHR-S FM 2.1.1 (package read 2026-11-25): sign-in audit (TI.2.1.2.2
  start, .5 end with "how the session ended", .7 denied, .8 break-glass
  with "the rationale"); log "persistent, indelible" (TI.2.2.1); "manage
  password reset as an administrative function" (TI.1.1-08); after an
  administrator sets a password, "update password at the next successful
  logon" (TI.1.1-09); "manage roles (e.g., clinician versus administrator)"
  (TI.1.2-03); "limited feedback" during authentication (TI.1.1-10).
- Field systems: OpenSRP and CommCare send a locked-out worker to their
  supervisor (read 2026-11-09, EMERGENCY-ACCESS.md).

**Where HL7 and NIST disagree, NIST wins** (newer, 2025, and a SHALL NOT):
- HL7 TI.1.1-04/05/06 ask for password reuse periods and "alpha-numeric
  complexity". NIST forbids composition rules and periodic change. We
  follow NIST.
- HL7 TI.2.1.2.3-08 and TI.2.1.2.4-09 say to "capture the new password"
  in the audit log. We record that the PIN changed, never its value.

## 4. What exists, and what is missing

Existing code: `lib/core/security/`, `lib/features/auth/`. It follows the
rules above for what it does; its layout was never designed (CLAUDE.md).

| Need | Source | Now |
|---|---|---|
| PIN 6–12 digits, blocklist | NIST §3.2.10 | built |
| PIN plus phone screen lock (hardware vault) | NIST multi-factor | built |
| PIN (digits, keypad) or password (letters allowed, called a password), the person's choice | Grey 2026-11-29: "We should allow letters, but we shouldn't call it a pin, we should call it a password"; NIST §3.2.10 and §3.1.1.2 (read 2026-11-29): 6 characters minimum, up to 64, code points, NFC, no composition rules, Show button, blocklist (UK NCSC 100,000, `assets/password_blocklist.txt`), own name and app name refused | built 2026-11-29 |
| Fingerprint or face sign-in, on by default, an organisation can turn it off (`--dart-define=SCARAB_BIOMETRICS=false`) | Grey 2026-11-29: "its standard to allow biometrics, and we could allow an organization to turn it off"; NIST §3.2.3 (read 2026-11-29): with the device as the physical factor, a non-biometric way always offered, at most 5 failures in a row | built 2026-11-29: a second Keystore key needing a Class 3 match each use, invalidated when a fingerprint is added; offered only with one person on the phone (the phone accepts any enrolled finger); 5 unmatched tries then the PIN or password; a PIN stopped after 10 wrong removes it too. Not yet tried with a real finger on a phone |
| 10 wrong PINs stop it | NIST §3.2.10 | built |
| 15 min idle, 12 h overall | NIST AAL3, Grey 2026-11-09 | built |
| Recovery code, single use, notified | NIST §4.2 | built (EMERGENCY-ACCESS.md) |
| Audit of sign-in, sign-out (and how it ended), wrong PIN, PIN stopped | HL7 TI.2.1.2.2/.5/.7; HIPAA 164.312(b) | built 2026-11-25 (`sign_in_audit.dart`). Wrong PINs wait in the account list until the store next opens; a session the app never closed is recorded at the next sign-in as "not-recorded" |
| Audit of adding a person, resetting a PIN, giving someone the ability to add people | HL7 TI.1.2-02 | built 2026-11-25 |
| Reset PIN: the person must choose a new one at next sign-in | HL7 TI.1.1-09 | built 2026-11-25 (`ChangePinScreen`) |
| Reset PIN: the person is told, with who did it | NIST §4.2.3 (recovery notice), by analogy | built 2026-11-25 |
| Roles: who may add people and reset PINs | HL7 TI.1.2-03, TI.1.1-08; Grey 2026-11-25 | built 2026-11-25 (as "leads"; no title since 2026-12-14, decision 1). A device made before this has its first account able to add people |
| Who is signed in, visible on every screen | Koppel, Fontaine, Heckle | not designed |
| Quick switch to another person | same | not designed; time unmeasured |
| Audit entries never changed or deleted | HL7 TI.2.2.1 | built 2026-11-25: the store refuses update and delete of an AuditEvent |
| A person just added is not shown older notices | (found while building) | built 2026-11-25 |
| Warning before idle lock | NIST §5.2 "MAY alert the subscriber" | missing |
| Work in progress kept across an idle lock | Baysari 2026 (logged out mid-task) | unknown; to test |
| Works on iPhone (key vault) | Grey 2026-11-25: personal devices; StatCounter | written 2026-11-25, **not built or run** (needs a Mac) |
| Emergency access to restricted records, with reason and after-action list | HL7 TI.1.3.1, TI.2.1.2.8 | stage 3, with restricted records |

## 5. Hazards (for the hazard log)

| Hazard | Cause | Mitigation, design first |
|---|---|---|
| Entries recorded under the wrong clinician | shared session on a shared tablet | quick switch; name always visible; idle lock |
| A colleague resets your PIN and signs in as you | any signed-in person may reset any PIN, unaudited | roles; audit; you are told; new PIN at next sign-in |
| Work lost at idle lock | lock mid-task | warning before lock; keep the draft (to test) |
| Locked out when care is needed | forgotten PIN, PIN stopped | colleague reset; recovery code (built) |
| All records lost | phone's screen lock removed (Android destroys the key) | sync (stage 3); until then written in deployment instructions (EMERGENCY-ACCESS.md) |

## 6. Decisions

Asked one at a time.

1. **Who may add people and reset PINs.** Decided 2026-11-25, Grey: "I
   think that makes sense." Whoever sets up the device is its lead; a lead
   can make others leads; only leads add people or reset PINs; every reset
   is audited, the person is told, and they choose a new PIN at their next
   sign-in. **Renamed 2026-12-14, Grey:** "calling it a lead is confusing";
   on "phone admin": "admin still sounds too much ... I have epic installed
   on my phone, I don't consider myself an admin for it"; then "yes" to no
   title at all. The power is an ability, "Can add people and set PINs";
   a phone with one person shows nothing about it; messages say "Ask
   someone who can add people on this phone to ..." (the-tinkering
   people-v2). The rules above do not change.
2. **Whose device it is.** Grey, 2026-11-25: "Probably personal devices."
   What follows:
   - the clinician is their own device's lead, and keeps their own paper
     recovery code, off the phone;
   - nobody else can wipe the phone. A lost phone is protected by the
     encryption (app PIN plus the phone's hardware key, 10 tries).
     Revoking a lost phone needs a server, so it comes with sync (stage
     3); until then deployment instructions say so;
   - family members may know the phone's unlock. The app's own PIN keeps
     the record closed to them, which is why sign-in asks for both;
   - **iPhones must work in stage 1.** In the US, iOS was 58.35% of mobile
     use in June 2026 (StatCounter, web traffic, not sales). Scarab has no
     iOS key vault yet (`lib/main.dart` refuses iOS), so on an iPhone it
     will not open. Building one needs a Mac with Xcode to compile and
     test; it cannot be built on this Linux machine;
   - already done on Android: app data excluded from backups
     (`allowBackup="false"`) and screenshots and the recent-apps preview
     blocked (`FLAG_SECURE`). The iOS equivalents come with the iOS vault.

## 7. Built 2026-11-25, and its limits

Code: `lib/core/security/sign_in_audit.dart`, `session.dart`,
`account_registry.dart`, `recovery_audit.dart`, `lib/core/fhir/fhir_store.dart`,
`lib/features/auth/screens/sign_in_screens.dart` (People, `ChangePinScreen`).
Messages in all seven languages by `tool/l10n/sign_in_leads_2026_11_25.py`
(non-English drafts by Claude, unreviewed, as the rest of those files).
Tests: `test/unit/core/security/sign_in_audit_test.dart` (15), plus changes
to the session, registry, recovery-flow and every-screen tests. Mutations:
`tool/mutations/sign_in_mutations.py`, results in
`tool/mutations/sign-in-2026-11-25.tsv`.

Found on the emulator and fixed the same day: a person who was not a lead
could still make a new recovery code. That code can set anyone's PIN, and
the lead keeps its paper, so replacing it is now a lead's act too
(`replaceRecoveryCode`; the button is hidden for others).

Emulator check, 2026-11-25 (Android 16 image, debug build with the
emulator keystore allowed): set up as Achieng (shown as Lead), wrote down
the code, added Okello, reset his PIN, locked; Okello entered a wrong PIN
("9 tries left"), then the reset PIN; he was told "Achieng set a new PIN
for Okello", made to choose his own PIN, and saw only "Change my PIN" on
People. The audit entries themselves were checked by the tests, not read
off the device. The notice showed the time as "11/25/2026 23:31": the
date order follows the phone's locale (US English here); that was so
before this work.

Limits:
- Wrong-PIN events wait unencrypted in the account list (no secret in
  them: kind, account, time) until the store next opens. Someone with
  root on the phone could delete them before then.
- How a session ended uses Scarab's own code system: no standard code was
  found (R4B audit sub-types; IHE BALP).
- The HL7 "identity of the location (network address)" is not recorded:
  the device works offline and has no stable address. The source is
  recorded as "Scarab on this device".
- The one-account device already opened straight to its PIN before this
  work; nothing changed there.
- iPhone: the vault is written (`ios/Runner/KeyVault.swift`: a Secure
  Enclave key that needs the iPhone's passcode for each use, removed by
  iOS if the passcode is removed, never backed up) and added to the Xcode
  project, with a cover over the app-switcher snapshot
  (`AppDelegate.swift`). **None of it has been compiled or run**: Swift
  for iOS cannot be built on this Linux machine. It needs a Mac with
  Xcode, then an iPhone, before any use. Apple's wording for the keychain
  settings is to be read and quoted then.
