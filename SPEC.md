# Scarab — Specification

## Vision

Scarab is a lightweight, cross-platform Electronic Health Record (EHR) built with Flutter and FHIR R4. It connects to a fhirant backend (Dart FHIR server with Drift/SQLite and JWT auth).

**Target users:** Clinicians in small practices and resource-limited settings who need a clean, fast, clinician-focused EHR without the overhead of Epic/Cerner or the complexity of OpenMRS.

**Core principles:**
- Clinician-first — optimized for clinical workflows, not administrative tasks
- FHIR-native — FHIR R4 resources are the data model, no intermediate domain layer
- Billing is not a priority — it may come eventually, but clinical workflows come first
- Minimalist design — chunked layout, icon-centered navigation, triadic color scheme [1]
- 1-3 clicks to reach patient data [2]
- Overview with details-on-demand — hierarchical data display, don't overwhelm [12]
- Vertical scrolling only, touch-optimized (min 44x44 dp), minimal animations [1,11]

## Architecture

### Stack
- **UI:** Flutter (cross-platform: Linux, macOS, Windows, Android, iOS, Web)
- **State:** Riverpod 3.x (no codegen — conflicts with AutoRoute generator)
- **Routing:** AutoRoute 11.x with code generation
- **FHIR:** fhir_r4; records in an encrypted store on the device (fhirant_db)
- **Sign-in:** on the device: each person's PIN plus the phone's screen lock unlock the store key
- **Server:** fhirant, reached only by sync (not built yet)

### Data Model
FHIR R4 resources are used directly — no intermediate domain entities. Extensions on FHIR types provide display helpers. Patient lists are stored as FHIR `List` resources in the device store, owned by the signed-in practitioner.

### Folder Structure
```
lib/
├── core/           # Infrastructure (auth, FHIR client, routing, theme)
├── features/       # Clinical modules, each with screens/, providers/, widgets/
└── shared/         # Cross-feature providers, widgets, extensions
test/
├── unit/           # Pure Dart tests (providers, services, extensions, models)
├── widget/         # Widget tests (screens, components)
└── integration/    # Full flow tests
```

## Constraints

- **Design for offline from day one** — data flows must support offline without rewriting (Phase 2 adds full offline; Phase 1 shows connectivity status)
- **Must work on low-end Android** — minimal animations, efficient list rendering, virtual scrolling for large lists
- **No billing features in Phase 1** — clinical workflows only
- **FHIR R4 compliance** — all data stored as valid FHIR resources
- **Test coverage required** — every feature is built test-first (TDD)
- **Accessibility** — WCAG 2.1 AA minimum (color contrast, screen reader support)

## UI Principles (Evidence-Based)

These principles are derived from clinical usability research [1,2,5,12]:

1. **Contextual information at a glance** — patient demographics, phone, key clinical data visible without opening a chart
2. **Customizable columns/fields** — users can hide what they don't need [2]
3. **Smart filtering** — remove empty categories, filter by clinical status [2]
4. **Time-series for trends** — show trending data, not just most recent values [2]
5. **Visual status indicators** — pending tasks, abnormal results, urgency levels [2,5]
6. **No information overload** — limit list display to 20-30 patients before pagination (cognitive overload threshold)

---

## Feature: Sign-in on the device

### Description
Nobody signs in to a server. The records are in an encrypted store on the
phone; its key is locked by the phone's security hardware (which needs the
phone's screen lock at every use) and by each person's PIN. Sources and
limits: `lib/core/security/session.dart`.

### Scenarios

```
Given a phone with no screen lock, or with no security hardware
When the app starts
Then it says why it cannot keep records, and stores nothing

Given a new phone
When the app starts
Then the first person enters their name and chooses a PIN twice
And a PIN among the 2,035 most chosen six-digit PINs is refused

Given a locked app
When a person chooses their name, confirms the phone screen lock and enters the right PIN
Then the store opens at the Patient List Hub, with only that person's lists

Given a wrong PIN
Then the app stays locked and says how many tries are left
And the tenth wrong PIN in a row stops that PIN until a colleague sets a new one

Given a signed-in person
When nobody touches the app for 15 minutes, or 12 hours have passed since sign-in
Then the store closes and the PIN is asked again
```

---

## Feature: Patient List Hub (Post-Login Landing Page)

> **Not designed (2026-11-21).** Built from vendor examples, not measured evidence; the Tinkering landing evidence pass (EVIDENCE §L) and `landing-v6` came later and have not been reconciled with it. See CLAUDE.md "Where a screen comes from".

### Description
The first screen after login. Provides clinicians with organized access to their patients through personal lists, recent patients, and search. This is the primary navigation hub of the application.

Based on research from Epic's "My List" [Epic], OpenMRS 3's patient list management, and EHR usability studies [2,5].

### Concepts

- **My Lists**: User-created, named patient lists. A clinician manually adds/removes patients. Used to organize daily work (e.g., "Monday Clinic", "Follow-ups", "ICU").
- **Recent Patients**: Auto-populated from the clinician's recent chart opens. No manual management needed. Stored locally with timestamps. Max 20 patients, max 30 days retention.
- **Search**: Find any patient by name, MRN, or demographics. Supports search history for repeated queries [7].

