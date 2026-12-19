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
  tap Done/Save"; how their forms are laid out is not written down. Apple's
  iOS 27 page draws its Done button as a filled blue checkmark (the
  page's icon image); the screenshots below show a text "Done". Filled from
  screenshots Grey took on his iPhone, 2026-12-19: iPhone Contacts and
  WhatsApp for iPhone, both the *edit* form of an existing contact (the
  new-contact form was not shot), on an iOS that WhatsApp says needs an
  update. The screenshots show real contacts and are not kept in the repo.
  WhatsApp for Android was not seen.

| Question | What they do | Majority |
|---|---|---|
| Search before adding | DHIS2: "you first must search to see if they exist"; search button turns into Add. CommCare: a link to the registration form "will always appear in the case list", also under a search. Simple and OpenMRS search first. Google Contacts: search bar on top, add button separate. M3: search bar "at the top of the content". iPhone Contacts (iOS 27 help page): search field at the bottom of the list; Grey's screenshot (an older iOS) has it at the top, under the title. WhatsApp for iPhone (screenshot): the New chat sheet has search at the top, above "New contact". | Search first; offer "add" from a search that found nothing (scarab does this: patients-v15). |
| Fields shown at first | Google Contacts: first, last, company, phone; email, birthday, address, label behind full-width "Add ..." buttons. Samsung: "Add phone number", "Add email"; "View more" for "dates, groups, relationships". iPhone Contacts (screenshot of a contact with a middle name): name rows, company; each phone and email row has an "add phone" / "add email" row (green plus) under it; more rows ("add pronouns") below the fold. WhatsApp for iPhone (screenshot): first and last name in one card, phone with a country picker, then "Add username" and "Add birthday" rows. Apple: "Present a text field only when necessary". Baymard: hiding a rarely used field behind a link tested well, and the link alone told users it was optional. NN/g: at most 1–2 optional fields, labelled. | Show what is needed; put rarely used optional fields behind "Add ..." buttons. |
| One column | Baymard: two-column forms "never recommended"; 2–3 boxes on one line only for one value (date, name). OHS, CHT, NN/g agree. | One column; day/month/year may share a line. |
| Box width on a phone | Google Contacts: every box from x 132 to 948 px (297 dp at 440 dpi), and the "Add email/birthday/address/label" buttons on the same two edges; "Add phone" is a short text link under the phone box (emulator, 2026-12-17). Simple: every box `match_parent`; age and birth date share one row by weight 0.6 : 1, filling it. OpenMRS 3: sex and birth blocks full width on a phone, half width only on desktop (`halfWidthInDesktopView` in the sex and birth components). M3 text fields: "For compact breakpoints, text fields can span the full width of the display"; not on large screens. Apple: "match the size of a text field to the quantity of anticipated text" but "use consistent widths to create a more organized layout". GOV.UK sizes each box to its answer (what Scarab copied first: names 224, phone 224, date boxes 72/88), which left four different right edges. | Every box and button shares the form's edges on a phone; boxes on one row split it evenly. |
| Labels | M3: "Every text field should have a label"; it "moves from the middle of the text field to the top" when selected; outlined fields suit forms with many fields. Apple: placeholder disappears, so a separate label helps. OHS: label "moves from the middle of the text field to the top". Google Contacts the same. NN/g: floating labels beat placeholders, but labels above the box are best if there is room. CHT: no hint text inside boxes. iPhone Contacts and WhatsApp for iPhone (screenshots): a filled box shows only its value, with no label (the name rows do not say first or last); iPhone Contacts shows grey hint text in an empty row ("Company"). The two dissenters, both iPhone. | Label inside the box that floats up (Android platform default); never hint text as the only label. |
| Optional vs required | Baymard: mark both; marking only optional caused 32% to hit an error. CHT and OHS: mark optional when most are required. M3: asterisk on required fields, explained once at the top. | Mark optional fields "(optional)"; say "required" in the error. |
| Few choices | CHT: stack radio buttons in one column; dropdown only from 7 options. OHS: radios, dropdown above ~10. OpenMRS: 4 sex radios stacked. | Stacked radios for 3–6 options (scarab's sex choice). |
| Birth date | OHS: type the date, no calendar for birth dates; an "unknown birth date" checkbox. Simple: age OR date on one line. OpenMRS: "Date of birth known?" then estimated years/months. | Typed date; an age when the date is unknown. |
| Errors | OHS: show an error right after the field, not first at submit; colour, icon and words. Apple: "verify values as soon as people enter them". M3 full-screen dialog: errors "inline where they occur"; "Show all errors on the page at once"; error icon "strongly recommended". DHIS2: on save, lists missing fields and marks their sections. | Say what is wrong at the field, and on Save bring the first one into view. |
| Save | Top: Google Contacts (filled "Save" in the top bar, X to close); M3 full-screen dialog ("To save ... use Save", close X the only navigation in the app bar; full-screen dialogs "for compact breakpoints only"); Apple (dismiss button "in the top toolbar"). Bottom: OHS (Back/Next/Submit "anchored at the bottom"), DHIS2 (save icon bottom right), Simple, CHT (Submit at the bottom of the summary). Also top: iPhone Contacts and WhatsApp for iPhone (screenshots): Cancel at the top left, Done at the top right of the form; On the unedited form iPhone Contacts shows Done greyed out; WhatsApp's Done is active. Samsung, WhatsApp for Android: position not stated. | **Split by kind of app**: platform guides and phone contacts put it at the top; health data-entry apps at the bottom. |
| Label of the save button | M3: say what happens, "like Send or Create"; avoid "Done, OK, or Close"; "Don't disable the confirmation button". Against: iPhone Contacts and WhatsApp for iPhone label it "Done", and iPhone Contacts greys it out on an unedited form (screenshots). Google Contacts: "Save". | A verb for the result; never disabled (M3 is a design guide; the two iPhone apps are single observations). |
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

### 16a. Wider check before building (2026-12-19)

Grey, 2026-12-19: the 2026-12-18 calls were thinking aloud, not rules; reason it
through, compare more apps in and out of health, and ask the other sessions. Four
more apps and Android's own Settings, each read first-hand; the other sessions' answers
follow. A second reader checked it against the same sources the same day; its nine
corrections are applied.

- **Joplin** (notes, open source; laurent22/joplin master):
  `packages/app-mobile/components/SideMenuContent/SideMenuContent.tsx` lines 390-416,
  `packages/lib/Synchronizer.ts` reportToLines and lines 1020-1047,
  `packages/app-mobile/components/ScreenHeader/WarningBanner.tsx` lines 171-172,
  `packages/lib/services/ReportService.ts` lines 191-261 and 379-386,
  `packages/lib/models/settings/builtInMetadata.ts` line 1938.
- **OpenSRP FHIR Core** (health, FHIR on Android; opensrp/fhircore):
  `engine/src/main/res/values/strings.xml`, `quest/.../ui/main/components/AppDrawer.kt`
  lines 345-395, `quest/.../ui/usersetting/UserSettingInsightScreen.kt`,
  `ApplicationConfiguration.kt` line 35, `SyncBroadcaster.kt` line 91,
  `DateTimeExtension.kt` line 44.
- **Dynamics 365 Field Service mobile**: learn.microsoft.com
  `dynamics365/field-service/mobile-power-app-system-offline-sync` and
  `power-apps/mobile/offline-sync-icon`.
- **ArcGIS Field Maps** (iOS): doc.esri.com `arcgis-field-maps/latest/use-maps/sync`.
- **Android Settings, account sync** (aosp-mirror/platform_packages_apps_settings,
  `accounts/AccountSyncSettings.java` lines 472-473 and 596-600).
- Not read: Salesforce's offline-edit page (403); Slack and OneDrive (no help page on
  queued or failed items found).

| Question | What the four add | With section 16 |
|---|---|---|
| When it syncs | Field Maps every 15 min while on screen and connected; Dynamics a timer per table, as short as 5 min or as long as 1 day (its default not given); Joplin every 5 min by default, and by hand; FHIR Core every 15 min by default, and by hand from the menu. | Eight sync on a timer: Simple 16 min, CHT 5, SORMAS 10, DHIS2 1 day, Field Maps 15, Joplin 5, FHIR Core 15, Dynamics 5 min-1 day. Not checked that each timer also pulls, nor whether ODK or CommCare pull at all. |
| Last-synced time | Android Settings: date, year and time ("Last synced %1$s", FORMAT_SHOW_DATE, YEAR, TIME); Joplin "Completed: <date time>"; Dynamics "last date and time"; FHIR Core always in the side menu, "EEE, MMM dd - hh:mm a" (date, no year). | Four show the date with the time, one (Android) the year too; CHT's picture shows a time alone ("Last sync 09:40"); Simple a relative time ("Synced 5 min ago"). |
| Where the status sits | Joplin and FHIR Core: side menu; Dynamics: an icon always in the main navigation; Field Maps: on each map's card. | Still split. |
| When it warns | FHIR Core: the menu's sync row turns the warning colour with an error icon as soon as anything is unsynced (AppDrawer.kt 347-391). | Now 2 warn on anything waiting (CHT, FHIR Core), 1 on time alone, 1 on time or a count. |
| Waiting changes | FHIR Core: "There's some unsynced data", then an "Unsynced Resources" count by type; Dynamics: one count; Field Maps: count on the map card; Joplin: counts of synced/total by type. | A count in 7 of 12 apps (Android Settings left out: it counts nothing); each change marked in place in 3, listed in 3 (ODK, CommCare, Field Maps: "In the panel, review the edits you made"). |
| An item that cannot sync | Joplin: banner "Some items cannot be synchronised. Press for more info." whenever an item is held back: a refusal, but also timeouts, files over the size limit and the like; the Status screen lists each with the raw error ("could not be uploaded: %s", Synchronizer.ts 1020-1047), Retry and Ignore; the side menu shows "Last error: %s", up to 500 characters of it. Dynamics: "a sync conflict error"; the Device Status page shows "any error message", whose words not said; admins see Settings > Sync Errors. Field Maps: no reason on screen, only a log to switch on and share with an administrator. | A banner only when something will not go by waiting: Joplin, close to sync-v1. Joplin shows the server's raw words; the others' wording is unknown. So showing our own words (below) rests on FHIRant's and HIPAA's answers, not on the apps. |
| Shared phones | None of the four says. | No evidence: a decision from reasoning. |

What the other sessions said (2026-12-19):
- FHIRant: the refusal's stored answer is the first 300 characters of the main
  server's raw OperationOutcome JSON, English only, may be cut mid-JSON; not for the
  screen. Show our words from its status and the record; keep the raw answer behind
  Details. fhirant will add the issue code as its own field. There is no live update
  from the main server yet (SYNC-PLAN F2/S3 not built): records come down only during a
  sync run, and Scarab runs one only at join, sign-in and after a save. fhirant keeps
  no last-good time yet; it will add one.
- FHIRant: count every change on the phone not yet up, grouped by who saved it; a
  record is held as a whole, so one person's held change keeps another's back.
- Miami screens: count only the signed-in person's, as the Lock dialog does.
- HIPAA: show a colleague's change only if the signed-in person could open that record
  in the chart (164.514(d)(2)); fold the rest into one count with no patient or type;
  log each view of the Sync page (164.312(b)); the window already blocks screenshots.
- Tremulator: chat messages go by fhirant's mailbox, not this sync: keep them off the
  Sync page; consult orders and chart photos are records and belong on it. The banner
  goes on the Messages list, never inside an open chat.

**What changes from sync-v1:**
1. No timer. SYNC-PLAN (approved 2026-12-06) keeps the phone connected to the main
   server: a live socket, a sync after each save, catch-up on reconnect, app open or a
   gap in message numbers (S3, F2). Grey, 2026-12-19, again: sockets, not periodic
   sync. A timer was proposed from the timers above and taken out the same day. The
   apps' timers are what they built; they do not override an approved design. What the
   socket needs, as work items with FHIRant: fhirant has `GET /ws` (websocket_handler.dart:
   "bind :id", then "ping :id" on each matching write, no record in it), but the
   person's main-server token stays inside fhirant's MainServerSync, no Scarab role has
   a Subscription scope, nothing creates or removes a Subscription per person, and F2's
   form (Backport 1.1.0, the record in the message, numbered messages) is not built.
   Catch-up when the network comes back is built now.
2. The time alone when it is today; otherwise the date, always with its year, and the
   time (Scarab's rule that a date is never shown without its year; Messages does the
   same).
3. A refusal shows our words, by the main server's status, never its raw answer; the
   raw answer sits behind Details, for whoever looks after the main server. Joplin shows
   raw errors; we do not, because fhirant's answer is cut-off English JSON that may
   quote other records (FHIRant, HIPAA).
4. "Not synced" when anything on this phone has not reached the main server, whoever
   saved it: losing or wiping the phone loses it either way. The page says whose: yours
   first, then "N wait for Okello to sign in"; rows the person could not open in the
   chart become one count. The Lock dialog keeps counting only what this person can send.
5. Each view of the Sync page is logged, as chart pages are: one AuditEvent per
   patient named, as IHE Basic Audit Log Patterns 1.1.4 PatientQuery asks ("one
   AuditEvent is created for every Patient identified", read in
   StructureDefinition-IHE.BasicAudit.PatientQuery.json).

**After review (2026-12-19), Miami screens and a fresh reviewer:**
- Her own refusal speaks to her ("does not let you make this change"); others' stay
  in the third person. Try again only on her own: another person's change goes up only
  while they are signed in ("Sent again when Okello signs in").
- An account's own record (Practitioner) is named by whose it is: "Your account",
  "Okello's account".
- Details opens to the main server's body alone and closes with "Hide details".
- No heading over nothing waiting; under "Not synced" the line is "Last synced <time>".
- Banner ends "...but are not sent." beside Review.
- Others' refused changes the person may not open are counted as refused, apart from
  waiting ones; the person's own changes are always listed.
- New reasons: turned away by the main server (refused or deactivated there, by
  fhirant's code), and a failed sync with nothing listed.
- Kept: the year on every date, against "year only when not this year" (Scarab's rule).
