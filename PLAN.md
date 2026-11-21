# Scarab — Implementation Plan

## Approach
Test-Driven Development (TDD) with agentic coding. For each task:
1. Write failing tests (red)
2. Implement code to pass tests (green)
3. Review, refactor if needed
4. Commit on green
5. Update this plan

## Phase 1: Foundation & Patient List Hub

### Step 0: Project Cleanup & Test Infrastructure ✅
- [x] Set up test directory structure (unit/, widget/, integration/)
- [x] Add test utilities: fakes/mocks for FHIR client, auth service, secure storage, HTTP client
- [x] Add test helpers: common FHIR resource builders (Patient, List, Condition, etc.)
- [x] Add Riverpod test utilities (ProviderContainer setup helpers)
- [x] Verify `flutter test` runs successfully — 6 smoke tests pass
- [x] Fix dependency issues (added mocktail), analysis clean
- [x] Updated CLAUDE.md with FHIR type learnings (FhirString for id, enum constructors, FhirDate.fromString)

### Step 1: Auth — Verify & Test Existing Code ✅
- [x] Unit tests for AuthService — 16 tests (login, register, logout, isFirstUser, storedCredentials, caching, AuthCredentials.fromJson)
- [x] Unit tests for AuthenticatedClient — 6 tests (token injection, 401 handling, Content-Type/Accept headers, no-creds path)
- [x] Unit tests for AuthNotifier — 6 tests (build with/without stored creds, login success/failure, register, logout)
- [x] Widget test for LoginScreen — 6 tests (Sign In/Create First Account titles, form fields, validation, register toggle, error display)
- [x] No bugs found — existing auth code is solid

### Step 2: FHIR Client & Extensions — Verify & Test ✅
- [x] Unit tests for FhirClient — 10 tests (search with/without results, read success/OperationOutcome/fallback message, create, update, delete, FhirClientException toString/operationOutcome)
- [x] Unit tests for PatientDisplay — 9 tests (displayName: official/usual/none/prefix+suffix/text fallback; mrn: found/null/wrong type; birthDateDisplay; genderDisplay: all 5 cases)
- [x] Unit tests for CodeableConceptDisplay — 4 tests (text/coding display/coding code/empty)
- [x] Unit tests for BundleEntries — 4 tests (extract typed/filter by type/empty bundle/no match)
- [x] Found: empty Bundle has `entry: null` not `[]` — documented in CLAUDE.md

### Step 3: Patient List Hub — Data Layer ✅
- [x] PatientListService — 8 tests (fetchLists, createList, renameList, deleteList, addPatient, addDuplicate no-op, removePatient)
  - `lib/core/fhir/patient_list_service.dart`
- [x] RecentPatientsService — 7 tests (empty, add, move-to-top, ordering, max 20, timestamps, 30-day expiry)
  - `lib/core/services/recent_patients_service.dart`
- [x] ConnectivityService — 3 tests (reachable, server error, request throws)
  - `lib/core/services/connectivity_service.dart`
- [x] Riverpod providers — 8 tests
  - `patientListsProvider`, `selectedListIndexProvider`, `recentPatientsProvider`, `patientSearchQueryProvider`, `patientSearchResultsProvider`
  - `lib/shared/providers/patient_list_providers.dart`
- Note: `selectedListPatientsProvider` and `connectivityProvider` deferred to Step 4 (depend on UI wiring)

### Step 4: Patient List Hub — UI ✅
- [x] PatientRow widget — 5 tests (name/DOB/sex/MRN display, phone display, missing phone, onTap, trailing action)
  - `lib/shared/widgets/patient_row.dart`
- [x] PatientListHubScreen — 10 tests (search bar, empty state, list names, patient rows, new list button, create dialog, create confirms, recent section, delete option, rename option)
  - `lib/features/patient_list_hub/screens/patient_list_hub_screen.dart`
- [x] CreateListDialog — `lib/features/patient_list_hub/widgets/create_list_dialog.dart`
- [x] ListOptionsSheet (rename/delete) — `lib/features/patient_list_hub/widgets/list_options_sheet.dart`
- [x] Responsive layout: sidebar+detail (≥800px) / tabs (narrow)
- Deferred to Step 5/6: sort controls, connectivity indicator, server-unreachable graceful degradation, add-to-list from search, remove-from-list swipe

