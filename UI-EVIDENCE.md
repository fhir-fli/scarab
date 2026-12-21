# UI-EVIDENCE — how people use a phone, and what that means for scarab

Grey, 2026-11-01: every screen is designed from the interface first, from
evidence. Phones have different rules from desktops. This file collects the
phone evidence. It does not repeat the clinical-screen evidence already in
`../the-tinkering/docs/EVIDENCE.md` (labs, orders, worklists, alerts, early
warning scores) or `../bumblebee/docs/research/EVIDENCE.md` (field capture,
CommCare vs DHIS2, validation, voice). Read those too.

Grades: **[STRONG]** controlled, quantified, replicated · **[MODERATE]** one
good study, or a consensus standard · **[WEAK]** observational or preference ·
**[NORMATIVE]** a platform or accessibility rule (a rule, not a result) ·
**[UNVERIFIED]** not yet read at the source.

Every entry says where it was read. Sources downloaded for reading are not
committed; the citation is enough to fetch them again.

---

## 0. What this means for every scarab screen (summary of 1–13)

Each line cites the section that supports it. A line marked *gap* has no
measured basis yet and becomes a test.

1. **Targets about 10 mm** for routine controls. By the dp definition
   (1 dp = 1/160 inch) that is about 60–64 dp (derived); real phones render
   dp up to 20% off (2.1), so check with a ruler on the target devices.
   Whole rows and boxes tappable; spaced apart (Android ≥ 8 dp, Apple
   ~12 pt padding). Platform minimums (48 dp / 44 pt) are floors, not
   targets. (1.1, 1.2, 2.1, 13) Gloves: bigger still, size unknown, *gap*
   (3).
2. **Most-used and sequential controls in the middle and lower middle**,
   reachable without a grip change; nothing essential in the top corner
   opposite the hand; no assumption of right-handedness. (2.1, 2.2)
3. **Nothing irreversible next to anything routine.** Undo for local
   changes; a specific confirmation (names the patient and the item) only
   where undo is impossible. (2.1, 9)
4. **Select, don't type.** Visible choices (chips, segmented controls, short
   lists), not drop-downs; type-ahead for long lists; common items one tap.
   Free text always available, never required. (5.1, 3.2, 8, 10)
5. **Numbers by kind.** Vital signs: start from a sensible value and step,
   value shown large as it changes; keypad available. Doses: preset from the
   formulary first; when keyed, malformed keystrokes refused as typed, no
   trailing zero, always a leading zero, value echoed large with its unit.
   Unusual but valid values flagged, never blocked. (5.2)
6. **Dark text on light background**, high contrast, humanist sans, colour
   never the only signal. Dark mode optional, not default. (4.1, 4.2)
7. **Survives interruption.** Every entry saved as made; survives lock,
   app switch and process death; a cold glance shows patient, step and
   what is entered; one tap back to unfinished work. (7)
8. **4–5 always-visible destinations at most**, icon plus text label;
   shallow hierarchy. (6, 10)
9. **Works at 200% system text** without clipping. (11)
10. **Enter once.** Nothing a clinician enters is asked for again anywhere.
    (12)
11. **Measure it.** First-day error rate per field, taps and time per visit,
    in gloves, walking, in sun, at 200% text, on a cheap phone. Targets to
    beat: 4.2% field error on phone forms (10.1), 1.6% instrumented (bumblebee
    W.7). Hoober's rule: test on the real device, in the real place. (2.1)

### Gaps that only our own testing can close
- Target size in nitrile, wet and double gloves (3.1).
- Error rates on a phone in direct sun (4.2).
- Night use and dark adaptation (4.3).
- One question per screen vs several, on touchscreens with large targets,
  for these users (10.1 vs bumblebee W.6).
- Stepper vs keypad for vital signs on a phone with a thumb (5.2 used a
  mouse).

---

## 1. Touch target size

### 1.1 Parhi, Karlson, Bederson 2006 — thumb, one hand [MODERATE]

"Target Size Study for One-Handed Thumb Use on Small Touchscreen Devices."
MobileHCI 2006, pp. 203–210, doi:10.1145/1152215.1152260. Read in full from
microsoft.com/en-us/research/wp-content/uploads/2006/01/parhi-mobileHCI06.pdf.

- 20 right-handed participants (17 male), age 19–42, computer science
  department. HP iPAQ, 8.9 cm screen, standing, right thumb only.
- Single taps (buttons, checkboxes): targets 3.8–11.5 mm. Errors fell as
  targets grew. No significant error difference between 9.6 and 11.5 mm. Speed
  kept improving even between those two.
- Taps in sequence (4-digit codes on a keypad, 0 mm gaps): 5.8–13.4 mm. 5.8 mm
  keys gave significantly more errors than ≥ 9.6 mm. Error rates were higher
  for sequences than for single taps at every size.
- 95% of taps on a 9.6 mm target fell inside a 9.1 × 8.9 mm box.
- Recommendation: **at least 9.2 mm for single taps, 9.6 mm for number or
  text entry.**
- Comfort was highest in the centre of the screen and lowest on the left edge
  and the bottom-right corner (right-handed). Taps in the right column landed
  right of centre, so the authors say targets on the thumb side should run to
  the screen edge.
- Limits: a 2006 PDA, not a modern phone grip; standing still, not walking;
  young, technical, mostly male users; no gloves.

**For scarab:** keypads for vitals and doses are "taps in sequence". They need
the bigger number, and the platform minimums below are smaller than it.

### 1.2 Platform and accessibility minimums [NORMATIVE]

| Source (read 2026-11-01) | Minimum | Notes |
|---|---|---|
| WCAG 2.2 SC 2.5.8 Target Size (Minimum), Level AA — w3.org/WAI/WCAG22/Understanding/target-size-minimum | 24 × 24 CSS px | Smaller passes if a 24 px circle on each target touches no other target. Exceptions: inline text links, browser-default controls, "essential" layouts (map pins). The page says to aim for 2.5.5 on important controls. |
| WCAG 2.2 SC 2.5.5 Target Size (Enhanced), Level AAA — …/target-size-enhanced | 44 × 44 CSS px | Larger still is recommended when the control is used often, **cannot easily be undone**, sits near the screen edge, or is **part of a sequential task**. |
| Android Accessibility Help, "Touch target size" — support.google.com/accessibility/android/answer/7101858 | 48 × 48 dp, 8 dp apart | Says 48 dp is "about 9mm" and that 7–10 mm is the recommended range. The touch area may be bigger than the drawn icon. |
| Android developer guide, "Make apps more accessible" | 48 × 48 dp | "Larger is even better." |
| Apple Human Interface Guidelines, Accessibility (JSON of the page) | iOS default 44 × 44 pt, minimum 28 × 28 pt | ~12 pt padding around bezelled controls, ~24 pt around unbezelled ones. Spacing "as important as size". |
| Flutter SDK (local, `material/constants.dart`, `cupertino/constants.dart`, `theme_data.dart`) | `kMinInteractiveDimension` 48; Cupertino 44 | `MaterialTapTargetSize.padded` is the default on Android and iOS; **`shrinkWrap` on Linux, macOS, Windows**. A desktop build of scarab gets smaller targets by default. |

**Physical sizes, derived, not measured:** Android defines 1 dp = 1/160 inch
(developer.android.com/training/multiscreen/screendensities), so 48 dp is
7.6 mm by definition. Google's help page says "about 9mm". Real size varies
with the device's density bucket. Apple's 44 pt is roughly 7 mm on current
iPhones (derived from published pixel densities; not measured).

**The gap that matters:** both platform minimums (about 7–8 mm) are **smaller
than Parhi's 9.2 / 9.6 mm** for one thumb. They are floors for general apps.
WCAG's own text names the two conditions that describe clinical entry: hard
to undo, and sequential.

---

## 2. How people hold a phone, and where they tap well

### 2.1 Hoober — field observation, 2013 and 2017 [WEAK–MODERATE]

Steven Hoober, practitioner research published on UXmatters, not peer
reviewed. Read in full: "How Do Users Really Hold Mobile Devices?" (Feb 2013)
and "Design for Fingers, Touch, and People", Parts 1–3 (Mar, May, Jul 2017).
Graded down because methods and raw data are only partly published. Graded
up because the counts are large and he corrected his own earlier work.

2013, 1,333 observations in public (streets, buses, airports, cafes), 780 of
them touching the screen:
- One hand 49%, cradled (held in two, tapped with one) 36%, two thumbs 15%.
- One-handed: right thumb 67%, left 33%. Cradled in the left hand 79%.
- Portrait for 90% of two-handed use.
- One-handed use went with doing something else: carrying bags, holding a
  rail, opening doors, **holding babies**.
- People switched grip constantly, without noticing.

2017, after 651 more observations in schools, offices and homes, plus his
own tap-logging tests. **He says his 2013 column is outdated and is quoted
too much.** What he now holds:
- 75% touch with one thumb, but fewer than half hold with one hand; 36%
  cradle; 10% hold in one hand and tap with a finger of the other. **When
  typing, 41% switch to two hands and two thumbs.**
- **The popular "thumb zone" charts are wrong.** People do not tap only at the
  bottom; the back button in the top corner is often the most-used control.
- People look at and tap **the centre** of the screen. Most taps fell in about
  the middle half of the screen, on every handheld, even large tablets.
  People scroll content to the middle before reading or tapping it.
- 95% of taps fall within **7 mm at the centre, about 12 mm at the corners**.
  Rows tapped near the edge should be at least 9–10 mm tall.
- Carrying a bag in the other hand widened the spread in the far corner to
  **over 30 mm**.
- Fingers hide what they tap. Feedback must show around the finger.
- Phone cases and curved screen edges make the outer edge hard to reach;
  edge gestures fail.
- dp and pt do not map reliably to millimetres; a 7 mm button can render 5–9
  mm. His rule: **design everything about 20% larger** than the minimum.
- Never put an action that cannot be undone next to anything used routinely.
- The whole row or box is the target, not just the word or icon.
- Visible controls only; no hidden gestures. Three kinds cover about 95% of
  his apps: a row with an arrow (go deeper), underlined text (more info in
  place), a button (submit or change state).
- Leave space at the bottom of forms so the last field can be scrolled up to
  the middle.

**For scarab:** clinicians are the people Hoober describes as holding
something in the other hand: a child, a chart, a stethoscope, gloves on.
Primary content and the most-used actions go in the middle of the screen.
Anything that cannot be undone (sign, send, discharge, delete) is set apart
from routine controls. Test on real phones, in cases, in real places.

### 2.2 Le, Mayer, Bader, Henze 2018 — how much a thumb reaches [MODERATE]

"Fingers' Range and Comfortable Area for One-Handed Smartphone Interaction
Beyond the Touchscreen." CHI 2018, paper 31, doi:10.1145/3173574.3173605.
Read in full from the LMU Munich publication server.

- 16 right-handed participants (7 female), age 19–30. Motion capture.
  Four real phones, 12.2 to 15.9 cm tall. One hand, portrait, own grip.
- The thumb's comfortable area (reachable without changing grip or losing
  stability) was **33.6–41.9 cm², mean 36.4**, and **did not grow with phone
  size** (r = −.30, p = .70).
- Derived, not stated in the paper: against the whole front of the phone
  (76.6 → 132.2 cm²), that is about 44% on the smallest phone and **about 26%
  on the largest**. The share of a phone one thumb can comfortably reach
  shrinks as phones get bigger.
- The top-left corner (right hand) could not be reached at all without a grip
  change, and the gap grew with phone size.
- People hold bigger phones higher.
- Limits: right-handed only; young students; no gloves; back-of-device
  focus for the other fingers.

### 2.3 Bergstrom-Lehtovirta and Oulasvirta 2014 [UNVERIFIED beyond the abstract]

"Modeling the Functional Area of the Thumb on Mobile Touchscreen Surfaces."
CHI 2014, pp. 1991–2000. Full text not found open; abstract read on the
University of Copenhagen research portal. A model predicts the thumb's reach
from screen size, hand size and where the index finger sits on the back.
Fitted to 20 participants. Le 2018 cites it as fitting the thumb's maximum
reach to a curve with R² = .958.

**For scarab, sections 2.1–2.3 together:** on a modern phone one thumb
reaches about a quarter to a half of the front without shifting grip. Hoober
shows people shift grip all the time to get the rest. So the rule is not
"everything at the bottom". It is: what is used most and in sequence (number
keypads, the next-field action, save) sits where the thumb reaches without a
grip change; what is used rarely can sit at the top; nothing depends on the
top corner opposite the hand. Hand preference is not knowable in advance
(a third of one-handed users used the left thumb), so layouts must not
assume a right hand.

---

## 3. Gloves and protective equipment

### 3.1 What the search found: no measured study of medical gloves on phones

Searched 2026-11-01:
- PubMed `glove*[tiab] AND touchscreen*[tiab]` → 4; `glove*[tiab] AND (touch
  screen OR touch-screen)` → 4; `gloved[tiab] AND smartphone*[tiab]` → 1. All
  9 abstracts read: conductive textiles, gesture gloves, a tremor study using
  a stimulation glove. **None measures tapping in medical gloves.**
- Web searches on two more axes (ergonomics journals; "protective gloves"
  touchscreen button size): vendor pages and studies of other settings only.
  A fighter-cockpit touchscreen study (METU) found 12.7 mm buttons with
  2.54 mm gaps best for time and workload, **bare-handed**, and names gloves
  as untested. A 1992 DTIC report on gloved push buttons is about physical
  buttons. Neither is read in full.
