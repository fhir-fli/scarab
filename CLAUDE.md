# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Repository Overview

Scarab is a lightweight, cross-platform EHR (Electronic Health Record) built in Dart/Flutter with a FHIR R4 backend. It targets the gap between heavy commercial EHRs (Epic/Cerner) and hard-to-manage open-source systems (OpenMRS). Clinician-first, FHIR-native, zero billing focus.

Backend: fhirant (Dart FHIR server with Drift/SQLite, JWT auth). Phase 1 is online-first; Phase 2 adds offline support.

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
- Constructing datetimes: `FhirDateTime.fromDateTime(DateTime.now())` — no unnamed constructor
- Enum types (e.g. `AllergyIntoleranceCriticality`): are `FhirCodeEnum` subclasses, use `.valueString` for display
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

## Parent Monorepo

This repo lives alongside other FHIR packages at `/home/grey/dev/fhir/`. See the parent `CLAUDE.md` at `/home/grey/dev/fhir/CLAUDE.md` for broader context on the FHIR package ecosystem.