### Step 5: Patient Chart — Verify & Test Existing ✅
- [x] Widget tests for PatientBanner — 4 tests (name, DOB/gender/MRN, avatar, empty patient)
- [x] Unit tests for CurrentPatientNotifier — 4 tests (starts null, select loads patient, select error, clear)
- [x] Unit tests for summary providers — 5 tests (activeProblems with results/empty, currentMedications, allergies, vitals)
- [x] Router updated: initial route → PatientListHubRoute (was PatientListRoute)
- [x] LoginScreen updated: navigates to PatientListHubRoute after login
- [x] AutoRoute code regenerated
- Deferred: banner "Add to list" action, tab navigation widget tests (require full AutoRoute tree), problem list active/resolved distinction

### Step 6: Integration ✅
- [x] Integration test: auth → list hub → select patient → summary providers fire
- [x] Integration test: recent patients tracks opened charts (add, reorder, invalidate)
- [x] Integration test: auth logout clears state
- [x] Integration test: search query triggers results provider
- [x] Full test suite: **132 tests, all passing**
- [x] `dart analyze`: **0 warnings**
- [x] `dart format`: **clean** (37 files formatted)
- Deferred: "Add to list" from patient chart UI, auth expiry redirect (needs AutoRoute integration test), connectivity loss UI

---

## Phase 2: Clinical Features (Future)
- Problems CRUD with search-before-add (prevent duplicates) [3,4]
- Medications CRUD
- Allergies CRUD
- Vitals entry with time-series trends [2]
- Clinical notes (APSO editor, communication-first) [13]
- Full offline-first with sync and conflict resolution [8,11]
- Customizable column visibility [2]
- Visual prioritization grid [5]
- SNOMED CT / UMLS terminology search [6]
- Semantic search with synonym expansion [7]
- List sharing between clinicians with permissions

---

## Status
**Current step:** Phase 3 — protected compartment (ADR-012), after Step 11
**Last updated:** 2026-11-20

## Phase 1.5: Navigation Wiring (Next)

These are wiring tasks — connecting existing pieces, no new features.

### Step 7: Wire Navigation & Patient Resolution ✅
- [x] Tap search result → navigates to patient chart (via AutoRoute)
- [x] Tap list entry → resolves patient reference → navigates to chart
- [x] Back from chart → returns to hub (AutoLeadingButton, already wired)
- [x] Resolve patient references in lists (fetch Patient resources, show names not raw IDs)
  - New `patientByIdProvider` (FutureProvider.family) fetches and caches patients
  - `_ResolvedPatientRow` widget resolves references in list entries, recent patients
- [x] Add-to-list from search results (wire existing button to PatientListService.addPatientToList)
- [x] Track recent patients (call RecentPatientsService.addRecent when chart opens)
  - Wired in PatientShellScreen.initState + invalidates recentPatientsProvider
- [x] Tests: 12 new tests (3 unit, 6 widget, 3 integration)
  - `test/unit/shared/providers/patient_by_id_provider_test.dart`
  - `test/widget/features/patient_list_hub/navigation_wiring_test.dart`
  - `test/integration/navigation_flow_test.dart`

### Step 8: End-to-End Testing Against Fhirant (superseded 2026-11-09)
Scarab no longer reads its data over HTTP (Phase 3, Step 9). A server is
reached only by sync, so this step becomes the sync test (Phase 3).
- [ ] Start fhirant on localhost:8080
- [ ] Run scarab (flutter run -d linux)
- [ ] Test: first-user registration flow
- [ ] Test: login with registered user
- [ ] Test: create patient list, search patients, add to list
- [ ] Test: open patient chart from list, verify data loads
- [ ] Test: back navigation returns to hub with recent patient tracked
- [ ] Fix any bugs found during real testing

---

## Phase 3: One app on the device (decided 2026-10-30, go 2026-11-09)

Scarab is the clinician app; bumblebee becomes its emergency deployment. The
device is a complete system (bumblebee `docs/spec/ARCHITECTURE.md` §1): every
screen reads and writes the store on the device, and a server is reached
only by sync. Screens are designed interface-first from `UI-EVIDENCE.md`.

Proof of the phase: a full visit on a tablet in airplane mode; then
bumblebee's 1,000-visit Cyclone Idai test day reproduces its report from
scarab's records.

