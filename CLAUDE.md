# CLAUDE.md

> **Universal rules are in `~/.claude/CLAUDE.md`** — it loads in every session, in
> every directory, so they are not repeated here. Full records: `~/.claude/rule-records/`.
> This file holds project facts only.

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Repository Overview

Scarab is a lightweight, cross-platform EHR (Electronic Health Record) built in Dart/Flutter with a FHIR R4 backend. It targets the gap between heavy commercial EHRs (Epic/Cerner) and hard-to-manage open-source systems (OpenMRS). Clinician-first, FHIR-native. Billing is not a current priority (clinical workflows first).

Data: the store on the device. Scarab reads and writes fhirant's own encrypted store (`fhirant_db`, git dependency) in its own process; a server is reached only by sync. Sign-in still calls a fhirant server until PLAN Step 10.

## Key Documents

- **REBUILD-PLAN.md** — How work is gated (G1 decided, G2 sourced, G3 designed, G4 measured, G5 test-first, G6 reviewed). What to build comes from Grey's decisions and the decided Tinkering designs, never from a document Claude wrote.
- **PLAN.md** — Ordered task breakdown with checkboxes. Update after completing each step.
- **UI-EVIDENCE.md** — Phone interaction evidence. Every screen is designed from it first (Grey, 2026-11-01); section 0 is the rule list.

## Where a screen comes from

A screen is built only from a design that has been decided: a prototype in
`../the-tinkering/prototypes/` that Grey (and John, where it is his thread)
reacted to, checked against `UI-EVIDENCE.md` and the Tinkering evidence, with
the decision logged in `the-tinkering/docs/DESIGN-LOG.md`. The pull request cites that
prototype and log entry. No new workflow or feature is designed on top of a
screen without one (Grey, 2026-11-21: designing on screens with no data, no
evidence and no review "is going to produce wrong code").

Screens on main with no such design (checked 2026-11-21, first commit in
brackets): patient shell and its six tabs, summary, problems, medications,
allergies, vitals, notes, add-problem and add-allergy dialogs (50aa733,
2026-02-25 scaffold); patient list hub, create-list dialog, list-options sheet
(9cb50e9, 2026-03-16, "from Epic/OpenMRS research", which is vendor examples,
not measurement). Sign-in, recovery and the language screen follow security
and language rules (NIST, OWASP, bumblebee ADR-011/015) for what they do; how
they are laid out was not designed either. Until each is redesigned it is
scaffolding: keep it working, build nothing new on it.

## Development Workflow (TDD)

All features are built test-first:
1. Read the decided design: the Tinkering prototype, its DESIGN-LOG entry, and Grey's signed requirements
2. Write failing tests (red) — tests are specs, be descriptive
3. Implement minimal code to pass tests (green)
4. Refactor if needed (keep tests green)
5. Commit on green
6. Update PLAN.md

**Tests are organized as:**
- `test/unit/` — Pure Dart: services, providers, extensions, models
- `test/widget/` — Flutter widget tests: screens, components
- `test/integration/` — Full flow tests

**Test principles:**
- One behavior per test
- Descriptive test names (they serve as documentation)
- Data tests run on a real store in memory (`memoryStore()` in `test/helpers/store_helpers.dart`), not a mock; widget tests may use `MockFhirStore`. Fakes/mocks for secure storage and HTTP
- Keep tests fast — no real network calls in unit/widget tests

## Commands

```bash
# Install dependencies
flutter pub get

# Run code generators (AutoRoute)
dart run build_runner build --delete-conflicting-outputs

# Analyze code
dart analyze

# Format code
dart format .

# Run tests
flutter test

# Run a single test file
flutter test test/specific_test.dart
```

## Architecture

### Stack
- **State management**: Riverpod 3.x (without codegen — riverpod_generator conflicts with auto_route_generator)
- **Routing**: AutoRoute 11.x with code generation (`router.gr.dart`). Kept over go_router (Grey 2026-12-09): go_router had 7 major versions in 2023 (pub.dev version list), its README calls it "feature-complete" (bug fixes only), and its 3 open P1 issues in flutter/flutter (label "p: go_router", 2026-12-09) are crashes or a race on back navigation (two on Android system back, one of them in a shell route; one on iOS swipe-back)
- **FHIR**: fhir_r4 from pub.dev; `FhirStore` (`lib/core/fhir/fhir_store.dart`) over fhirant_db's `FhirAntDb`, opened in `main.dart` and given to the app by overriding `fhirStoreProvider`
- **Sign-in**: on the device only (`lib/core/security/`): per-person PIN + the phone's screen lock lock the store key; `sessionProvider` opens and closes the store. No server sign-in.

