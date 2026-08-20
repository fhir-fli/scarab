# CLAUDE.md

# 🛑🛑🛑 ABSOLUTE RULE #1 — INCREMENTAL OUTPUT — NO EXCEPTIONS — READ THIS FIRST 🛑🛑🛑

## **EVERY SCRIPT WRITES RESULTS TO DISK INCREMENTALLY. EVERY ITERATION. NO EXCEPTIONS. NEVER.**

Violated multiple times; **the user has been furious every single time**. Applies to EVERY script — regardless of runtime, regardless of how "throwaway" it feels. No exceptions.

**If you think "this is just a quick diagnostic, I don't need to write incrementally" — THAT THOUGHT IS THE VIOLATION.** Stop. Open the file. Write incrementally. NOW.

**MANDATORY pattern:**
```python
fh = open(out_path, 'w'); fh.write('header\n')
for item in items:
    result = compute(item)
    fh.write(f'{result}\n'); fh.flush()
    print(f'{item}: {result}', flush=True)
fh.close()
```

**FORBIDDEN:** `results.append(...)` accumulators with a final `json.dumps`; `print()` without `flush=True`; bash pipes that buffer (`| head`, `| tail`, `| tee`, `| grep`); single `>` redirect with no incremental writes; `concurrent.futures` final-collection patterns; importing/running ANY existing script WITHOUT first opening it to check for buffering.

**Before running any existing script: READ IT.** If it buffers, fix it first. No exceptions.

The user has been burned by scripts that ran 11+ minutes, crashed at the end, and left zero output. **Buffered output is data loss waiting to happen.** Apply every time.

---

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Repository Overview

Scarab is a lightweight, cross-platform EHR (Electronic Health Record) built in Dart/Flutter with a FHIR R4 backend. It targets the gap between heavy commercial EHRs (Epic/Cerner) and hard-to-manage open-source systems (OpenMRS). Clinician-first, FHIR-native. Billing is not a current priority (clinical workflows first).

Backend: fhirant (Dart FHIR server with Drift/SQLite, JWT auth). Phase 1 is online-first; Phase 2 adds offline support.

## Key Documents

- **SPEC.md** — Feature specifications with Given/When/Then scenarios. The source of truth for what to build.
- **PLAN.md** — Ordered task breakdown with checkboxes. Update after completing each step.
- **DEVELOPMENT.md** — Development methodology and evidence-based guidance.

## Development Workflow (TDD)

All features are built test-first:
1. Read the relevant feature spec in SPEC.md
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
- Use fakes/mocks for external dependencies (FHIR server, secure storage)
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
- **Routing**: AutoRoute 11.x with code generation (`router.gr.dart`)
- **FHIR**: fhir_r4 + fhir_r4_at_rest (path deps to local packages)
- **Auth**: JWT to fhirant server, stored in flutter_secure_storage

### Structure

```
lib/
├── core/           # Infrastructure (auth, FHIR client, routing, theme)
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
    ├── providers/  # auth_provider, patient_provider, encounter_provider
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
- Empty Bundle from server may have `entry: null` (not empty list) — always use `?? []` when checking
- `MedicationRequest.status` is `MedicationrequestStatus` (note lowercase 'r'), `.intent` is `MedicationRequestIntent`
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