### Step 9: The store on the device ✅ (2026-11-09)
- [x] `FhirStore` (`lib/core/fhir/fhir_store.dart`) over fhirant's own
      `FhirAntDb` (git dependency), in the app's process; no HTTP between a
      screen and its data
- [x] Opened before `runApp` (`device_store.dart`): SQLCipher via sqlite3mc,
      a 32-byte random key kept in the platform keystore, the file under the
      documents directory, opened through fhirant_db `openStoreFile`
- [x] Ids made on the device (store-assigned UUID v4; ARCHITECTURE §3 item 1)
- [x] Every provider, service and screen moved off `FhirClient`; the client
      and `fhir_r4_at_rest` removed
- [x] Tests run on a real store in memory, not a mock of it (widget tests
      excepted); filters, sort and count proven by removing each and seeing
      the tests fail
- [x] Checked by hand on Linux: the store file is encrypted and reopens with
      the kept key on a second launch
- Known: with no keystore reachable (a Linux session with no keyring) the
  app waits forever on a blank screen. Android and iOS always have one.

### Step 10: Sign-in on the device ✅
Researched from OWASP MASVS/MASWE, NIST SP 800-63B rev 4, HIPAA 164.312
and the OpenSRP, CommCare and DHIS2 sources; Grey chose the strongest
option (2026-11-09).
- [x] Refuses to run without a phone screen lock, or with the key held in
      software only (`SessionUnavailable`)
- [x] The store key is locked twice: by a hardware Keystore key that needs
      the phone's screen lock for every use (Android, `KeyVault.kt`), and
      by each person's PIN (Argon2id 19 MiB/2/1 → AES-256-GCM, `PinWrap`)
- [x] One account per person (`accounts.json`, outside the store because it
      is read before the store opens); 6–12 digit PIN; the 2,035 most
      chosen 6-digit PINs refused (`assets/pin_blocklist.txt`,
      `tool/pin_blocklist.py`)
- [x] 10 wrong PINs stop the PIN and delete its locked key; a signed-in
      colleague sets a new one. The count is written before each try.
- [x] Locks after 15 minutes idle; PIN again after 12 hours
- [x] No screenshots, blank in recent apps (FLAG_SECURE); no cloud backup
      or device transfer
- [x] The signed-in practitioner owns their lists (`currentPractitionerIdProvider`)
- [x] Server sign-in removed (AuthService, interceptor, guard, login screen)
- [x] Emergency access: saved recovery code per NIST SP 800-63B-4 §4.2.1.1
      (`EMERGENCY-ACCESS.md`, built and checked on the emulator 2026-11-19)
- [ ] iOS vault (Keychain, `kSecAttrAccessibleWhenPasscodeSetThisDeviceOnly`
      + `applicationPassword`): needs a Mac to build. iOS refuses to store
      records until then.
- [ ] Screen lock removed → the vault key is destroyed and the app can only
      say so; no "start over" yet (would erase the unreadable store)

Android minSdk is now 30 (a single key use confirmed by the screen lock).

Tested 2026-11-09 on an Android 16 (API 36) emulator, driven by
`tool/emulator/`: no screen lock → refused; software-only keystore →
refused (the emulator's; a debug build with
`--dart-define=SCARAB_EMULATOR_KEYSTORE=true` accepts it to test the rest);
first account; common PIN refused; the system screen-lock prompt at each
vault use; wrong PIN counted (9 left), dismissed prompt not counted; ten
wrong → stopped, vault entry deleted; a colleague added, signs in, sets a
new PIN, the stopped person signs in with it; screen lock removed → refused,
then re-set → "key is gone"; FLAG_SECURE on the window; store file header
random, vault entry 89 bytes. Found and fixed on the device: the People list
did not refresh, a destroyed key was silently replaced by a new one, and a
vault error left the PIN pad disabled. Not checked on a device: the 15-minute
and 12-hour locks (tested in widget and unit tests), StrongBox (none on the
emulator), Argon2id time on a real low-end phone.