### Structure

```
lib/
├── core/           # Infrastructure (security/sign-in, FHIR store, routing, theme)
├── features/       # Clinical modules, each with screens/, providers/, widgets/
│   ├── auth/
│   ├── patient_list/
│   ├── patient_summary/
│   ├── problems/
│   ├── medications/
│   ├── allergies/
│   ├── vitals/
│   └── notes/
└── shared/         # Cross-feature providers, widgets, extensions
    ├── providers/  # store_provider, patient_provider, patient_list_providers
    └── widgets/    # patient_banner, resource_list, coding_display, fhir_date_display
```

### Key Design Decisions

1. **FHIR resources ARE the data model** — no intermediate domain layer. Providers expose FHIR resources directly to widgets.
2. **Feature-based folders** — each clinical module is self-contained with screens/providers/widgets.
3. **PatientShellScreen** — wraps all patient-scoped routes with banner + tab navigation. Responsive: NavigationBar (narrow) / NavigationRail (wide ≥800px).

### FHIR R4 API Patterns

- Primitive values: use `.valueString` (not `.value`) on `FhirString`, `FhirCode`, `FhirDate`, `FhirDateTime`, `FhirId`, `FhirDecimal`, `FhirUri`, etc.
- Constructing dates: `FhirDate.fromString('2024-01-01')`, `FhirDateTime.fromDateTime(DateTime.now())` — no unnamed constructor for dates
- Enum types (e.g. `AdministrativeGender`, `BundleType`, `ListStatus`, `ListMode`): factory constructors take `String?`, e.g. `AdministrativeGender('male')`, `BundleType('searchset')`
- Resource `id` field is `FhirString?` (not `FhirId`) — use `FhirString(id)`
- `Condition.subject` is `required Reference` (not nullable)
- `OperationOutcomeIssue` severity/code use `IssueSeverity('error')` and `IssueType('not-found')` (not `FhirCode`)
- `MedicationRequest.status` is `MedicationRequestStatus` (the lowercase-r `MedicationrequestStatus` is deprecated since fhir_r4 0.7.0), `.intent` is `MedicationRequestIntent`
- `Observation.status` is `ObservationStatus`
- `AllergyIntolerance.patient` is `required Reference`
- Riverpod 3.x `Override` type is not publicly exported — use `List<dynamic>` with `.cast()` in test helpers
- Polymorphic fields: `value[x]` → `valueString`, `valueBoolean`, etc. with common `valueX` accessor
- `CodeableConcept` display: use the `display` extension from `fhir_extensions.dart`
- Bundle results: use `bundle.resources<T>()` extension

### Riverpod 3.x Patterns

- `StateProvider` is removed — use `NotifierProvider` + `Notifier` subclass with explicit mutation methods
- `Notifier.state` setter is `@protected` — expose `void update(T value)` methods instead
- `AsyncValue<T>.value` replaces old `.valueOrNull`

## Code Style

Uses `very_good_analysis` with overrides:
- `public_member_api_docs`: disabled
- `avoid_positional_boolean_parameters`: disabled
- `always_put_required_named_parameters_first`: disabled
- `avoid_catches_without_on_clauses`: disabled
- Generated files (`*.g.dart`, `*.gr.dart`) excluded from analysis

## Context Hygiene

- **One step per session.** Each PLAN.md step should be a fresh Claude session. Use `/clear` between steps.
- **Compact early.** Run `/compact` before reaching 50% context usage — don't wait for degradation.
- **Fresh-context reviews.** After completing a step, use `/review` in a new session (not the one that wrote the code).
- **Load only what you need.** Don't read files speculatively. Read the specific files relevant to the current task.

## Custom Commands

- `/review` — Staff-engineer code review against project conventions
- `/phase-gate` — Verify current step is complete (tests pass, plan updated, no loose ends)
- `/update-plan` — Update PLAN.md with completed work and test counts
- `/new-step` — Load context and plan for the next step (no code, planning only)

## Parent Monorepo

This repo lives alongside other FHIR packages at `/home/grey/dev/fhir/`. See the parent `CLAUDE.md` at `/home/grey/dev/fhir/CLAUDE.md` for broader context on the FHIR package ecosystem.