- So the gap bumblebee recorded (NF8) is still a gap for measured numbers.
  "Unknown" is the honest entry for the size gloves need. The nearest real
  clinical case is below.

### 3.2 Ebola treatment centres, 2014–15 — the closest real case [WEAK]

Two field reports, both read in full from PubMed Central.

**Oza S, et al. "Development and Deployment of the OpenMRS-Ebola Electronic
Health Record System for an Ebola Treatment Center in Sierra Leone." J Med
Internet Res 2017;19(8):e294, PMC5583502.** Kerry Town, Sierra Leone.
- PPE caused "overheating, impaired visibility, and poor dexterity".
- Developers tested **in dishwashing gloves and tinted goggles** to mimic the
  red zone.
- Red-zone tablet design: **portrait, because users found one-handed holding
  easier**; high contrast; large buttons and text; little information per
  screen; **as little number and text typing as possible**; shortcuts for
  common entries. Some clinicians preferred a capacitive stylus over a gloved
  finger.
- Drug ordering: **the 20 most common drugs made up over 90% of orders** and
  were offered as one-tap choices, with type-ahead search for the rest.
- Symptoms: after several designs, **"a single-page button-only form"**.
- Use: 112 registrations, 569 prescriptions, 971 administrations.
  97.2% (553/569) of electronic prescriptions matched the paper record.
  No post-use survey (centre closed). No timing or error study of the
  interface.

**Jobanputra K, et al. "Electronic medical records in humanitarian
emergencies – the development of an Ebola clinical information and patient
management system." F1000Research 2016;5:1477, PMC5357025.** MSF with Google,
Magburaka, Sierra Leone.
- Requirement: rapid entry in PPE, **"large buttons, no swipe-screen
  features"**.
- Before the tablet, clinicians in PPE **shouted data over the fence** to be
  written on clean paper.
- 83 paired paper/tablet records, 22 items each: kappa 0.62 (moderate to
  good agreement). Took 7 months against a planned 6 weeks; arrived as cases
  fell.
- A reviewer notes the aim (save time in PPE) was never quantified.

**For scarab:** no number exists for how big targets must be in gloves.
Both teams independently chose large buttons, no swipes, little typing, one
page of buttons for symptoms, and one-tap common drugs. Until someone
measures it, scarab should (a) start above Parhi's 9.6 mm for anything used
in gloves, (b) test in nitrile gloves, wet gloves, double gloves and goggles,
as the Kerry Town team did, and (c) record the error rates. That test would
itself be new data.

---

## 4. Light, sunlight and night

### 4.1 Dark text on a light background reads better, in light and dark rooms [STRONG]

A consistent series from Düsseldorf and MIT, abstracts read on PubMed
2026-11-01 (search: display polarity AND reading/legibility/proofreading, 57
hits, the 8 on topic read):
- Buchner & Baumgartner, *Ergonomics* 2007;50(7):1036: proofreading better
  with dark-on-light, **whether the room was dark or lit**, and colour
  contrast (red on green) did not make up for low brightness contrast.
- Buchner, Mayr, Brandt, *Ergonomics* 2009;52(7):882: the advantage
  **disappears when overall screen brightness is equalised**. It comes from
  the brighter screen, not from polarity itself.
- Piepenbrock et al., *Ergonomics* 2013;56(7):1116: holds for older adults
  too. Recommended "independent of observer's age".
- Piepenbrock et al., *Ergonomics* 2014;57(11):1670: smaller pupils with
  dark-on-light, which fits the brightness explanation.
- Piepenbrock et al., *Hum Factors* 2014;56(5):942: the advantage **grows as
  text gets smaller** (8–14 pt). "Especially with small font sizes, negative
  polarity displays should be avoided."
- Dobres, Chahine, Reimer, *Appl Ergon* 2017;60:68 (glance reading, as when
  driving): **light-on-dark in a dark room was the worst condition** for
  reading a word quickly and correctly. In bright light all conditions were
  similar.
- Dobres et al., *Ergonomics* 2016;59(10):1377: dark-on-light more legible at
  a glance; a humanist typeface more legible than a square one, and the gap
  widened with age.
- Against: Sengsoon & Intaruk, *IJERPH* 2025;22(4):609, 30 women on tablets:
  no difference in reported visual fatigue; differences in flicker-fusion
  and dry-eye scores; the authors lean toward dark mode for comfort. One
  small study measuring comfort, not reading accuracy.

**For scarab:** the default is dark text on a light background, at high
brightness. Dark mode can be offered but is not the default, and never for
small text with numbers that matter (doses, vitals). Use a humanist sans
typeface. Clinicians glance at a screen between tasks, which is the
condition the MIT studies tested.

### 4.2 Sunlight [WEAK]

- Lin & Kuo, *Percept Mot Skills* 2011;113(1):215: 33 students rated mobile
  screen image quality at 1,500 lux (office) and 7,000 lux (simulated
  outdoors). The authors conclude 7,000 lux "is not suitable" for mobile
  screens. Direct sun is far brighter than 7,000 lux.
- No study found that measures task errors on a phone in direct sun
  (PubMed: sunlight/outdoor/ambient light AND smartphone/mobile display AND
  legibility/readability/contrast, 12 hits, titles all read, none on this).
- What follows from 4.1 without a direct study: in sunlight the screen's
  own contrast collapses, so the defences are the ones that already help
  indoors: high luminance contrast (WCAG 4.5:1 is the floor for text,
  per the Apple page cited in 1.2), dark-on-light, larger text, and
  **never colour alone** to carry meaning (the 2007 study: colour contrast
  did not replace brightness contrast).

### 4.3 Night and dark adaptation [GAP]

Bumblebee's requirement NF8 asks for night use "without destroying dark
adaptation". PubMed (dark adaptation AND display/screen/cockpit/red light
AND night/scotopic, 44 hits, all titles read) found retinal-disease and
animal studies only; **nothing on how a phone screen at night affects a
clinician's dark adaptation.** 4.1 says a dark theme makes text harder to
read in a dark room. So the two goals pull apart, and the trade-off is
unmeasured. Recorded, not resolved: if a night mode is built, it is a
dimmed light theme or a tested alternative, and its reading errors are
measured.

---

## 5. Typing and number entry

### 5.1 Typing on a phone is slower and leaves twice the errors [STRONG]

Palin K, Feit AM, Kim S, Kristensson PO, Oulasvirta A. "How do People Type on
Mobile Devices? Observations from a Study with 37,000 Volunteers."
MobileHCI 2019. Read from userinterfaces.aalto.fi/typing37k.
- 37,370 volunteers copying English sentences on their own phones.
- **36.2 words per minute.** The paper says this is "about 15 WPM slower"
  than desktop keyboards measured the same way (Dhakal et al. 2018, not read
  here), so roughly 51 on desktop (derived).
- **Uncorrected errors 2.34% on mobile vs 1.17% on desktop.** Backspacing
  was lower on mobile; the authors suggest correcting costs more there.
- Two thumbs 38.0 WPM; right thumb alone 30.2; left thumb alone 30.8.
- Age 10–19: 39.6 WPM; age 50–59: **26.3**.
- People who never type in English: **25.6 WPM**, against 37.8 for native
  speakers. Desktop touch-typing training made no difference on phones.
- Autocorrect went with faster typing (r = 0.24); word prediction with
  slower.
- Limits: volunteers from a typing-test website (self-selected, likely
  faster than average); copying text is easier than composing it; English
  only.

**For scarab:** every field a clinician must type takes about 40% longer
than on a laptop (derived: 51 / 36.2) and leaves twice the uncorrected errors, worse for
older users and for anyone typing outside their first language — which is
most of scarab's likely users. This is the measured basis for bumblebee's
"capture is selection, not typing" and the Ebola teams' "limit text and
number entry". Free text stays available (bumblebee's bound, §R.8) but is
never required for a routine visit.

### 5.2 Number entry: keypads are fast and hide their worst errors [MODERATE]

**Oladimeji P, Thimbleby H, Cox A. "Number Entry Interfaces and their
Effects on Error Detection." INTERACT 2011, LNCS 6949.** Read in full
(dl.ifip.org). 22 participants (18 analysed), 100 numbers each, 0–10 with a
decimal point, on-screen copies of two infusion pumps, with a mouse, eye
tracking, and four planted key bounces.
- Keypad (Graseby 500 layout) vs up/down keys (Alaris GP layout).
- **Undetected errors: keypad 3.61, up/down 1.56 per person** (p < .001).
  Planted key bounces missed: 1.72 vs 0.28.
- **Keypad was five times faster: 1.65 s vs 8.2 s per number.**
- On the keypad people looked at the keys (271 s) rather than the display
  (26 s). On up/down they watched the display.
- Errors that only the keypad produced were the dangerous ones: **28 missing
  decimal points, mean change 260.8**; missing digits, mean change 3.4.
  Up/down produced more small errors (wrong digit, transposed digits).
- Mean distance from the intended value: **keypad 70.9, up/down 0.93**.
- Limits: mouse on a desktop, not a finger on a phone; lay participants;
  transcription only.

**Thimbleby H, Cairns P. "Reducing number entry errors: solving a widespread,
serious problem." J R Soc Interface 2010;7(51):1429–39, PMC2935596.** Read
from PubMed Central.
- Many devices and programs silently accept malformed numbers (two decimal
  points, a trailing point) and turn them into some value without warning.
- Proposal: **block any keystroke that would make a number break the ISMP
  rules**, and say why, instead of parsing it.
- By simulation (Monte Carlo, exhaustive, and symbolic analysis, no human
  participants): blocking **roughly halves the chance of an out-by-10
  error**, whatever the underlying miskeying rate.
- Display: a large decimal point and smaller digits after it, to cut
  misreading.
- Device logs record what the device understood, not what was keyed, so
  real-world keying error rates are unknown.

**ISMP rules reproduced in that paper [NORMATIVE]:** no trailing zero
(1.0 mg read as 10 mg); always a leading zero (0.5 mg, never .5 mg); commas
or words for large doses (100,000 units or 100 thousand units).

Oladimeji, Thimbleby, Cox. "A Performance Review of Number Entry Interfaces."
INTERACT 2013, LNCS 8117: compared five styles with infusion-therapy
numbers. **[UNVERIFIED]**: full text not retrieved, so results unknown.

**For scarab:** the safest number entry depends on the number.
- Vital signs have a narrow plausible range and change slowly. A control
  that starts at a sensible value (or the last value) and moves by steps
  shows the number as it changes, as the up/down pumps did. Fast entry by
  keypad stays available.