### Step 11: Languages and right-to-left ✅ (2026-11-20)
bumblebee ADR-011 (externalised strings, layout that survives any
language) and ADR-015 (no language is first).
- [x] Every on-screen string is in `lib/l10n/app_*.arb` (gen-l10n, 159
      messages). The sign-in code sends typed messages (`SessionMessage`,
      `PinProblem`); recovery notices are read from the AuditEvent's codes
      (`entity.lifecycle`, dicom-audit-lifecycle), not a stored sentence.
- [x] English, Spanish, Arabic. Spanish and Arabic are DRAFTS written by
      Claude, marked `@@x-review` in their files: a native speaker and a
      clinician must check them before use.
- [x] Language picker, each language in its own name; shown first when
      none of the phone's languages is here; a button on the sign-in and
      People screens. One choice per device (`language.json`).
- [x] The PIN pad and the recovery code stay left to right (Material:
      numbers and keyboards are not mirrored).
- [x] Proofs: no text in screen code (`no_ui_literals_test`); every ARB has
      every message, placeholder and select case (`arb_test`); every screen,
      in every language, at 360×640 and 800×1280, driven through the real
      app, with no overflow and the right direction (`every_screen_test`);
      a fourth language by its file alone (`tool/l10n/add_language_check.sh`,
      in CI).
- [x] Record ids made on the device, random UUIDs that never change
      (ADR-004): pinned by `record_id_test`.
- [x] Found by the tour and fixed: the patient chart could not open (no
      `AutoTabsRouter` above its tabs); closing a chart after the Problems
      and Allergies tabs threw (two buttons with one hero tag); People and
      Recovery buttons took the whole row in Spanish on a phone; the
      summary left out recurrence and relapse from active problems.
- [x] 2026-11-21: French, Haitian Creole, Portuguese (Brazilian), Italian
      and Sicilian, all drafts by Claude. A language Material lacks (ht)
      borrows Material's text from the language its file names in
      `borrowedLanguage` (ht from fr); dates in the notices do
      the same. The add-language check now adds German and Maori.
- [x] 2026-11-21: Haitian Creole has its own text for what Flutter draws
      itself (232 members: Material 159, Cupertino 57, Widgets 16, in
      lib/l10n/flutter_text/), with Kreyòl month and day names on French
      date patterns; keyboard key names and the 24-hour clock stay French.
      Draft by Claude. `flutter_text_test` checks every member against
      Flutter's own English and French classes.
- [x] 2026-11-21: the 24-hour clock everywhere, in every language
      (Grey: healthcare uses 24 hours even in the US). `clinicalClock` in
      both apps; the tour checks it on every screen; `clock_test` bars
      12-hour patterns from lib.
- [x] 2026-11-21: Sicilian removed (Grey: only languages actually written
      in healthcare; Sicilian healthcare is written in Italian).
- [ ] Not done: a Portuguese file for Mozambique and Angola (European
      spelling and words); dates of birth and recorded dates still
      show as ISO; the PIN pad shows Western digits; the AuditEvent agent
      and observer names stay as typed; name order and transliteration wait
      for patient registration; renaming or deleting a list cannot be
      reached on a phone (lists are tabs there, with no long press).

### Then, in order
- [ ] Protected compartment (bumblebee ADR-012): ask Grey first, it
      touches consent
- [ ] Register a patient
- [ ] Search (fuzzy by default, ARCHITECTURE §3 item 5)
- [ ] Vital signs
- [ ] Questionnaires (katydid)
- [ ] Physical exam
- [ ] Assessment and plan, problem-based
- [ ] Consult packet (ADR-016)
- [ ] Drug and lab orders
- [ ] Sync with a server (the old Step 8)

---

## Summary

Phase 1 + 1.5 delivered 179 tests across 7 steps + cleanup:
- Step 0: Test infrastructure (6 tests)
- Step 1: Auth tests (34 tests)
- Step 2: FHIR client & extensions tests (27 tests)
- Step 3: Patient List Hub data layer (27 tests, 3 new services + providers)
- Step 4: Patient List Hub UI (15 tests, hub screen + dialogs)
- Step 5: Patient Chart verification (13 tests, router fix)
- Step 6: Integration (4 tests, end-to-end provider flows)
- Cleanup: +35 tests for pre-existing screens/dialogs/widgets, dead code deletion
- Auth alignment: updated to match fhirant API (firstUser, refresh_token)
- Step 7: Navigation wiring (12 tests, patient resolution + navigation + recent tracking)