### Data Model

Patient lists are stored as FHIR `List` resources:
```json
{
  "resourceType": "List",
  "status": "current",
  "mode": "working",
  "title": "Monday Clinic",
  "code": {
    "coding": [{"system": "http://scarab.dev/list-type", "code": "patient-list"}]
  },
  "source": {"reference": "Practitioner/123"},
  "entry": [
    {"item": {"reference": "Patient/456"}},
    {"item": {"reference": "Patient/789"}}
  ]
}
```

Recent patients are stored locally (shared_preferences or similar) as a list of patient IDs with timestamps.

### Patient Row Display Fields

Each patient row in any list/search/recent context shows [2]:

**Always visible:**
- Name (family, given)
- DOB / age
- Sex
- MRN

**Visible when available (Phase 1):**
- Phone number — critical for callbacks on abnormal results [2]
- Active problem count or top problem — helps prioritization

**Phase 2:**
- Visual status indicators (pending tasks, abnormal results) [2,5]
- Assigned primary care provider
- Customizable column visibility [2]

### Scenarios

#### Viewing Lists

```
Given the user is logged in and has no lists
When the Patient List Hub loads
Then it shows an empty state with "Create your first patient list" prompt
And the search bar is visible at the top
And the "Recent Patients" section is visible (empty if no history)

Given the user has 3 patient lists
When the Patient List Hub loads
Then all 3 list names are visible in a sidebar/tab area
And the first list is selected by default
And its patients are displayed in the main area

Given a list has 5 patients
When the user views that list
Then each patient row shows: name, DOB/age, sex, MRN, phone (if available)
And each row has a tap target to open the patient chart

Given a list has more than 20 patients
When the user views that list
Then patients are loaded with virtual scrolling (not all at once)
```

#### Sorting and Filtering

```
Given a list is displayed
When the user taps the sort control
Then they can sort by: name (A-Z, Z-A), last visit, DOB

Given a list is displayed
When the user taps the filter control
Then they can filter by: sex, has active problems, recently seen
```

#### Creating Lists

```
Given the user is on the Patient List Hub
When the user taps "New List"
Then a dialog/inline editor appears asking for a list name
And the user can type a name and confirm

Given the user confirms a new list name "Tuesday Clinic"
When the list is created
Then a FHIR List resource is POSTed to the server
And "Tuesday Clinic" appears in the list sidebar
And it is selected and shows as empty
```

#### Managing Lists

```
Given a list named "Monday Clinic" exists
When the user long-presses or taps the edit action on the list
Then options appear: Rename, Delete

Given the user chooses to rename a list
When they enter a new name and confirm
Then the FHIR List resource is updated on the server
And the UI reflects the new name

Given the user chooses to delete a list
When they confirm deletion
Then the FHIR List resource is deleted from the server
And the list disappears from the sidebar
And if it was selected, the next list (or empty state) is shown
```

#### Adding/Removing Patients

```
Given the user is viewing a patient list
And they are also viewing search results
When the user taps "Add to list" on a search result patient
Then the patient is added to the current list (FHIR List updated)
And the patient appears in the list immediately

Given a patient is in a list
When the user swipes or taps "Remove" on that patient row
Then the patient is removed from the list (FHIR List updated)
And the row disappears from the list

Given the user is in a patient chart
When they tap "Add to list" (from the chart)
Then a picker shows available lists
And the user can select one or more lists to add the patient to
```

#### Search

```
Given the user types in the search bar
When at least 2 characters are entered
Then a search is performed against the FHIR server
And results appear below the search bar (or in a results area)
And each result shows: name, DOB/age, sex, MRN, phone

Given search results are displayed
When the user taps a result
Then the patient chart opens

Given search results are displayed
And a patient list is currently selected
When the user taps "Add to [current list]" on a result
Then the patient is added to the currently selected list
```

#### Recent Patients

```
Given the user has opened patient charts before
When the "Recent" section is visible
Then it shows the last 20 patients opened, most recent first
And each row shows: name, DOB/age, sex, MRN, last opened time
And entries older than 30 days are automatically removed

Given the user opens a patient chart
When they return to the Patient List Hub
Then that patient appears at the top of the Recent list
```

#### Connectivity Status

```
Given the app is connected to the server
When the Patient List Hub is displayed
Then a subtle "Connected" or last-sync timestamp is shown

Given the server is unreachable
When the user attempts any action
Then a clear error message appears
And the app indicates it cannot reach the server
And previously loaded data remains visible (read-only)
```