- Doses: pick a preset dose from the formulary where possible (the Ebola
  team's "20 drugs cover 90%" pattern). When typed, the keypad blocks
  malformed numbers as they are keyed (Thimbleby), never shows a trailing
  zero, always shows a leading zero, and echoes the value large, with the
  unit, where the eye will see it.
- This sits alongside bumblebee's "never hard-block care" (W.7). Blocking a
  malformed keystroke is not blocking care: the number cannot mean anything
  yet. A plausible but unusual value is allowed and flagged, not blocked.

---

## 6. Navigation

### 6.1 Hidden menus are used less and make tasks harder [MODERATE]

Nielsen Norman Group, with WhatUsersDo: "Hamburger Menus and Hidden
Navigation Hurt UX Metrics" and "Beyond the Hamburger: What Makes Navigation
Discoverable on Mobile" (Pernice, Budiu, 2016). Read 2026-11-01 on
nngroup.com. Quantitative, 179 participants, 6 live websites, phone and
desktop. Not peer reviewed.
- On phones, navigation was used in **57% of tasks when hidden, 86% when
  partly visible** (mixed-effects logistic regression, significant).
- Content found without falling back to search dropped by **more than 20%**
  when navigation was hidden. Rated difficulty rose 21% against visible
  navigation (pooled phone and desktop). Tasks took longer.
- "The hamburger menu is not so universal that everyone knows it or
  immediately looks for it."
- Their guidance: show the navigation if there are only **4–5 top-level
  choices**; give it a larger footprint; keep it on screen.
- Limits: shopping and news websites, not a clinical app; fully visible
  navigation was not tested on phones.

Hoober (2.1) says the same from observation: more than four items on a
bottom bar "is just asking for trouble" (five on the largest phones).

**For scarab:** scarab's patient screen today has **6 bottom tabs**
(Summary, Problems, Meds, Allergies, Vitals, Notes:
`lib/features/patient_summary/screens/patient_shell_screen.dart:41`). That
is over the 4–5 limit both sources give. The redesign keeps the few things
used every visit always on screen and puts the rest one step away, with
labels as well as icons.

---

## 7. Interruption and divided attention

### 7.1 Westbrook 2010 — interruptions raise clinical error [STRONG]

Westbrook JI, Woods A, Rob MI, Dunsmuir WT, Day RO. "Association of
interruptions with an increased risk and severity of medication
administration errors." Arch Intern Med 2010;170(8):683–90, PMID 20421552.
Abstract read on PubMed.
- 98 nurses, 4,271 administrations, 720 patients, 505 hours of direct
  observation, two Sydney teaching hospitals.
- Interruptions in **53.1%** of administrations.
- **Each interruption: +12.1% procedural failures, +12.7% clinical errors.**
- Clinical error rate 25.3% with no interruption, **38.9% with three**.
  Risk of a major error 2.3% with none, **4.7% with four**.
- **Experience did not protect** against clinical errors.

### 7.2 Oulasvirta et al. 2005 — attention on a phone comes in bursts [MODERATE]

Oulasvirta A, Tamminen S, Roto V, Kuorelahti J. "Interaction in 4-Second
Bursts: The Fragmented Nature of Attentional Resources in Mobile HCI."
CHI 2005, pp. 919–928. Read from interruptions.net.
- 28 participants (age 20–26 and 41–47), web search on a phone along a set
  route through nine Helsinki settings, filmed with head cameras.
- Unbroken attention to the phone: **8–16 s in the lab and a café, under
  6 s on an escalator or busy street.** Over three-fold between extremes.
- Attention switched away about 8 times per page load on a busy street,
  under once in the lab.
- People coped by glancing in brief samples and by putting off the phone
  task when the setting demanded it.
- Limits: 2005 phones, slow page loads as the measured window; streets, not
  wards.

**For scarab, 7.1–7.2:** a clinician using scarab is interrupted about half
the time and can give the screen a few seconds at a go. So:
- Every screen must make sense from a cold glance: patient, step, and what
  has been entered so far always visible.
- Nothing is lost on interruption. Every entry saves as it is made, and
  survives the phone locking, the app being switched away, and Android
  killing the process.
- One screen asks for one decision at a time where the decision is
  separable, but shows enough on one page to recheck (bumblebee W.6: CHWs
  preferred several fields per screen so they could recheck). The two
  findings are compatible: one *decision* per step, with the context it
  needs visible.
- Return to an unfinished entry is one tap, and the app says what is
  unfinished.

---

## 8. Forms

### 8.1 Seckler et al. 2014 — 20 form guidelines, tested together [MODERATE, desktop]

Seckler M, Heinz S, Bargas-Avila JA, Opwis K, Tuch AN. "Designing Usable Web
Forms – Empirical Evaluation of Web Form Improvement Guidelines." CHI 2014,
doi:10.1145/2556288.2557265. Read from research.google.com/pubs/archive/42513.pdf.
- 65 participants, eye tracking, three real newspaper sign-up forms against
  versions rewritten to the 20 guidelines of Bargas-Avila et al.
- Completion time fell **25%, 33% and 18%** (two significant, d ≈ 1.0).
  Fewer forms needed more than one submit. Fewer eye movements. Higher
  satisfaction.
- Users' biggest problems were the two guidelines experts had rated lower:
  **say the required format in advance (13)** and **put error messages where
  they are seen, saying how to fix them (17)**.
- **It was a desktop study.** The guidelines are not phone-specific.

The guidelines that carry over to a phone, and what scarab does with each:

| # | Guideline (abridged) | scarab |
|---|---|---|
| 3 | As short as possible; ask nothing unnecessary | Every field must earn its place against a clinical use. |
| 5 | Labels above fields | Phone width forces this anyway. |
| 6 | One column, one question per row | Same. |
| 8 | Bounded choices where a value can be mistyped | Bumblebee's "selection, not typing". |
| 10 | Radio buttons up to four options; drop-down above that | **Not on a phone.** A drop-down hides choices and costs two taps (open, pick). Show the choices (chips, segmented control, a short list) when they fit; type-ahead search when they do not (the Ebola drug list). |
| 13 | State the format before entry | Units and expected format shown at the field, not in an error afterwards. |
| 15 | Never clear what was entered after an error | Same, and see 7 (interruption). |
| 16 | Errors shown after submit, all together | **Conflicts** with entry-time blocking of malformed numbers (5.2). Resolved by kind: a keystroke that cannot form a number is refused as typed; everything else is checked at the end and never blocks saving. |
| 17 | Errors visible at a glance, saying how to fix | Colour **plus** icon **plus** words (4.1: colour alone fails). |
| 18 | Disable submit after one press | Prevents duplicate records on a slow device. |
| 20 | No reset button | No control that erases a visit's entries sits near save. |

---

## 9. Confirm or undo

- **Repeated warnings stop being seen.** Kirwan CB, et al. "Repetition of
  Computer Security Warnings Results in Differential Repetition Suppression
  Effects as Revealed With Functional MRI." Front Psychol 2020;11:528079,
  PMID 33364992 (abstract read). Brain response to warnings fell linearly
  with each repeat, as for neutral images, while mind-wandering activity
  rose. [MODERATE, mechanism; Google-funded]
- The clinical version is in `../the-tinkering/docs/EVIDENCE.md` §K.3:
  drug-alert override rates around 90%, unchanged for years. Not repeated
  here.
- **No controlled study comparing undo with confirmation dialogs was found**
  (PubMed: habituation AND warning/dialog/alert AND computer/software/
  security/user interface, 4 hits, 1 on topic; one web search, which found
  practitioner opinion and Dix, INTERACT 1997, on undo's own risks). The
  preference for undo is expert consensus, not a measured result.
- Undo is not always possible: anything already sent to another system
  (a synced record, a referral, a message) cannot be taken back.

**For scarab:** a confirmation dialog shown on every save will be tapped
through. So: undo for anything local and reversible (a deleted entry, a
changed value), shown at once. A confirmation step only where undo is
impossible (send, sign, transfer to another device), and that step shows
the specific thing being sent (patient name, drug, dose), not "Are you
sure?". Destructive and outbound controls sit apart from routine ones (2.1).

---

## 10. Literacy, language and first-time users

### 10.1 Medhi et al. 2011 — novice and low-literacy users on phones [MODERATE]

Medhi I, Patnaik S, Brunskill E, Gautama SNN, Thies W, Toyama K. "Designing
Mobile Interfaces for Novice and Low-Literacy Users." ACM TOCHI
2011;18(1):2, doi:10.1145/1959022.1959024. Read in full (Microsoft Research
copy).
- Field study: **90 low-literacy users in India, Kenya, the Philippines and
  South Africa.** 56 of 90 could not at first use hierarchical menus; all 40
  who did not own phones failed. 48 did not understand scroll bars. 45 had
  trouble with soft keys whose meaning changed by screen.
- Banking task, 58 non-literate and semi-literate users: text interface 0%
  completed, spoken dialog 72%, **graphical interface 100%**.
- **Health task, 13 literate health workers and hospital staff** entering a
  tuberculosis follow-up (temperature, weight, pulse, cough grade, seven
  yes/no symptoms): **error rate 4.2% with phone forms, 4.5% with SMS,
  0.45% with a live operator.** About one entry in twenty was wrong on the
  forms.
- Their form had already been through a 3-day design session with 22 health
  workers. That session moved it to mixed English/Hindi labels (some medical
  terms are clearer in English) and replaced a multi-select checklist with
  separate yes/no questions.
- Recommendations: graphical cues; voice support; local language in text and
  audio; **few levels of hierarchy; no free-text input; no menus that need
  scrolling; few context-dependent soft keys**; human trainers in the loop.
- Limits: 2009–10 keypad phones, not touchscreens. The 4.2% comes from 13
  people.

**For scarab:**
- The 4.2% error rate for trained, literate health workers on a well-tested
  phone form is the number to beat, not 0%. Bumblebee's Kenny figures (W.7:
  1.6% overall, falling from 2.3% to 0.6% over 45 days) are the same order.
  Scarab measures its own rate the same way.
- Every icon has a text label (icons alone fail first-time users; text
  alone fails low-literacy users). Labels come from the deployment's
  language, and clinical terms may stay in the language staff use for them.
- Navigation stays shallow. A yes/no per symptom beat a checklist for these
  users; whether that holds on a touchscreen with large targets is
  untested, and bumblebee W.6 found CHWs preferred density for recheck.
  Both go in the first user test as alternatives, measured on errors.
- The voice and live-operator results support bumblebee §X (dictation)
  and the remote-consult idea: speaking to a person was ten times more
  accurate than filling a form.

---

## 11. Text size settings [NORMATIVE]

- WCAG 2.2 SC 1.4.4 Resize Text (AA): text can be enlarged **to 200% without
  loss of content or function**. Clipping, truncating or hiding text at 200%
  is a listed failure (F69). Read at w3.org/WAI/WCAG22/Understanding/resize-text.
- Android 14 and later scale fonts **up to 200%**, non-linearly (large text
  grows less). developer.android.com/about/versions/14/features.
- Apple HIG: let people enlarge text by at least 200%; iOS default body
  17 pt, minimum 11 pt (page in 1.2).
- Flutter caps Material navigation-bar labels at 1.3× text scale
  (`_kMaxLabelTextScaleFactor`, `material/navigation_bar.dart`).

Older clinicians and anyone reading in poor light will turn text up.
**For scarab:** every screen is tested at 200% system text, phone width, and
nothing clips. Numbers that carry dose or vital-sign meaning never truncate.

---

## 12. Reviews of health-worker phone apps

Searched PubMed 2026-11-01 (systematic/scoping review AND usability AND
health worker/clinician/nurse AND mobile/mHealth/smartphone/tablet): 78
hits, all titles read, 2 on topic, abstracts read.

- **Charoensilpchai C, Lkhagvajav Z, Turner AM. "Mobile health (mHealth)
  applications for community health workers in low- and middle-income
  countries: A scoping review." Int J Med Inform 2026;218:106531.** 30
  studies, 2013–2025. 25 of 30 apps were offline-first; **29 of 30 lacked
  full interoperability** with national systems. Digital protocols raised
  clinical confidence, but brought **double data entry** and managerial
  monitoring. Few studies from Latin America.
- **Glanville D, Hutchinson A, Khaw D. "Handheld Computer Devices to Support
  Clinical Decision-making in Acute Nursing Practice." J Med Internet Res
  2023;25:e39987.** 28 studies of 2,309 screened, moderate-to-high risk of
  bias, "a dearth of high-level evidence".

**For scarab:** the reviews add little on screen design; they confirm that
the field has few controlled interface studies, so scarab's own measured
tests will be among the few. The design lesson they do carry is that **double
entry is the commonest complaint**: anything a clinician enters once must
flow to every report and system that needs it (bumblebee's "nobody documents
twice"; FHIR is how it flows).

---

## 13. Walking

**Schildbach B, Rukzio E. "Investigating Selection and Reading Performance
on a Mobile Phone while Walking." MobileHCI 2010, pp. 93–102,
doi:10.1145/1851600.1851619.** Read from uni-ulm.de. [MODERATE]
- 16 participants (8 female), one thumb, standing vs walking a real route.
- Walking: target selection **31% slower, 23% more errors**, task load +24%.
- Targets 20% larger (8.18 mm) helped significantly; **40% larger (9.50 mm)
  almost fully cancelled the walking penalty.** The standard 6.74 mm (iPhone
  of the time) gave up to 23% errors in their data.
- Reading speed fell 19% while walking. Bigger text (+20%, +40%) did not
  help, because it meant more scrolling.

**For scarab:** 9.5 mm, the size that cancelled walking, matches Parhi's
9.2–9.6 mm for one thumb standing still. Rounds and outreach are done on
foot. That makes about 9.5–10 mm the working floor for routine controls,
not the platform minimum of 7–8 mm (1.2), and more for gloves (3).


---

## 14. Add a person and find a person: what widely used apps do

Grey, 2026-12-17: learn from apps used millions of times, not from one
example. Read 2026-12-17. App observations are **[WEAK]** (what a team
shipped, not a measured result); guides are **[NORMATIVE]**; Baymard and
NN/g are **[MODERATE]** (usability testing, participant counts not stated).

Sources:
- **Google Contacts** 4.93 list (Pixel 7) and 4.62 "Create contact" form
  (Android 36 emulator), read with uiautomator; 4.93's form not opened
  because it first asks which account to sync to.
- **Simple** (simpledotorg/simple-android, `screen_manual_patient_entry.xml`)
  and **OpenMRS 3** (esm-patient-registration-app), source read 2026-12-16.
- **DHIS2 Android Capture**: docs.dhis2.org/en/use/android-app/program-features.html
  and the Tracker learner's guide.
- **Community Health Toolkit**: docs.communityhealthtoolkit.org/design/best-practices/
  and /design/interface/components/ (form text read via a summary; check
  wording before quoting).
- **Google Open Health Stack**, "Design guidelines for data capture":
  developers.google.com/open-health-stack/design/data-capture-guideline
  (read in full).
- **Material 3**: m3.material.io components/text-fields, dialogs (full-screen
  dialog), lists and search guidelines, rendered in headless Brave and read.
- **Apple HIG**: text-fields, entering-data, modality, lists-and-tables,
  searching, rendered the same way.
- **Samsung Contacts**: samsung.com/us/support/answer/ANS00080368 ("Add a new
  contact", "Edit a contact").
- **iPhone Contacts**: support.apple.com/guide/iphone/iph3e0ca2db (iOS 27).
- **WhatsApp**: faq.whatsapp.com/5472030609512325 (Android).
- **CommCare**: dimagi.atlassian.net/wiki/x/binKfw ("Registration From the
  Case List").
- **Baymard**: required-optional-form-fields, avoid-multi-column-forms,
  address-line-2, mobile-form-usability-single-input-fields.
- **NN/g**: web-form-design (cites Seckler 2014, see 8.1), form-design-placeholders.
- The help pages of iPhone Contacts and WhatsApp say only "enter details,
  tap Done/Save"; how their forms are laid out is not written down. *gap*,
  needs screenshots of the apps.

| Question | What they do | Majority |
|---|---|---|
| Search before adding | DHIS2: "you first must search to see if they exist"; search button turns into Add. CommCare: a link to the registration form "will always appear in the case list", also under a search. Simple and OpenMRS search first. Google Contacts: search bar on top, add button separate. M3: search bar "at the top of the content". iPhone Contacts (iOS 27): search field at the bottom of the list. | Search first; offer "add" from a search that found nothing (scarab does this: patients-v15). |
| Fields shown at first | Google Contacts: first, last, company, phone; email, birthday, address, label behind full-width "Add ..." buttons. Samsung: "Add phone number", "Add email"; "View more" for "dates, groups, relationships". Apple: "Present a text field only when necessary". Baymard: hiding a rarely used field behind a link tested well, and the link alone told users it was optional. NN/g: at most 1–2 optional fields, labelled. | Show what is needed; put rarely used optional fields behind "Add ..." buttons. |
| One column | Baymard: two-column forms "never recommended"; 2–3 boxes on one line only for one value (date, name). OHS, CHT, NN/g agree. | One column; day/month/year may share a line. |
| Box width on a phone | Google Contacts: every box from x 132 to 948 px (297 dp at 440 dpi), and the "Add email/birthday/address/label" buttons on the same two edges; "Add phone" is a short text link under the phone box (emulator, 2026-12-17). Simple: every box `match_parent`; age and birth date share one row by weight 0.6 : 1, filling it. OpenMRS 3: sex and birth blocks full width on a phone, half width only on desktop (`halfWidthInDesktopView` in the sex and birth components). M3 text fields: "For compact breakpoints, text fields can span the full width of the display"; not on large screens. Apple: "match the size of a text field to the quantity of anticipated text" but "use consistent widths to create a more organized layout". GOV.UK sizes each box to its answer (what Scarab copied first: names 224, phone 224, date boxes 72/88), which left four different right edges. | Every box and button shares the form's edges on a phone; boxes on one row split it evenly. |
| Labels | M3: "Every text field should have a label"; it "moves from the middle of the text field to the top" when selected; outlined fields suit forms with many fields. Apple: placeholder disappears, so a separate label helps. OHS: label "moves from the middle of the text field to the top". Google Contacts the same. NN/g: floating labels beat placeholders, but labels above the box are best if there is room. CHT: no hint text inside boxes. | Label inside the box that floats up (Android platform default); never hint text as the only label. |
| Optional vs required | Baymard: mark both; marking only optional caused 32% to hit an error. CHT and OHS: mark optional when most are required. M3: asterisk on required fields, explained once at the top. | Mark optional fields "(optional)"; say "required" in the error. |
| Few choices | CHT: stack radio buttons in one column; dropdown only from 7 options. OHS: radios, dropdown above ~10. OpenMRS: 4 sex radios stacked. | Stacked radios for 3–6 options (scarab's sex choice). |
| Birth date | OHS: type the date, no calendar for birth dates; an "unknown birth date" checkbox. Simple: age OR date on one line. OpenMRS: "Date of birth known?" then estimated years/months. | Typed date; an age when the date is unknown. |
| Errors | OHS: show an error right after the field, not first at submit; colour, icon and words. Apple: "verify values as soon as people enter them". M3 full-screen dialog: errors "inline where they occur"; "Show all errors on the page at once"; error icon "strongly recommended". DHIS2: on save, lists missing fields and marks their sections. | Say what is wrong at the field, and on Save bring the first one into view. |
| Save | Top: Google Contacts (filled "Save" in the top bar, X to close); M3 full-screen dialog ("To save ... use Save", close X the only navigation in the app bar; full-screen dialogs "for compact breakpoints only"); Apple (dismiss button "in the top toolbar"). Bottom: OHS (Back/Next/Submit "anchored at the bottom"), DHIS2 (save icon bottom right), Simple, CHT (Submit at the bottom of the summary). Samsung, iPhone, WhatsApp: position not stated. | **Split by kind of app**: platform guides and phone contacts put it at the top; health data-entry apps at the bottom. |
| Label of the save button | M3: say what happens, "like Send or Create"; avoid "Done, OK, or Close"; "Don't disable the confirmation button". | A verb for the result; never disabled. |
| Closing with entries typed | M3: closing unsaved "a basic dialog should appear to confirm that they want to discard". Apple: "getting confirmation before closing a modal view" if content would be lost. | Ask before throwing entries away. |
| List rows | Google Contacts: round picture 40 dp, name, 56 dp rows; search bar top; add button bottom right; tabs at bottom. DHIS2: card per person, first three chosen attributes, sync and status labels. CHT tasks/reports: bold name first, detail under it, date top right. | Name first in bold, 1–2 identifying facts under it, status on the right. |

---

## 15. Messaging beside the patient list: what widely used apps do

Grey, 2026-12-17: learn from apps used millions of times; and
2026-12-16 on messaging: "Id' honestly rather them mirror more popular chat
apps that more people are familiar with". Read 2026-12-17 and 2026-12-18;
checked against the saved pages by a fresh reviewer 2026-12-18. App help
pages are **[WEAK]** (what a team shipped, not a measured result); platform
guides are **[NORMATIVE]**.

Sources. Help pages were rendered in headless Brave and read, including
steps hidden in collapsed sections (page source); PDFs read with pdftotext
and, where a slide's picture mattered, looked at.

Apps whose main job is not messaging:
- **Instagram** help.instagram.com/iphone-app/155540431448273: "Tap Messages
  at the bottom". Meta newsroom, 2025-09, "In India, Instagram debuts a
  Reels-first experience": "DMs will move to the center of the navigation
  bar for easier access". Where DMs were before is known only from a search
  engine's quote of the old help page ("in the top right of Feed"), not
  read. RMIT expert comment, 2025-11: moving the DM button "to the
  bottom-centre disrupts established muscle memory".
- **Airbnb** airbnb.com/help/article/145 and "Getting the most out of the
  Messages tab" (resources 678): "The Messages tab is your Airbnb inbox";
  filters All, Unread, Starred; search by name or word. Where the tab sits
  is not written. Not counted.
- **Nextdoor** blog, 2024-07-22, "New Communities feature": "Select Chats
  from the left side menu (web) or the bottom of the screen (mobile)."
- **TikTok** support.tiktok.com direct-messages: "tap Inbox at the bottom".
  The page did not render here; the line is a search engine's quote. Not
  counted.
- **LinkedIn** help a711117 (page source): "Tap the Messaging icon on the
  upper right of the homepage." The count on the icon ("A number displayed
  on the icon ... unread messages") is from its desktop steps (a550206).
- **Pinterest** help.pinterest.com/en/article/send-messages (page source):
  "Tap the dialog-ellipsis icon at the top-right of the screen"; "Tap the
  edit icon at the top-right to create a new message". (A search engine's
  summary said "at the bottom": wrong.)
- **Strava** support.strava.com 19255163090573: "Tap the speech bubble icon
  in the upper right corner of the Home or Groups tab"; new chat with "the
  pencil icon in the upper right".
- **Doximity** support.doximity.com 55386130630163: "Tap the News tab. Tap
  the Envelope icon located in the upper-left corner"; new message with "the
  blue Pencil icon in the upper-right corner".
- **Epic Rover**, Houston Methodist Secure Chat FAQ (2020): "When you tap
  the Epic button, the icon appears in the top banner." Where Haiku opens
  Secure Chat is in no public guide found (searched: Houston Methodist,
  Johns Hopkins, University of Iowa, UCHealth; the Methodist and Hopkins
  PDFs and Iowa's handouts are behind bot checks or the hospital network).
- **X** help.x.com/en/using-x/direct-messages: "Tap the envelope icon";
  where it sits is not written. Not counted.
- **OfferUp** help 24724427131668: "On the Home page, tap Inbox"; where on
  the page is not written. Not counted.
- **eBay** help 4194: "signing in to My eBay and selecting Messages": inside
  another section. Not counted as either.
- **Fiverr** help 12792535052561: "the envelope/message icon at the top-right
  of the page" is the website; the app's place is not written. Not counted.

Apps whose main job is messaging (for rows, badges and starting a chat, not
for where messaging sits):
- **Microsoft Teams** (free), support.microsoft.com "Getting to know
  Microsoft Teams Free": "Along the bottom of your mobile screen ... tabs:
  Chat, Communities, Meet, and Activity"; in Chat: Search, Filter (Unread,
  Meeting, Muted), New chat.
- **Slack** blog, "A simpler, more organized Slack on your phone" (2020): a
  bottom tab bar, DMs a tab of their own because "your list of DMs was hard
  to reach on mobile"; a compose button.
- **Google Chat** Workspace Updates blog, 2023-11: bottom navigation bar,
  Home (with an unread filter), Direct messages, Spaces, Mentions; pinned
  conversations at the top.
- **TigerConnect** (clinical) mobile app training (slides marked "Copyright
  2018"; PDF made 2020), iOS quick reference (2018), Roles overview (2022);
  PDFs Grey downloaded 2026-12-18. Slide 16's pictures: on iPhone, tabs Inbox,
  Groups, Directory, Settings at the bottom, the badge on Inbox, and a
  compose icon at the top right (slide 29: a "+" at the top right); on
  Android, Inbox and Groups as tabs at the top under the app bar, and a
  round "+" button at the bottom right. Text: "When you have a new message, a badge
  will appear next to the Inbox icon." The 2022 guide's "Roles Tab at the
  bottom menu bar" is about the Roles tab only. The inbox pictured names a
  patient group "Patient: John Doe 11/3/1985" and shows a red unread count
  on each row.
- **Epic Secure Chat**: "Secure Chat Quick Start Guide", hosted by Catholic
  Health, Buffalo (chsbuffalo.org; Epic's 2018–19 template, desktop):
  conversation list on the left, "newest messages appearing at the top";
  "conversations with unread messages will appear in bold, with the number
  of unread messages in a bubble"; the speech-bubble icon is "filled in when
  you have a new Secure Chat message"; a conversation can be associated with
  a patient, and then "a report about that patient also appears".
- **WhatsApp** faq.whatsapp.com/1426887324388733 (archive): by default
  "archived chats will stay archived when you receive a new message"; "You
  can access your archive at the top of the Chats tab"; a setting changes
  it.
- **Google Messages** and **Apple Messages**: help pages read 2026-12-16,
  quoted in tremulator docs/FIRST-SCREEN.md: Google "Start Chat", pin up to
  20, archive, mark a conversation unread; Apple "Compose", pin up to 9.
  Where their buttons sit is not written there.

Guides and code:
- **Material 3** (m3.material.io, rendered and read 2026-12-18): navigation
  bar, navigation rail, badges, lists, floating action button, list-detail
  layout.
- **Apple HIG** tab bars (rendered and read 2026-12-18).
- **Flutter** ListTile (packages/flutter/lib/src/material/list_tile.dart,
  Flutter 3.47): rows 56, 72 and 88 dp for one, two and three lines.
- Tried and failed: measuring Google Messages' list on the Android 36
  emulator; the emulator's system process crashed each time the app opened
  (SnapshotPersistQueue).

| Question | What they do | Majority |
|---|---|---|
| Where messaging sits when the app's main job is something else | **An icon at the top:** LinkedIn (upper right), Pinterest (top right), Strava (upper right), Doximity (upper left), Epic Rover (in the top banner): 5. **The bottom bar:** Instagram (moved to "the center of the navigation bar for easier access" in 2025, after messaging "has become the most popular way to share" on it), Nextdoor: 2. Not counted, place not written: Airbnb (a "Messages tab"), X, OfferUp, Fiverr's app; TikTok (bottom) only from a search quote. | **An icon at the top, 5 of 7.** The two clinical apps counted (Doximity, Epic Rover) are among the 5. My reading, not a source: where messaging sits beside a feed (LinkedIn, Pinterest, Strava, Doximity's News), it is an icon at the top; Instagram moved it to the bar when messaging became its main use. |
| How many destinations | M3: a navigation bar has "three to five destinations"; "Don't use a navigation bar for fewer than three destinations. Instead, use tabs." Rail: 3–7, but "In medium windows with few destinations, consider using a navigation bar instead." Apple: as many tabs as needed; avoid overflow. Scarab's hub has two today. | A third destination brings Scarab's bar inside M3's range. (patients-v15's rail at 600–839 px with few destinations is against M3's "consider" line; not this change.) |
| Moving a destination later | RMIT: moving Instagram's DM button "disrupts established muscle memory". M3: destinations "have fixed positions". | If added, add it after the existing ones. |
| Unread signal on the way in | LinkedIn: a number on the icon (desktop text). TigerConnect: a badge on Inbox. Epic: the icon fills in. M3: badges on navigation items, a large badge for a count, up to four characters including "+"; "hide the badge once the destination has been selected". Apple: a red badge with a number on a tab. | A count badge on the way in. |
| Starting a conversation | **Top right:** Instagram ("Tap Compose in the top right"), Pinterest, Strava, Doximity (pencil), TigerConnect on iPhone (slides): 5. **Bottom right:** TigerConnect on Android ("+"). Places not written: Teams "New chat", Slack's compose button, Google Messages "Start Chat", Apple "Compose". M3: the floating action button is for "the most important action on a screen", "typically the lower right corner" on phones, the top of the rail on large screens; one per screen. | **Top right, 5 of 6 apps.** Only TigerConnect's help shows both platforms, and it splits by platform: top right on iPhone, bottom right on Android, as M3 says. The others' help pages do not say which platform they show. |
| Rows | Epic: newest first, unread bold with a count. TigerConnect: a count on each row; a patient's name and birth date in a group's name. LinkedIn: a blue dot for unread. Google: pin, mark unread; Apple: pin. M3 lists: a round avatar for a person at the leading edge, supporting text one to three lines, a trailing icon for status such as pinned, elements in the same place in every row. Flutter: three-line rows 88 dp. | Avatar; who, then what it is about, then the last message; time and unread count at the end; unread in bold. |
| Search and filters | Search: Airbnb, Teams. Filters: Airbnb (Unread, Starred), Teams (Unread, Meeting, Muted), Google Chat (unread), LinkedIn (Focused/Other). | Search: yes, in the two that say. Filters: a minority; not in the first version. |
| Wide screens | M3 list-detail: its first example is "Showing a series of conversations and a text message"; two panes when there is room, one on phones; selection shown only in two panes; a back button only in one. Epic desktop: list, conversation and details side by side. | List on the left, the open conversation on the right, from 840 dp. |
| A new message in an archived chat | Google Messages: sending brings it back. WhatsApp: stays archived by default; a setting changes it. | No majority. Tremulator's rule (any new message brings it back, so nothing waits unseen) is our own; WhatsApp's default is the opposite. |

---

## 16. Sync status: what widely used apps show

(§15 is Messages, on scarab branch messaging-screen.) Read 2026-12-18, for
Scarab's Sync screen (SYNC-PLAN, branch sync-plan: sending is automatic,
straight after each save, with no timer). App observations are **[WEAK]**:
what a team shipped, not a measured result. Checked by a second reader
against the same files, 2026-12-18; corrections applied.

No study was found that compares ways of showing sync status. PubMed,
2026-12-18: three searches on sync or offline, mobile health and usability
(36, 0 and 5 hits); all 39 titles read, and the abstracts of 42263381
(scoping review of 30 community health worker apps: 25 offline-first),
42691010 and 42691872. None tests how sync status is shown. *gap*

Sources, each read first-hand from source code, string files or the
publisher's help page:
- **Simple** (simpledotorg/simple-android master): `sync/indicator/`
  (SyncIndicatorView, SyncIndicatorUpdate, SyncIndicatorConfig,
  SyncIndicatorFailureDialog), `SyncConfigModule.kt`, `SyncSetup.kt`,
  `res/layout/screen_patients.xml` lines 82 and 133-138,
  `res/values/strings.xml` lines 151-157 and 426-434.
- **Community Health Toolkit** (CHT): medic/cht-docs
  `content/en/building/navigation.md` "Sync Status" and its pictures;
  medic/cht-core `api/resources/translations/messages-en.properties`
  lines 1250-1257.
- **DHIS2 Android Capture**: dhis2/dhis2-android-docs
  `content/capture-app/android-specific-features.md` "Sync Information"
  and "Error Navigation", `settings.md`, pictures image340, image89,
  image217.
- **ODK Collect**: getodk/docs `docs/collect-forms.rst` "Sending finalized
  forms"; getodk/collect `strings.xml`, `ReadyToSendBanner.kt`,
  `instance_uploader_list.xml` line 15.
- **CommCare**: dimagi/commcare-android
  `app/assets/locales/android_translatable_strings.txt` lines 63-137 and
  215-238, 715-725; `SyncDetailCalculations.java`;
  `HomeActivityCoordinator.kt` line 180.
- **SORMAS**: SORMAS-Foundation/SORMAS-Project `sormas-app` strings.xml,
  strings_format.xml line 30, `fragment_settings_layout.xml`,
  `SettingsFragment.java` lines 188 and 292, `TaskNotificationService.java`
  lines 238-245, `menu/*_action_menu.xml`.
- **Google Photos**: support.google.com/photos/answer/6193313 (Android).
- **WhatsApp**: faq.whatsapp.com/665923838265756 and /5155925751185676,
  read only through a search summary (the page is script-rendered).
- Gmail's Outbox: only community threads found, no Google help page; left
  out.

| Question | What they do | Majority |
|---|---|---|
| When it sends | Straight after the work is done: ODK (as soon as a form is finalized), CommCare (`startUnsentFormsTask` when a form is completed), Photos, WhatsApp. On a timer: Simple every 16 min, CHT every 5 min (and on login and on reconnect), SORMAS every 10 min (skipped while the person is editing), DHIS2 every 24 h by default (the person may pick manual). | All 8 send on their own; of the record-keeping apps only ODK and CommCare send straight after a save, as Scarab will. |
| A manual "sync now" too | Simple: tap the status. CHT: "Sync now" row above the status. DHIS2: refresh icon in the home top bar; per record "SEND". CommCare: "Sync with Server" tile. SORMAS: "Sync" in the top bar. ODK: send from Ready to send. Photos: "Back up now". WhatsApp: none. | 7 of 8 offer one, alongside sending on their own. |
| Where the status sits | On the main screen: Simple (small block on the home Patients tab), CommCare (under the Sync tile), Photos (top of the library), ODK (count badge on the main menu's "Ready to send" button). On a screen of its own or in a menu: CHT (bottom of the main menu), DHIS2 (Settings, first row "Sync configuration"), ODK's "Ready to send" screen (banner there). Marked on each item: DHIS2, Photos, WhatsApp. | Split: 4 on the main screen, 2 in a menu or settings. |
| What the status says | Last time: Simple "Synced 5 min ago", CHT "Last sync 09:40", CommCare "You last synced with the server: …", DHIS2 "Last sync on: …", ODK "Last form sent: N minutes ago" (on the Ready to send screen, once a form has been sent). Waiting: CommCare "Unsent Forms: N", ODK "N forms ready to send" and the badge count, Photos items remaining; Simple "Sync pending" and CHT "Reports to sync" give no number. | Time last reached, plus whether anything waits (3 of 5 give the count). |
| When it warns | Simple: "Sync failed" only after 12 h with no success. CommCare: warning colour when more than 5 forms wait or the last sync is over 5 days old. CHT: red as soon as anything waits. | No agreement: 1 warns on time alone, 1 on time or a count, 1 on anything waiting. |
| A failure | Plain words and what to do. CommCare: "Couldn't contact server. Please make sure an internet connection is available or try again later." (no button); Simple: "Make sure you have a working internet connection…", or servers down, "get in touch with your supervisor" (button "okay" only); CHT snackbar "Sync failed. Unable to connect." with RETRY. | Name the cause in plain words (3 of 3); a retry button in 1 of 3. |
| A record the server refused | CommCare: "quarantined", own filter on Saved forms, "View Full Reason for Quarantine", can put it back on the unsent queue. DHIS2: error list; tapping one opens the field that caused it; error log "prepared to be shared with admins". ODK: per form "Sending failed on <date> at <time>", no reason. SORMAS: one message, "Some entries could not be synchronized.", no list. | A list of refused records in 3 of 4; a reason and a way to fix or retry in 2 of 4 (CommCare, DHIS2). |
| Waiting records, one by one | ODK: "Ready to send" list, empty text "Nothing ready to send". CommCare: filter "Only Unsent Forms". DHIS2: grey arrows on each record, sheet "This data is stored in your device only, it is not synced with the server." Photos: icon on each thumbnail. WhatsApp: clock on the message. | Each waiting record can be seen in 5 of 8; 3 mark it in place, 2 list it. |
| Clashes between two devices | SORMAS only: "Synchronization conflicts" in Settings, "Server:" against "Yours:". No other app shows them. | Not shown (1 of 8). |
| Before losing unsent work | SORMAS: "There are unsynchronized changes on your device…"; to go on the person types LOGOUT or SYNC. DHIS2 "Delete local data": "Data which is not synced to the server will be lost." | Warn before sign-out or removal throws away unsent changes (2 apps). |
| Waiting for approval | Simple, on the home Patients screen beside the sync status: "Waiting for approval", "Once approved, you will have access to patient records from your clinic.", then "You've been approved!" with "Got it"; it syncs on approval. This is the person waiting; how a manager approves others was not read. | One app: say it on the main screen, and say when it is done. |

**What Scarab takes from it** (Grey, 2026-12-18; drawn as the-tinkering
prototypes/sync-v1.html). The status is words only ("Synced 08:26", "Not synced,
last synced 07:15", "Sending" right after a save), with no count. It sits beside
the patient count at the top of the Patients list and scrolls away with it, as
Simple's line sits above its patient list. No alert for being out of reach: with
a live connection, a phone in range is synced. The only alert is a change the
main server refused, shown as a banner on Patients, Lists and Messages. Tapping
the words opens a Sync page with the reason it is not connected, Sync now,
refused changes (reason, Open patient, Try again) and each waiting change. Left
out: a stale-data warning (no agreement: 12 h, 5 days or 5 forms, anything
waiting) and a list of clashes (a marker on the chart instead).

---

## 17. Starting a chat: what widely used apps do

For Tremulator's Start chat (SPEC.md: "Start chat" picks people from the
staff list; a specialty is a consult order from the chart). Read
2026-12-18. App help pages are **[WEAK]** (what a team shipped); platform
guides are **[NORMATIVE]**. Help pages rendered in headless Brave and read;
PDFs read with pdftotext.

Sources:
- **WhatsApp** faq.whatsapp.com/1183494482518500 (Android): "Go to the
  Chats or Calls tab. Tap the search bar and enter their name or phone
  number." Suggestions: "WhatsApp can show suggestions for new chats on
  your Chats tab ... when you have few active chats."
  faq.whatsapp.com/3242937609289432: "Tap Chats. Tap [menu] > New group.
  ... Search for or select contacts to add to the group. ... Create a name
  for the group." "Note: If you don't add a group name, the name will be a
  list of the group members."
- **Google Messages** support.google.com/messages/answer/6080324: "Tap
  Start Chat ... In "To," enter the names, phone numbers, or email
  addresses that you'd like to message. You can also pick from your top
  contacts or your whole contact list. Enter your message ... tap Send."
- **Apple Messages** support.apple.com/guide/iphone/iph82fb73ba3: "In the
  conversation list, tap [compose] at the bottom of the screen. Tap the To
  field, then enter the phone number, contact name, or Apple Account of
  each recipient. To choose recipients from your contacts, tap [add] in the
  To field. Tap the text field above the keyboard, then type your message."
- **Microsoft Teams** support.microsoft.com, "Chat with others in Microsoft
  Teams": "Select New message at the top of your list of chats ... Compose
  your message in the box at the bottom of the chat." Group: "Create a group chat the
  same way you start a one-on-one chat ... Type the names of the people
  you'd like to add in the To section." Its steps also say "Select the down
  arrow to the far right of To to reveal the Group name section. Type a
  group name." "Manage chats with the Teams mobile
  app": "When you add another participant to a 1:1 chat, a new chat will
  be created and your chat history won't move over."
- **Slack** slack.com/help/articles/56387669632147 (Frontline): "To start a
  new DM, tap the plus sign." Nothing more on how people are picked in the
  rendered text, so Slack is not counted below.
- **Instagram** help.instagram.com/113882968962608 (rendered, desktop
  steps): "Click Compose in the top left. Select 2 or more people from the
  list or search for their username at the top, then click Chat." Naming
  is a separate page ("Learn how to name your group chat").
- **Signal** support.signal.org/360007319331 (rendered): "In Signal, tap
  [compose] or [menu] then New Group. Select contacts or enter numbers.
  Choose the disappearing message time." No naming step in the rendered
  text.
- **Epic Secure Chat** (hospital tip sheet, PDF, read with pdftotext, saved
  in section 15's sources): "If you're sending a message about a specific
  patient, click Attach Patient ... Enter the name of the user or group ...
  in the To: field. When you click in the To: field, members of the
  patient's care team are automatically suggested." "When creating a
  message, you can add as many people as you need to the To: field."
- **TigerConnect** mobile training PDF (2018, from Grey's Downloads): "Tap
  on the compose icon and a "New Message" prompt will be created ... either
  type your co-workers name or scroll down in the selection to send them a
  message." Groups: "Tap on the compose icon and select Create Group ...
  Enter a Group Name ... Select users from your directory". Features-iOS
  PDF: "tap the + sign and enter a group name. Next, select group
  members." Roles overview PDF (2022): "compose a message to a Role where
  the messages route to the person assigned to that Role at the given
  time" (for example "On Call Hospitalist").
- **Material 3 search** m3.material.io/components/search/guidelines
  **[NORMATIVE]**: "Search suggestions can appear before text is entered";
  "consider adding ... Category labels, like Recent, Contacts, or
  Suggestions"; "Include high-priority items like avatars"; "Search bars
  should usually be placed at the top of the content".
- **Material 3 chips** m3.material.io/components/chips/guidelines
  **[NORMATIVE]**: "Input chips are usually paired with text fields or
  search"; "A single field can contain multiple input chips ... This makes
  it easy to add, rearrange, and remove contacts"; "Using the Backspace key
  with the cursor before a chip selects the entire chip. The chip can then
  be deleted when the user taps the Backspace key again."

Counted: the 9 apps above; Slack says nothing past "tap the plus sign", so
8 answer most questions.

| Question | What they do | Where they agree |
|---|---|---|
| How people are found | Type a name or number: WhatsApp, Google, Apple, Teams, Epic, TigerConnect, Instagram ("search for their username at the top"), Signal ("enter numbers"). Pick from a list without typing as well: Google, Apple, TigerConnect, WhatsApp, Instagram ("from the list"), Signal ("Select contacts"). | **Type at the top, or scroll a list under it** (all 8 that say). |
| Before anything is typed | Google offers "top contacts or your whole contact list" (whether they show before typing is not said). Epic: the attached patient's care team, suggested when the To field is clicked. WhatsApp: suggestions, only when there are few chats. M3: "Search suggestions can appear before text is entered", with labels "like Recent, Contacts". | **Suggestions before typing** (M3, Epic). Recent first, then everyone, is our arrangement of Google's two groups. |
| Several people | In the same picker as one person: Apple ("each recipient"), Teams ("the same way"), Epic ("as many people as you need"), Google (names, plural), Instagram ("Select 2 or more people"). A separate group entry: WhatsApp (New group), TigerConnect (Create Group), Signal (New Group). M3: chosen people become input chips in the field. | **The same picker, 5 of 8.** The two clinical apps split: Epic the same field, TigerConnect a separate entry. |
| After choosing | Write the first message on the same screen and send: Apple, Google, Teams, Epic. Choose, then the chat opens and you write: Instagram ("click Chat"), WhatsApp, TigerConnect, Signal. | **No majority, 4 and 4.** |
| Naming a group | Offered while making it: WhatsApp (blank gives "a list of the group members"), TigerConnect ("Enter a Group Name"), Teams (a Group name section revealed by an arrow), Google ("You can name a group when you create it. Only you can see the group name"). Offered afterwards: Instagram. Apple, Epic, Signal: not stated. | **A name is offered, 5 of 5 that say** (4 while making the group); WhatsApp says what happens when it is blank. None says it is required. |
| Messaging a role | TigerConnect: a message to a role reaches whoever holds it now. No other app counted has this. | One app. Tremulator's spec sends a specialty request as a consult order from the chart, to the on-duty team; Start chat lists people. |
| A patient on the message | Epic: "Attach Patient" before the To field, optional. None of the others is clinical except TigerConnect, which says nothing here. | One app. Tremulator: a chat from a chart is tied to that patient; one from Messages is tied to none and can be tied later (PATIENT-LINK). |
| Adding someone to a one-to-one chat | Teams: a new chat is made; history does not move. | One app. Tremulator: added to the same group, with up to 100 recent messages if the adder chooses (GROUPS). |
| Leaving before sending | Google: "If you'd like to save it as a draft and go back, tap Back." | One app; nobody says the opposite. |

What Scarab takes: Start chat opens a New chat screen. A To field at the top
takes a name; under it, the people you messaged most recently, then everyone
on the staff list A to Z, each with initials, name and occupation. Tapping a
person makes a chip in the To field; tapping more makes a group; Backspace
or the chip's X removes one. With two or more, an optional Group name;
blank, the chat is called by its members' names (WhatsApp). The message box
sits at the bottom; sending the first message starts the chat. Leaving keeps
a draft (Google). Not taken: messaging a role (one app; a specialty is a
consult order); a separate New group entry (WhatsApp, TigerConnect, Signal:
3 of 8, one of them clinical). Writing the first message on the same screen
has no majority (4 and 4); it is kept because it is the way Epic, the
clinical app that says, works, and it saves a step.

---

## 18. Inside a conversation: what widely used apps do

For Tremulator's conversation screen (SPEC.md: delivered and seen, D9;
deleted after 10 days; voice and video calls, two people; photos to the
chart; the patient line opening the chart; consult states; adding people,
leaving). Read 2026-12-18. Help pages rendered in headless Brave and saved;
PDFs read with pdftotext. **[WEAK]** for app help pages.

Sources:
- **WhatsApp** "How to check read receipts" (faq.whatsapp.com/665923838265756,
  Android): "Check marks will appear next to each message you send" (one:
  "successfully sent"; two: "delivered to the recipient's phone"; blue:
  "The recipient has read your message"). "In a group chat, the second
  check mark appears when everyone has received your message. Two blue
  check marks appear when everyone has read your message." "Seeing a clock
  means the message is not yet sent or delivered." "Tap and hold your sent
  message. Tap [Info]" for "when your sent message was delivered, read, or
  played". "About disappearing messages" (673193694148537): "24 hours, 7
  days, or 90 days"; "Anyone in a group chat can keep disappearing
  messages". Calls (1153602608602452, and the video-call page): "Open the
  individual chat with the contact you want to voice call" then the call
  icon; video: "Tap [video] > Call". Group info: "Open the group chat and
  tap the group name" (§17's page).
- **Signal** "How do I know if my message was delivered or read?"
  (support.signal.org/360007320751): four icons, sending, "sent to the
  Signal service", "delivered to the recipient's device", read (when both
  have read receipts on). "Set and manage disappearing messages"
  (360007320771): "Each and every disappearing message will have a timer
  countdown icon that is visible at the bottom of the message bubble."
  "View Message Details" (360054649071): "Tap and hold on the message
  bubble ... Select info". Calls (360007060492): "Tap the phone icon to
  start a voice call or the camera icon to start a video call."
- **Apple Messages** "Turn read receipts on or off" (iph5e713a045): "the
  sender sees the word "Read" below messages they've sent to you ... If you
  haven't read their message, the sender sees "Delivered."" Settings for
  one person: "tap the contact icon at the top of the conversation".
  FaceTime (iph7801d5771): "Tap [FaceTime] at the top right of the iMessage
  conversation", then "FaceTime Audio" or "FaceTime Video".
- **Microsoft Teams** "Use read receipts" (support.microsoft.com): "When
  they read your message the Seen confirmation appears next to it.
  Otherwise, you'll only see a confirmation that your message was sent";
  "You won't get a read receipt if someone sees your message in a
  notification". "Start a call from a chat": "Select Video call or Audio
  call to start a call." Mobile chat dashboard: "enter the chat and select
  the name at the top of the chat"; it lists files and members, add, leave.
- **Epic Secure Chat** tip sheet (PDF): "You can tell that someone has read
  your message when the small colored circle with the user's initials
  appears below it." "Conversation Details, which shows conversation
  participants and when they were last active. You can add participants to
  the conversation, or leave the conversation. If the highlighted
  conversation is about a specific patient, a report about that patient
  also appears." Photos on a phone: "A Send Media pop-up appears with
  options to either take a new photo or attach an existing image"; "Attach
  Image From Chart".
- **TigerConnect** mobile training PDF (2018): "Status Indicator ... Sent =
  Message is in process of delivery to recipient; Delivered = Message has
  be delivered to recipients device; Read = Message has been acknowledged
  by recipient"; "Message Lifespan: Indicates the amount of time which you
  can view message"; groups: "Tap on the 1/3 Read and it will display the
  Message Status and show who has already Read the message amongst the
  Group members"; the page 19 picture shows "Read" and "30 days left" beside
  each message's time; "Tap the orange avatar (iOS) or the information icon
  (Android) to launch the Group Settings" (attachments, add members, leave,
  remove members, members list); the message toolbox offers "Take a
  picture using your device camera" and others.
- Google Messages: its rendered help pages do not describe the status
  icons (a community answer does; not counted).

| Question | What they do | Where they agree |
|---|---|---|
| Showing delivered and seen | On each sent message. Icons: WhatsApp (clock, one check, two, blue), Signal (four icons), Teams (Sent, Seen icons). Words: Apple ("Delivered", "Read" below), TigerConnect ("Read" on the message, seen in the PDF's page 19 picture). Epic: the reader's initials in a small circle below. Each step from sending to read spelled out: WhatsApp and Signal; Apple names Delivered and Read; Teams sent and Seen; Epic shows only who read it. | **A mark on your own message saying how far it got** (6 of 6). The full steps: WhatsApp and Signal (2). Icons 3, words 2, initials 1: no majority on the form. |
| Seen in a group | WhatsApp: blue only "when everyone has read"; who, in Info (press and hold). TigerConnect: "1/3 Read" on the message, tap it for who. Teams: "Read by" under More options. Epic: each reader's initials under the message. Signal: no saved page says. | **Who has seen it can be found from the message** (4 of 4 that say: WhatsApp, TigerConnect, Teams, Epic); one tap only in TigerConnect. A count on the message: TigerConnect only. |
| Message details | Press and hold your message, then Info: WhatsApp, Signal. | 2 of 2 that say. |
| Messages that are deleted on a timer | Signal: "a timer countdown icon that is visible at the bottom of the message bubble". TigerConnect: "30 days left" beside each message's time (PDF page 19 picture; the text calls it "Message Lifespan"). WhatsApp: a per-chat setting; its page says nothing about how messages show it. | **The time left on each message** (2 of 2 that show it). |
| Calls | From the open chat: WhatsApp, Signal, Teams, Apple. Two buttons, voice and video: Signal ("phone icon", "camera icon"), Teams; one button then a choice: Apple; WhatsApp a call icon and a video icon. Place: Apple "at the top right"; the others do not say. | **Voice and video from inside the chat** (4 of 4). Top right: Apple only. |
| Details, members, add, leave | Tap the name or picture at the top: Apple ("tap the contact icon at the top of the conversation"), Teams, WhatsApp, TigerConnect; Epic shows them in a side panel. Contents: members (Teams, WhatsApp, TigerConnect, Epic; Apple's saved page does not list them), add people (WhatsApp, Teams, Epic, TigerConnect), leave (WhatsApp, Teams, Epic, TigerConnect), files or attachments (Teams, TigerConnect), the patient (Epic). | **Tap the top of the chat for details** (4 of 5; Epic's side panel is the wide-screen form). |
| Photos | Epic: take a new photo, or attach an image from the chart. TigerConnect: take a picture, or from the camera roll, among other things. | Take a photo from inside the chat (2 of 2 clinical). From the gallery is not ours (photos never touch it, SPEC.md). |
| Patient | Epic: the patient's report in the details panel. | One app. Tremulator's spec already puts the patient, with a second identifier, in the conversation, one tap from the chart. |

What Scarab takes: a mark under your own messages, from sending to
delivered to seen, in words; in a group, how many have seen it
(TigerConnect), with who in the message's details; press and hold a message,
or tap its time, for its details, including when it will be deleted; the
days left beside each message's time (TigerConnect, Signal); voice and video buttons in the top bar; tap the top for details
(people, add, leave, photos, the patient); take a photo from inside the
chat, to the chart. Ours: the line at the top of every chat about how long
messages are kept, the message bubble's look, and the consult states
(SPEC.md; no app counted has them).

## 19. Chat details: what widely used apps do

For Tremulator's chat details (GROUPS.md: any member adds people, nobody
adds themselves, anyone can leave, up to 100 recent messages may be sent to
someone added; PATIENT-LINK.md: one patient or none, attachable later and
changeable; SPEC.md: messages kept 10 days, set by the organisation). Read
2026-12-19. Help pages rendered in headless Brave and saved; PDFs read with
pdftotext. **[WEAK]** for app help pages. Nine apps: WhatsApp, Signal,
Teams, Google Messages, Apple Messages, Slack, Telegram, TigerConnect, Epic
Secure Chat.

Sources:
- **WhatsApp** "How to add and remove group members"
  (faq.whatsapp.com/841426356990637, Android): "Group admins can add or
  remove members from their group. Admins can also allow other members to
  add people into the group." "Open the WhatsApp group chat, then tap the
  group subject." "Tap Add or Invite via Link." "Turn on Message history.
  Select the number of recent messages you'd like to send." "You can send up
  to 100 messages from the last 14 days." "All members will see a system
  message notifying them that message history was sent to the new member."
  "How to exit and delete groups as an admin" (498814665492149): "Tap the
  member's name. Tap Remove {member} > OK."; "Exit group: To exit the group
  but keep your chat history." "How to change group admin settings"
  (526742385997912): "By default, all group members can add others to a
  group"; "members can edit group settings, including name, icon, and
  description". "How to turn disappearing messages on or off"
  (5590979194321336): "Tap the contact's name or group subject" then
  "Disappearing messages". "About Media" (842274731791640): "Contact info >
  Media, links and docs".
- **Signal** "Manage a group" (support.signal.org/360050427692): "Open the
  group chat and tap on the group name on mobile"; "Scroll to view the
  group member list"; "Admins may select who can add others"; "Only admins
  can remove members"; after editing the name, "An alert of the change will
  be posted in the chat for all group members to see." "Leave a group"
  (360007060712): "Any member can choose to leave the group." "In-App
  Notification Options" (360043273491): "Tap the contact name or header to
  view chat settings. Tap Mute notifications." for "1 hour, 8 hours, 1 day,
  7 days, Always"; "You will see a mute icon by the contact name or
  header"; "To hide notifications and badges, mute a chat"; muted chats are
  counted in the badge only if "Count Muted Conversations" is turned on.
  Safety number (360007060632): "Tap on the chat header ... Select
  View Safety Number."
- **Teams** "Manage chats with the Teams mobile app"
  (support.microsoft.com, teams/chat): "To view the dashboard ... enter the
  chat and select the name at the top of the chat"; "Select Edit next to
  the group's name"; "you can go straight from the dashboard to the
  relevant person's profile"; "When you add another participant to a 1:1
  chat, a new chat will be created and your chat history won't move over";
  "When you leave a group chat, other people are informed that you've
  left." "Leave or remove someone from a group chat": "Your admin needs to
  turn on this setting to allow members to remove each other"; "A message
  in the chat informs everyone that you've removed the person"; "People
  removed from a chat can see the previous chat history"; "If you're
  leaving a group because you're receiving too many notifications ... mute
  the chat". "Chat with others in Microsoft Teams" (teams/chat, saved in
  §17's pages): "If it is an existing group chat, you can also choose how
  much of the chat history to include"; "You can include chat history only
  when adding someone to an existing group chat, not for a one-on-one."
  Teams for personal use, chat details: Mute, Find, Start a group chat,
  Leave the chat.
- **Google Messages** "Explore group conversations" (support.google.com,
  messages/answer/9367099): "tap More, Group details, Add people"; "tap the
  group name and enter the new name" ("Only you can see the group name");
  "Scroll to the list of group participants. On the right of the participant you want to remove, tap
  More, Remove from group." It does not say who may. Leaving: the official
  page does not say.
- **Apple Messages** support.apple.com/108303: "Tap the group icons at the
  top of the thread. In the list of contacts, tap Add"; remove: "tap and
  hold the person ... Remove from Group, then tap Remove" (four or more
  people). 102448: "Scroll down and tap Leave this Conversation, then tap
  Leave Conversation to confirm"; "Hide Alerts" in the same place. Guide
  iphb10c80fc5: "If you only have one other person in the conversation,
  you need to start a new group conversation to add someone else."
- **Slack** "Add people to a direct message" (slack.com/help/1500002969782):
  "Click the name(s) in the conversation header"; "Select an option to
  Include conversation history"; "The conversation history you choose to
  include is moved to a new group DM"; "Members of the DM will be notified
  automatically". "Understand direct messages": "You can give group DMs a
  name".
- **Telegram** FAQ (telegram.org/faq): "Group Info (tap the photo in the top
  right corner on the group's chat screen)" on iOS, "tap the name in the
  header" on Android; "Group Info > Add Member".
- **TigerConnect** Mobile App Training (PDF in Downloads, page "Group
  Details"): "Tap the orange avatar (iOS) or the information icon (Android)
  to launch the Group Settings to: Upload a group conversation avatar,
  Rename the group conversation, Mute the conversation, See a list of
  attachments, Add more members, Leave the group, Remove members, See a
  current list of members"; "Leave this Group: Leave the group and the Group
  conversation will disappear from your Inbox".
- **Epic Secure Chat** tip sheet (§15's PDF): "In the right sidebar, you
  can view Conversation Details, which shows conversation participants and
  when they were last active. You can add participants to the conversation,
  or leave the conversation. If the highlighted conversation is about a
  specific patient, a report about that patient also appears." "Attach
  Patient" is a step while writing a new message, not in the details.

| Question | What they do | Where they agree |
|---|---|---|
| How details open | Tap the chat's name or picture at the top: WhatsApp, Signal, Teams, Apple, Slack, Telegram. TigerConnect: an avatar (iOS) or information icon (Android). Google: More, Group details. Epic: a side panel on the desktop. | **Tap the name at the top** (6 of 9; TigerConnect's button is also at the top). |
| Who is in it | A list of members: WhatsApp, Signal, Teams, Google, Apple, TigerConnect, Epic (with when each was last active). | **The list of people** (7 of 7 that say). |
| Add people | WhatsApp, Signal, Teams, Google, Apple, Slack, Telegram, TigerConnect, Epic. Who may: everyone by default (WhatsApp under 33 members, Teams, Apple, Google); admins may limit it (WhatsApp, Signal). | **Add from the details** (9 of 9). |
| Adding to a two-person chat | Teams: "a new chat will be created"; Apple: "start a new group conversation"; Slack: history "moved to a new group DM". | **A new group chat** (3 of 3 that say). |
| Earlier messages for the newcomer | WhatsApp: turn on Message history, choose how many (up to 100, last 14 days); Teams: "choose how much of the chat history to include", "not for a one-on-one"; Slack: "Include conversation history". Everyone told: WhatsApp, Slack. | **Chosen while adding** (3 of 3 that say). Already decided for Tremulator (GROUPS.md). |
| Remove someone | Admins only: WhatsApp, Signal; members only if the organisation's admin allows: Teams; any member: Apple (four or more people); Google and TigerConnect offer it without saying who. Everyone told: Teams. The removed keep what they saw: Teams, WhatsApp. | **Removing is offered** (6 of 6 that say). Who may: **no majority** (3 limit it, 1 does not, 2 unsaid). |
| Leave | WhatsApp, Signal, Teams, Apple, TigerConnect, Epic. A confirming tap: Apple, Teams. Others told: Teams. Apple only with three others; Teams work pages describe leaving group chats. | **Leave from the details** (6 of 6 that say). |
| Name the group | WhatsApp, Signal, Teams, Google (a name only you see), Apple, Slack, TigerConnect. Everyone told: Signal. | **Rename a group** (7 of 9). |
| Mute | In the details: Signal (1 hour to Always), Teams, Apple (Hide Alerts), TigerConnect. Google snoozes from the list. A mute mark by the name: Signal, Apple. Signal also hides a muted chat's badge unless a setting counts it. | **Mute from the details** (4 of 5 that say). |
| Shared files | WhatsApp (Media, links and docs), Teams (files), TigerConnect (attachments). | 3 apps. |
| Message timer | WhatsApp (Disappearing messages, per chat), Signal (admins set the timer). | 2 apps. |
| The patient | Epic: a report about the patient in the details; Attach Patient while writing a new message. | One app. |
| Checking keys | Signal: View Safety Number. | One app. |

What Scarab takes: tap the chat's name at the top for its details; the
people in it, then Add people; adding to a two-person chat starts a new
group (Teams leaves the history behind, Slack lets you bring it); choosing
whether to send recent messages while adding, there too (GROUPS.md's rule; Slack, not
Teams); Leave, with a confirming
tap, everyone told (in every chat but your own chat with one person: GROUPS.md,
anyone can leave); a group's name, editable, everyone told; Mute with
Signal's durations and a mark by the name (a muted chat still counted as
unread is ours, against Signal's default: a missed clinical message costs
more than a badge). Ours: the patient section
(PATIENT-LINK.md, Epic's report), the line on how long messages are kept
(SPEC.md; read-only, as the organisation sets it). Not taken: shared files
(photos live in the chart, SPEC.md), a per-chat timer (the organisation
sets it), safety numbers (the roster vouches for each key, D2), block (the
staff list, not strangers). Open for Grey: who may remove someone, as the
apps split and Tremulator groups have no admins.

## 20. A call: what widely used apps do

For Tremulator's two-person voice and video calls (SPEC.md: first case a
video call from the field to a consultant's computer; calls are two people
in the first version, D20; not recorded; every notification says only
"Incoming call", LOCK-SCREEN.md). Read 2026-12-19. Three apps' own source
code, read on their main branches (what the screen does, not what a help
page says): **Signal Android** (signalapp/Signal-Android,
components/webrtc/v2: CallControls.kt, CallScreenTopBar.kt,
IncomingCallScreen.kt, CallScreen.kt, values/strings.xml), **Wire
Android** (wireapp/wire-android develop, ui/calling: OngoingCallScreen.kt,
ParticipantTile.kt, CallQualityState.kt, strings.xml), **Telegram
Android** (DrKLO/Telegram, VoIPFragment.java). Help pages, rendered in
headless Brave, **[WEAK]**: WhatsApp, Signal, Apple FaceTime and Phone,
Google Meet, Teams. Platform rules: Android CallStyle notifications,
Android full-screen intent limits, Android picture-in-picture, Apple
CallKit.

Sources:
- **Signal source.** Control row, left to right (CallControls.kt): audio
  output, video on/off, microphone, more (shown in a 1:1 call only when
  screen sharing is on), **hang up last**. Top bar (CallScreenTopBar.kt):
  "Go back" arrow, the other person's name, the call status, "Call
  information". Status words (strings.xml, Troubleshooting Calling page):
  "Calling…", "Ringing", a timer once answered, "Reconnecting…",
  "Disconnected". Incoming (IncomingCallScreen.kt): "Signal Call" or
  "Signal Video Call", picture, name; portrait: **Decline left, Answer
  right**, and for a video call "Answer without video" above them. Your
  own video: a small movable picture over theirs; switching camera is on
  your own picture (onCameraDirectionChanged on the self view). The
  chat's record of a call (strings.xml): "Outgoing voice call", "Incoming
  video call", "Missed voice call", "Missed video call · <time>". Help
  "Calling options": "To view your messages while on a call: On Android
  or iOS, tap the back arrow"; "Tap on the picture preview to bring the
  call in focus." "Others may not be able to hear you and the call may
  disconnect when your screen turns off" (a warning string). An
  unanswered call times out 60 seconds after it is placed (signalapp/ringrtc
  call_manager.rs, TIME_OUT_PERIOD, started in handle_call). Speaker: on
  when you answer with video, earpiece otherwise
  (CallSetupActionProcessorDelegate); turning the camera on switches the
  earpiece to speaker (ConnectedCallActionProcessor,
  enableSpeakerPhoneIfNeeded).
- **Wire source.** Control row (OngoingCallScreen.kt CallingControls):
  microphone, camera, speaker, reactions, **hang up last**, each with a
  label under it ("Microphone", "Camera", "Speaker"). Top bar: a collapse
  arrow ("Minimize view"), the conversation's name, and a call-quality
  button. Flip camera: on your own tile, top right (ParticipantTile.kt,
  "Flip camera button (top-right)", shown only while your camera is on).
  Network quality (CallQualityState.kt): "Good", "Fair", "Poor", "No
  internet", and "Turn off other videos: This improves the audio quality
  when your network conditions are poor." Status: "Calling…", "Ringing…",
  "Connecting…". Starting a call during another: "Hang up current call?
  A call is active in another conversation. Calling here will hang up the
  other call." with "Call Anyway". A proximity sensor blanks the screen at
  the ear (ProximitySensorManager.kt).
- **Telegram source** (VoIPFragment.java). Bottom row: speaker (flip
  camera in its place while video is on), video, mute, **end call last**
  (red). Status: "Connecting", "Exchanging keys", "Waiting",
  "Ringing", "Requesting", "Busy", "Call ended". Signal bars for the
  connection (onSignalBarsCountChanged).
- **WhatsApp** "How to make a 1:1 voice call" (faq.whatsapp.com
  1153602608602452): "Open the individual chat with the contact you want
  to voice call"; "tap the message icon to go to the corresponding chat
  where you can read unread messages or send your own messages". "How to
  make a 1:1 video call" (1862285217468140, web): "During the call, you
  can mute or unmute your microphone ... or turn your camera off or on";
  "While on a voice call with a contact, you can request to switch to a
  video call. The contact you're voice calling can click Switch to switch
  the call or Decline"; "There is no auto-answer for video calls"; Data
  Saver: "the video you receive will be lower quality so the call uses
  less data". "How to use call waiting" (692484435227181): "Answer: End
  the call you're currently on and accept the incoming call, or Decline:
  Decline the incoming call and remain on the current call."
- **Signal** "Voice or Video Calling" (360007060492): "Tap the phone icon
  to start a voice call or the camera icon to start a video call"; "While
  on a call, tap the camera to show or hide video from your side of the
  call"; the call screen shows "Calling or Connecting", "Ringing", "Signal
  + timer". "Troubleshooting Calling" (360007060672): "Call showed No
  Answer and hung up".
- **Apple** "Use camera controls during a FaceTime call"
  (iphfb3d2a12b): "Switch to the rear camera: During a call ... tap your
  tile"; "tap the screen to show the controls", then the camera button to
  turn it off. "Make FaceTime calls" (iph7801d5771): if no answer, "Record
  a video message" or "Call Again". "While on a call" (iph3c9951d7):
  "Mute: Tap the Mute button"; "Talk handsfree: Tap the Audio button";
  "Use another app while on a call ... To return to the call, tap the
  green call indicator."
- **Google Meet** "Make Meet calls" (support.google.com/meet 14160292):
  "select Voice call or Video call"; someone not reachable: "You're
  calling someone who can't receive calls."
- **Teams** "Start a call from a chat": "Select Video call or Audio call
  to start a call"; "Entries for the calls will appear in your chat"; "Get to know the calling
  experience": call history "shows a list of past calls and missed calls",
  "Call back".
- **Android CallStyle** (developer.android.com, notifications/call-style):
  "Use this template to create incoming or ongoing call notifications";
  "Answer or Decline for incoming calls"; "the system automatically adding
  appropriate icons and text. Manual labeling of the buttons is not
  supported"; from Android 14 call notifications can be made
  non-dismissible. **Full-screen intent limits** (source.android.com):
  from Android 14 only "apps that provide calling and alarm
  functionalities" get USE_FULL_SCREEN_INTENT; granted, a locked or dark
  screen launches the app's full-screen call screen, an unlocked one shows
  a heads-up notification "with pill buttons". **Picture-in-picture**:
  "PiP is a special type of multi-window mode used for video playback,
  video calls, and navigation."
- **Apple CallKit** (developer.apple.com/documentation/callkit): "CallKit
  provides the calling interface"; "For incoming and outgoing calls,
  CallKit displays the same interfaces as the Phone app"; it "responds
  appropriately to system-level behaviors, such as Do Not Disturb".

| What | Apps | Agreement |
|---|---|---|
| Where a call starts | The chat's top bar, voice and video: WhatsApp, Signal, Teams. Google Meet: a Calls list ("On the left, click Calls"). Apple: no source quoted for a chat start. | **From the chat** (3 of 5 sources say so; none says otherwise for a chat app). |
| Ringing someone else's phone, locked | Apple: the system's call screen (CallKit). Android: the app's own full-screen call screen, launched by a full-screen intent, which Android allows calling apps (source.android.com fsi-limits); if the permission is refused, a heads-up notification for 60 s. CallStyle buttons the system labels. | **iPhone: the system's; Android: Scarab's own, showing only "Incoming call"** (platform rule). |
| Incoming, in the app | Decline left, Answer right: Signal. Video: "Answer without video": Signal, WhatsApp ("Turn off your video"). | Signal's layout. |
| Top of the call | Back or collapse arrow, the name, the status: Signal, Wire, Telegram. Back to the chat while the call goes on: Signal (back arrow), WhatsApp (message icon), Apple (another app, green indicator). | **Back arrow, name, status** (3 of 3 sources); **chat reachable during the call** (3 of 3 that say). |
| Status words | Calling / Connecting, Ringing, a timer: Signal, Wire, Telegram. Reconnecting: Signal. No answer: Signal. Busy: Telegram. Call ended: Telegram. | **Calling…, Ringing…, a timer, Reconnecting…** |
| Controls | A row at the bottom, **hang up last and red**: Signal, Wire, Telegram. Mute, camera, speaker in all three; labels under the buttons: Wire, Telegram. | **Bottom row: speaker, camera, mute, end** (2 of 3 order speaker first: Signal, Telegram). |
| Your own picture | Small, over the other person's: Signal, Telegram, FaceTime. Flip camera on it: Signal, Wire, FaceTime ("tap your tile"); Telegram swaps it into the bottom row. | **Flip on your own picture** (3 of 4). |
| Voice to video | Turn your camera on: Signal, Wire, Telegram. A request the other accepts: WhatsApp. | **Camera button** (3 of 4). |
| Connection | Good / Fair / Poor / No internet, and "Turn off other videos" (other people's video only; CallDetailsSheetContent.kt): Wire. Reconnecting: Signal, Telegram (STATE_RECONNECTING). Signal bars: Telegram. Less data for video: WhatsApp (Data Saver), Signal (Use less data). | 3 apps show or act on it. |
| A call while on a call | End and answer, or decline: WhatsApp. Calling out ends the other call after a confirm: Wire. | 2 apps. |
| No answer | No Answer: Signal. Call Again: Apple. A video message: WhatsApp, Apple. | |
| The chat's record | Outgoing, incoming, missed voice or video call: Signal; past and missed calls, Call back: Teams. | **A line in the chat** (2 of 2). |

What Scarab takes: calls start from the chat's top bar; on a locked
phone the call screen (the system's on iPhone, Scarab's own on Android)
says only "Incoming call" and shows nothing else of Scarab, and ending
the call returns to the lock screen (LOCK-SCREEN.md); in the app, Decline left
and Answer right, with Answer without video for a video call; at the top a
back arrow, the chat's title and the status (Calling…, Ringing…, a timer,
Reconnecting…); the bottom row speaker, camera, mute, end last and red,
each with a label; your own picture small, with flip on it; voice becomes
video by turning your camera on; the chat stays reachable during the
call; the chat records each call. Ours: the patient line on the call
(PATIENT-LINK.md; Grey 2026-12-19, "label consultant and patient in the
banner/chat"); the call's length on its line in the chat (Signal gives
none; a consult's length may matter to the note); a weak-connection line, as Wire and Telegram show one and
field links are weak (GATE2-CALLS-PLAN.md). Not taken: video messages
(calls and their content are not recorded, SPEC.md), reactions, screen
sharing, adding people (calls are two people, D20).

## 21. Taking a photo in a chat: what widely used apps and clinical systems do

For Tremulator's photos (SPEC.md: taken inside the EHR, saved straight to
the patient's chart as FHIR Media, never to the phone's gallery; the chat
carries a link; short video possible but rare; files not about a patient
are not in the first version; evidence PHOTOS-AND-DATA.md). Read
2026-12-20. Help pages rendered in headless Brave **[WEAK]**: WhatsApp,
Google Messages, Microsoft Teams, Signal, Apple (search summaries of the
iPhone and iPad guides; the page itself redirected, so **[UNVERIFIED]**).
Signal Android's own strings (signalapp/Signal-Android main,
app/src/main/res/values/strings.xml). Clinical systems from their own
guides: Epic Secure Chat Quick Start Guide (Epic, 2018–2019), Epic
Haiku/Canto guides (Houston Methodist "Capture and Review Patient Photos
and Media", created 11/5/2020; Washington University "Haiku for Android
Quick Start Guide v17"), Alberta Health Services Connect Care Manual
"Attaching Media (Objects) to Charts" (manual.connect-care.ca, read
2026-12-20), TigerConnect (training guides; Baptist Health South Florida
FAQ). Guidance: HIMSS-SIIM Enterprise Imaging Community whitepaper
(Petersilge 2022, J Digit Imaging 35:385, PMID 35146611, full text read,
PMC9156602) **[MODERATE]**; institutional policies (UAMS Administrative
Guide 2.1.26, revised 02/23/2022; USF Health "Photography, Videos, and
Audio Recordings of Patients" 2024; NYU Langone Photography Policy,
reissued 3/1/2025) **[WEAK]**, one institution each.

Sources:
- **WhatsApp** "How to send media, contacts, or location" (faq.whatsapp.com
  453914586839706, Android): "To take a photo or video, tap" the camera;
  "To attach a photo or video, press and hold" attach; under attach,
  "Camera to take a new photo or video with your camera" and "Gallery to
  select an existing photo or video from your phone"; "tap ... Standard
  quality or HD quality before" sending.
- **Google Messages** "Send photos, videos, or voice messages"
  (support.google.com/messages 6159880): "On the left of the text box, tap
  Attach"; "Tap Gallery, Camera, GIFs, or Files"; "(Optional for images)
  Tap the HD or HD+ button"; **"Photos or recordings that you take in
  Google Messages aren't saved on your device."**
- **Teams** (personal) "Take photos and videos to share": "Select the
  camera button next to the Type a message window"; "Swipe to select the
  type of photo or video"; "Select the Capture button"; "Use the options on
  the screen to edit your photo or video"; "select Send".
- **Signal** "View-once media" (360038443071): attach, choose, "switch to
  the view-once icon", Send. "Broadcast Media" (360044640011): "Tap the
  camera icon", "Capture an image or select media", "add a caption".
  Source strings: the review screen has "Add a message" and "Send"
  (MediaReviewFragment); the editor has "Draw", "Write text", "Blur",
  "Blur faces" (ImageEditorHud); leaving edits asks "Discard changes?
  You'll lose any changes you've made to this photo."
- **Apple Messages** (iPhone and iPad User Guides, search summaries, not
  read on the page): from a conversation, the camera; choose Photo or
  Video; take it; Done adds it to the message so a comment can be added,
  or send it straight away.
- **Epic Secure Chat** (Quick Start Guide, "Send an image from your
  phone"): "A Send Media pop-up appears with options to either take a new
  photo or attach an existing image"; "Take Photo ... Capture the image
  ... Press Send"; "Attach Image From Chart". On the desktop: "You can
  send an image from the patient's chart as part of a secure chat
  message ... A list of images within the patient's chart appears."
- **Epic Haiku/Canto** (Houston Methodist; WashU v17): from the patient's
  chart, "Capture Clinical Media"; "After taking a picture. Tap Use
  Photo"; "Select a Document Type, if necessary, add a Description. When
  complete you can add another picture or save"; review in Media Manager:
  search by "Document type", "The user who imported the file", "Keywords
  from the image's description", "The date".
- **Connect Care (Alberta, Epic)**: Haiku and Canto "should be the only
  tools used to gather and attach photographic images"; capture starts
  "when Haiku or Canto are opened to a specific patient chart"; secure
  chat: "Select a patient to attach to the message", then "the image icon
  just to the right of the message text box ... select from the patient
  chart media objects"; "Adherence to object naming and categorizing can
  make it much easier for other Connect Care users to find attached
  objects".
- **TigerConnect** (training guide): the message toolbox offers "Upload a
  picture from your camera roll" and "Take a picture using your device
  camera". Baptist Health South Florida FAQ: "TigerConnect images are not
  saved to the EHR legal medical record"; "If there is a need to record
  the image to the EHR ... please use the EHR Camera app instead";
  "Verbal consent should be obtained regardless of whether the patient
  consented at time of registration".
- **HIMSS-SIIM whitepaper** (PMID 35146611): "the photograph should not be
  stored in a photo library on the personal device"; sensitive images
  (areas "typically covered by undergarments") get "a viewer warning or
  role-based access"; gruesome images "a viewer warning"; consent "that
  addresses each potential use case ... is the cornerstone"; The Joint
  Commission expects informed consent when images are "used for purposes
  other than the indemnification, diagnosis or treatment of the patient";
  "Metadata requirements for clinical photographs have yet to be
  defined"; its proposed list (Table 1, "provocative and aspirational")
  includes operator, body part, laterality, date and time, "Gruesome/
  sensitive", "Consent to share (yes/no)", video or still.
- **Consent rules differ by institution.** UAMS 2.1.26: patients "should be
  asked to provide consent ... for treatment purposes. Verbal or written
  consent". USF Health: "Patient written consent is required prior to
  taking a photograph". NYU Langone: "Patient Consent is generally not
  required, but may be obtained, for clinical" photography; "consent is
  always required for any video recording"; "A patient's image may not be
  altered in any way to achieve anonymity and avoid the need for
  consent". NHS Scotland (PHOTOS-AND-DATA.md, section 5.2): "Apps should
  require users to be registered, patient details to be recorded, consent
  to be obtained". Cambron 2019 (PMID 31793894): consent documented for
  31.8% of 362 videos taken with an EHR-linked app.

| What | Apps and systems | Agreement |
|---|---|---|
| Where the camera starts | A camera button by the message box: WhatsApp, Teams, Signal, Apple. Behind Attach: Google Messages, WhatsApp, Epic Secure Chat (Send Media), TigerConnect (toolbox). Clinical capture opens from the patient's chart: Haiku, Connect Care. | **Camera by the box** (4); clinical capture **tied to the patient** (2 of 3 clinical: Haiku, Connect Care; TigerConnect also offers the camera roll). |
| Photo or video | One camera, choose Photo or Video: Teams (swipe), Apple; WhatsApp's camera takes both. | 3 of 3 that say. |
| A look before sending | Review, then Send: Signal ("Add a message", Send), Teams (edit, Send), Apple (Done or send), Epic Haiku ("Use Photo", then Save), WhatsApp (quality, send). | **Always a review step** (5 of 5). |
| Words with it | Caption or message: Signal, Apple **[UNVERIFIED]**. Description: Epic Haiku (with Document Type). Naming and categorising: Connect Care. (Teams's page says only that the camera sits next to the Type a message box.) | **A text line with the photo** (4, one unverified). |
| More than one | Epic Haiku ("add another picture"); WhatsApp ("select up to 100"); Signal ("Select other photos"). | 3. |
| An existing picture | The phone's gallery: WhatsApp, Google Messages, Signal, TigerConnect ("camera roll"). **The patient's chart**: Epic Secure Chat ("Attach Image From Chart"), Connect Care ("select from the patient chart media objects"). | Consumer apps: gallery; **clinical: the chart** (2 of 2). |
| Kept on the phone? | Not saved on the device: Google Messages (stated). Never in a photo library: HIMSS-SIIM, MFT, NHS Scotland. TigerConnect images not in the record (Baptist). | Ours already decided: never the gallery (SPEC.md); on the phone only in Scarab's own encrypted store, as the chart's copy (PHOTOS-AND-DATA.md). |
| Drawing on it | Draw, text, blur: Signal; "edit": Teams. None in the clinical guides read. NYU: not altered "to achieve anonymity". | Consumer only. |
| Consent | Varies: verbal or written (UAMS), written (USF), generally not for clinical care (NYU), verbal always (Baptist), the app should require it (NHS Scotland). HIMSS-SIIM: "Consent to share (yes/no)" on each image. | **No agreement on whether; agreement that each organisation decides.** |
| Sensitive or gruesome | A warning before it shows, set by the person taking it: HIMSS-SIIM. | 1 source (a whitepaper). |

What Scarab takes: a camera button by the message box in a chat about a
patient (4 apps; Epic and Connect Care tie capture to the patient), and
the patient's name and number on the camera screen itself, since the
photo goes into that chart (ours: wrong-patient filing is this screen's
error, as Similar name elsewhere); Photo or Video on the same camera
(3); a review before anything is saved or sent, with Add another (3:
Epic, WhatsApp, Signal), Retake (ours: no source read names it) and a
line saying what it shows (4); the patient's chart, not the
phone's gallery, as the place to pick an existing picture (Epic, Connect
Care); nothing in the phone's gallery or files: the only copy on the
phone is the chart's own, in Scarab's encrypted store (SPEC.md,
PHOTOS-AND-DATA.md; Google Messages keeps in-app photos off the device).
Corrected 2026-12-20 after a fresh review: the text line was counted 5
with Teams, tied-to-the-patient 3 of 3, and Retake was credited to
Epic, WhatsApp and Signal. Consent:
the organisation decides whether the app asks (no agreement); when it
asks, one required question, "Did the patient agree?", with "Yes" or
"Could not ask", stored with the photo (HIMSS-SIIM "Consent to share",
NHS Scotland 5.2). How that is stored in FHIR is unknown: no
element for it in R4B Media (read in the R4B 4.3.0 package), and one web
search on 2026-12-20 found no implementation guide that defines it; to
be settled before the build. Not taken in the first
version: drawing, text or blur on the photo (consumer only, and NYU
forbids altering it to avoid consent); quality choice (ours: the chart
keeps what the camera took); the sensitive-image warning (one source;
noted for Grey).