### UI Layout (Desktop/Tablet)
```
┌───────────────────────────────────────────────────────────┐
│  [Search bar]                    [Sync: 2m ago] [+ New List]│
├──────────┬────────────────────────────────────────────────┤
│ My Lists │  Monday Clinic                    [Sort ▼] [Filter]│
│──────────│                                                │
│ ● Monday │  Name          DOB      Sex  MRN    Phone      │
│   Clinic │  ──────────────────────────────────────────── │
│ ○ Follow │  Jane Doe      1985-03  F    1234   555-0100   │
│   -ups   │  John Smith    1970-11  M    5678   555-0200   │
│ ○ ICU    │  ...                                           │
│──────────│                                                │
│ Recent   │                                                │
│──────────│                                                │
│ (auto)   │                                                │
└──────────┴────────────────────────────────────────────────┘
```

### UI Layout (Phone)
```
┌────────────────────────┐
│ [Search bar]      [+]  │
│ [My Lists ▼] [Recent]  │  ← tab/dropdown to switch
│ Connected ✓            │
├────────────────────────┤
│ Monday Clinic  [Sort ▼]│  ← current list name
│────────────────────────│
│ Jane Doe            ▶  │
│ 38y · F · 1234         │
│ 555-0100               │
│────────────────────────│
│ John Smith          ▶  │
│ 55y · M · 5678         │
│ 555-0200               │
└────────────────────────┘
```

---

## Feature: Patient Chart (Existing Shell)

> **Not designed (2026-11-21).** These six tabs are the 2026-02-25 scaffold, adopted here unreviewed; no cited source supports splitting the chart into tabs. The patient screen is being redesigned from the Tinkering shell (`main-v3`, `full-clinic-v1`, `visit-v2`). See CLAUDE.md "Where a screen comes from".

### Description
After selecting a patient from any list/search/recent, the patient chart opens with a banner and tabbed navigation. This already exists in the scaffold and needs to be verified/fixed to work correctly.

### Patient Banner
Displays at top of chart: name, DOB/age, sex, MRN, phone. "Add to list" action available from the banner.

### Tabs
1. **Summary** — dashboard of active problems, current meds, allergies, recent vitals
2. **Problems** — condition list with clear active/resolved visual distinction [4]; search-before-add to prevent duplicates; support working diagnoses [12]
3. **Medications** — medication request list with status
4. **Allergies** — allergy/intolerance list, add new
5. **Vitals** — recent observations with time-series trends (not just latest) [2]
6. **Notes** — clinical notes (placeholder for Phase 2; when implemented: primary purpose is communication not billing [13], hybrid narrative+structured, modified SOAP [12])

---

## Future Features (Not Phase 1)

- Smart/criteria-based lists (auto-populated by rules)
- System lists (organization-defined)
- Schedule/appointment integration
- Full offline-first support with sync and conflict resolution [8,11]
- Bluetooth-based data transfer for fully-disconnected settings [8]
- APSO clinical note editor [13]
- SNOMED CT / UMLS terminology search [6]
- Semantic search with synonym expansion [6,7]
- Encounter management
- Sharing lists between clinicians with permissions
- Role-based access control
- Visual prioritization grid (2D abnormality/change display) [5]
- Customizable column visibility [2]
- Billing/claims

---

## Evidence References

1. Diño MJ, et al. Understanding Healthcare Providers' EHR Interface Preferences via Conjoint Analysis. Int J Med Inform. 2023;174:105060.
2. Murphy DR, et al. An Exploration of Barriers, Facilitators, and Suggestions for Improving EHR Inbox-Related Usability. JAMA Netw Open. 2019;2(10):e1912638.
3. Hodge CM, Narus SP. Electronic Problem Lists: A Thematic Analysis. JAMIA. 2018;25(5):603-613.
4. Klappe ES, et al. Correctly Structured Problem Lists Lead to Better Clinical Decision-Making. Int J Med Inform. 2023;180:105264.
5. Pollack AH, Pratt W. Association of Health Record Visualizations With Physicians' Cognitive Load. JAMA Netw Open. 2020;3(1):e1919301.
6. Hanauer DA, et al. Semantically-Based Query Recommendation for EHR Search Engine. J Biomed Inform. 2017;67:1-10.
7. Ruppel H, et al. Assessment of EHR Search Patterns in a Large Integrated Health Care System. JAMA Netw Open. 2020;3(3):e200512.
8. Kenny A, et al. Mobile Health Electronic Data Capture in Fully-Disconnected Settings. BMC Med Inform Decis Mak. 2020;20(1):39.
9. Ruth CJ, et al. An Electronic Data Capture Framework (ConnEDCt). J Med Internet Res. 2020;22(8):e18580.
10. Jayathissa P, et al. FHIR-Based Personal Health Care Mobile Application for LMIC. Stud Health Technol Inform. 2025;328:348-349.
11. Were MC, et al. mUzima Mobile EHR System: Development and Implementation at Scale. J Med Internet Res. 2021;23(12):e26381.
12. O'Donnell HC, Suresh S. Electronic Documentation in Pediatrics. Pediatrics. 2020;146(1).
13. Kuhn T, et al. Clinical Documentation in the 21st Century. Ann Intern Med. 2015;162(4):301-3.
14. Millard PS, et al. Open-Source Point-of-Care EMR for Resource-Limited Settings. BMJ Open. 2012;2(4):e000690.
