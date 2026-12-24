# Screen: Messages, the conversation list (deep dive)

Tremulator feature F01's first screen (tremulator docs/features.json).
Started 2026-12-18. Every line names its source; "unknown" means unknown.
The conversation itself and the staff picker are their own deep dives,
next.

## 1. What this screen has to do

1. Get from the patient list to messages in one tap, and see from anywhere
   in the hub that something is unread.
2. Show every conversation: who it is with, the patient if it is about one,
   the last message, when, and how many are unread.
3. Start a chat with one person or several (picked from the staff list).
4. Find a conversation by name or word.
5. On a wide screen, keep the list in view while a conversation is open.

Settled elsewhere and not reopened here (tremulator docs/SPEC.md):
messaging opens to this list; rows show who, the patient's name and a
second identifier, the last message, its time and an unread count;
consult requests not yet accepted sit at the top; pin and archive; any new
message brings a chat back from the archive; notifications say only "New
message".

## 2. Who uses it, where

Clinicians in the group, and specialists the group adds (SPEC.md, "Who").
Messages shows only to a person who may read Communication. Today that is
the clinician role: lib/core/security/access.dart lists Communication and
CommunicationRequest among the clinical types, and registration gets only
Patient, RelatedPerson and List (Grey 2026-12-14, ACCESS-ROLES). Roles add
up (roles.dart), so a person who is both sees Messages. Decide from the
permission, never from the role's name (Miami screens, 2026-12-18). Field clinicians
on phones; the command center "is usually on a computer. But could be on a
phone or tablet in theory" (Grey, 2026-12-16; SPEC.md line 41 paraphrases
it).

## 3. Evidence

UI-EVIDENCE.md §15 (this change). In short:

- Where messaging sits, in apps whose main job is something else, read
  first-hand: **an icon at the top** in 5 (LinkedIn, Pinterest, Strava,
  Doximity, Epic Rover's top banner); **the bottom bar** in 2 (Instagram,
  moved there in 2025 "for easier access"; Nextdoor). The two clinical
  apps (Doximity, Epic Rover) use the icon at the top.
- Material 3: a navigation bar holds 3 to 5 destinations and should not be
  used for fewer than 3. Scarab's hub has 2.
- Unread: a **count badge** on the way in (TigerConnect, Material 3, Apple;
  LinkedIn on desktop); Material 3 hides it while that destination is open.
- New chat: **top right** in 5 apps (Instagram, Pinterest, Strava,
  Doximity, TigerConnect on iPhone); bottom right in TigerConnect on
  Android, which is where Material 3 puts its floating action button on
  phones.
- Rows: round avatar, name, supporting text up to three lines, time and
  unread count at the end, unread in bold (Epic, TigerConnect, Material 3
  lists). Three-line rows are 88 dp (Flutter ListTile).
- Wide screens: Material 3's list-detail layout, whose first example is
  "a series of conversations and a text message".

## 4. Proposed layout (prototype: the-tinkering messages-v1)

| Width | Navigation | Panes | New chat |
|---|---|---|---|
| under 600 dp | Bottom bar: Patients · Lists · **Messages**, count badge on Messages | The list | "Start chat" button, bottom right (in place of "New patient" on this tab). Most apps put "new" at the top right; this follows Material 3 on Android (TigerConnect's Android app does the same) and Scarab's New patient button. |
| 600–839 dp | Rail, same three | The list; a conversation replaces it, with back | At the top of the rail |
| 840 dp and wider | Rail | List on the left, the open conversation on the right; "Pick a conversation" when none is open | At the top of the rail |

The list, top to bottom, as patients-v15's list: a search box (no visible
title; the selected destination says where you are); consult requests not
yet accepted (SPEC.md: they "sit at the top"); pinned conversations; then
newest first.

A row (88 dp, three lines; 72 dp when it is not about a patient):

- Left: round avatar with initials (a group shows a group icon).
- Line 1: who (or the group's name), bold when unread; time on the right.
- Line 2: the patient, name then record number (never split across
  lines), when the conversation is
  about one (the patient rule, tremulator PATIENT-LINK.md: similar names
  are marked).
- Line 3: the last message on one line, cut with "…"; the unread count on
  the right. A pin icon on the right for pinned rows.
- Switching tabs keeps Messages as it was: the open conversation and the
  search survive a trip to Patients and back; tapping Messages while on it
  scrolls to the top. Material 3 navigation bar: "an app that requires
  frequent switching between sections should preserve each section's
  state"; "Re-selecting the currently active destination should reset the
  scroll position to the top of the page." (The hub today clears the open
  item when the tab changes; that stays as it is for Patients and Lists.)
- What a screen reader hears on the tab: "Messages, 2 unread". Flutter's
  NavigationDestination merges its icon's semantics (MergeSemantics,
  navigation_bar.dart line 303), and Badge adds no words of its own, so the
  build sets the label explicitly and a widget test reads it back.
- When the text is large, names and the patient line wrap between words
  rather than cut off; the time, the consult tag, the count and the pin
  move onto lines of their own.

Empty: "No conversations yet" and the Start chat button.

Measured on the prototype (the-tinkering messages-v1) with Flutter's own
Roboto files: at 412x915 all 7 sample conversations fit above the
navigation bar, 169 px blank below; at 360x640, 5 whole rows, and the Start
chat button covers the right end of 2. Rows 72 px without a patient, 88
with one, 108 when "Similar name" needs its own line. At 200% text nothing
is cut off, but rows grow to 216-374 px at 412x915 (1 whole row on screen)
and 216-462 px at 360x640 (none whole). A screen reader hears everything
the row shows, the number and "Similar name" included. Flow check 232/232
at 360x640, 412x915, 640x360, 820x1180, 1440x900, and 412x915 and 360x640
at 200% text; each of 15 deliberately broken copies fails it
(tool/break-messages-v1.py).

Found on the way, not this screen: patients-v15's table, which the hub is
built from, scrolls sideways on a phone turned sideways (640x360, page
795 px wide).

## 5. Hazards

- Wrong patient: a row about a patient always shows a second identifier.
- Someone reads over a shoulder: the list shows message text, as every chat
  app surveyed does; it is behind Scarab's sign-in and its 15-minute lock.
  The notification says only "New message" (SPEC.md).
- An unread message lost in the archive: any new message brings the chat
  back (our rule; WhatsApp's default is the opposite, UI-EVIDENCE §15).

## 6. Decision owed

Where Messages goes. **Decided: A** (Grey, 2026-12-18: "I think bottom is ok"). Miami
screens agreed the layout 2026-12-18. The
options as they were put to him:

- **A. A third destination** in the bottom bar and rail, after Patients and
  Lists, with a count badge (drawn: messages-v1). For: Instagram and
  Nextdoor do it; it brings the bar to Material 3's 3 to 5 destinations.
  My reading, not a source: talking to colleagues is a main use here, and
  Instagram moved messaging to its bar once messaging became its main use.
  Against: the less common pattern (2 of 7).
- **B. An icon at the top**, beside the account button on the search bar,
  with a count badge (not drawn). For: the commoner pattern (5 of 7),
  including both clinical apps counted (Doximity, Epic Rover). Against: the
  hub keeps 2 destinations, below Material 3's minimum of 3 (as today).
  My reading: a top icon is out of a one-handed thumb's easy reach (Le
  2018, §2.2: the far top corner could not be reached without a change of
  grip), though Hoober (§2.1) found the top-corner back button is often
  the most-used control.

Recommended: A, on Material 3's rule and on my reading above; the count
of apps favours B. Either way this changes F01's first step, which says
"opens Messaging from Scarab's menu".

Known gap in messages-v1: on a wide screen, searching hides the open
conversation's row while the right pane still shows it.

## 7. New chat: picking people (prototype: the-tinkering messages-v2)

What it has to do: start a chat with one person or several from the staff
list (SPEC.md). Asking a specialty is not here: it is a consult order from
the patient's chart, sent to that specialty's on-duty team (SPEC.md). A
chat started here is about no patient; one can be attached later
(PATIENT-LINK.md). Evidence: UI-EVIDENCE §17.

| Width | Where New chat opens |
|---|---|
| under 600 dp | Fills the screen, back arrow, no bottom bar (as an open conversation) |
| 600–839 dp | Replaces the list, back arrow; the rail stays |
| 840 dp and wider | The right pane, in the conversation's place, with a close X; the list stays on the left |

Top to bottom:

- **To**, a field that takes a name; the cursor is in it when the screen
  opens. Chosen people sit in it as chips (Material 3 input chips), each
  with an X. Backspace in the empty field selects the last chip; Backspace
  again removes it; Escape or typing lets it go (Material 3). Enter chooses
  the first match (Material 3: typed text becomes a chip). A screen reader
  hears each choice, selection and removal.
- Before anything is typed: **Recent** (people you have a one-to-one chat
  with, newest first), then **Everyone**, A to Z. Typing narrows to names or
  occupations that match, accents and case ignored, without the headings.
  Nobody matches: "No one on the staff list matches "…"."
- A row, as patients' rows are (Grey, 2026-12-18: "Probably similar
  things to patients. Should/could have a picture of the provider, I think
  a similar name warning is helpful ... We could also put specialty"): the
  person's photo (initials when there is none), name, occupation (ISCO-08
  title, as on the people screen) then specialty where there is one, and
  "Similar name" when another person on the staff list has a similar name
  (the patients' own name check). 72 dp; 88-112 dp when the line wraps or
  carries "Similar name". Specialty is FHIR PractitionerRole.specialty,
  preferred binding the Practice Setting Code Value Set (SNOMED CT; R4B
  4.3.0 package, read 2026-12-18); photo is Practitioner.photo. Typing
  searches the specialty too. A chosen person with a similar name shows
  the specialty (or occupation) in their chip: "Paul Etienne (General
  medicine)". Tapping chooses (the initials turn to a tick, a screen
  reader hears "chosen") or un-chooses; the typed text clears and the
  cursor goes back to To. Chosen with the keyboard from the full list, the
  focus stays on the row, to choose the next. Yourself and people who
  cannot message (registration only) are never listed, Recent included.
- With two or more chosen: **Group name (optional)**, with "If blank:"
  and the members' names (WhatsApp's default).
- Under the list: "To ask a specialty, request a consult from the
  patient's chart." Our wording, so nobody hunts for a specialty here.
- **Message** box at the bottom, growing to six lines, and Send (writing
  on this screen: Apple, Google, Teams, Epic; Instagram, WhatsApp,
  TigerConnect and Signal open the chat first: 4 and 4). Send is
  never greyed out (Material 3, UI-EVIDENCE §14); it says what is missing,
  next to what is missing: "Choose who to send it to." under To, "Write a
  message first." over the box. Sending opens the chat.
- Large text on a short screen: pinned to the bottom, the box would cover
  To, so once it would take more than a third of the screen, or be
  narrower than its hint "Message", it sits under To, above the list, full
  width with Send under it (our rule; the narrow case found by Miami
  screens at 360x640, 200% text, where the hint broke as "Messag/e").
- Our rule, unsourced: one person you already have a one-to-one chat with
  that is about no patient: the message goes into that chat. A group chat
  is never reused this way.

Leaving (back, another conversation, another tab) keeps who was chosen and
what was written; Start chat brings it back (Google keeps a draft on Back).
Emptied, nothing is kept.

Measured (Flutter's Roboto files; tool/flow-messages-v2.mjs): before
scrolling, 4 people whole at 360x640, 7 at 412x915, 11 at 820x1180, 8 at
1440x900, 1 at 640x360 (phone turned). At 200% text rows are 144-392 px: 1
person whole at 412x915, none at 360x640 or 640x360; on the turned phone the
box sits under To. Nothing is cut off or covered. Flow check 634/634 at
eight sizes (five, plus three at 200% text); each of 38 broken copies fails
it (tool/break-messages-v2.py).

Hazards:
- The wrong person. The first message is written on this screen and goes
  as soon as Send is pressed, before the chat's title is seen; what guards
  it is the To field, with each person's full name, kept above the box
  while writing; a chip for someone with a similar name carries their
  specialty (or occupation).
  Staff with similar names are marked "Similar name", as patients are
  (Grey's decision, 2026-12-18; no app or study asks for it: none of the 9
  apps, and Miami screens' six PubMed searches found nothing, while a
  known-positive search on wrong-patient orders returned 35). The photo and
  the specialty tell two of them apart.
- A message sent to nobody or empty: Send says what is missing instead of
  being greyed out.

Needed elsewhere: Scarab's staff record holds name, occupation and roles
only. The photo and the specialty need fields on the people screens
(the-tinkering people-v2) and on the roster Tremulator reads; that is a
change to those screens, to agree with whoever owns them.

Not drawn: a chat started from a chart (it starts tied to that patient,
and could suggest the care team first, as Epic does); an outside
specialist on the staff list.

## 8. A conversation (prototype: the-tinkering messages-v3)

What it has to do: read and write a chat; show what each sent message has
reached (D9: delivered and seen); show the patient it is about and open the
chart in one tap (PATIENT-LINK.md); show a consult's state, set only by the
consulting team (SPEC.md); start a voice or video call with one person
(SPEC.md: calls are two people in the first version); say how long
messages are kept (SPEC.md, D8). Evidence: UI-EVIDENCE §18 (6 apps).

| Width | Where it opens |
|---|---|
| under 600 dp | Fills the screen, back arrow, no bottom bar |
| 600–839 dp | Replaces the list, back arrow; the rail stays |
| 840 dp and wider | The right pane; the list stays on the left |

Top to bottom:

- **Top bar**: back, then the chat's name with one line under it: a
  person's specialty, or their occupation when there is none (the same
  rule as New chat's chips, so two Paul Etiennes read apart); a group's
  number of people. Tapping it opens the chat's details (4 of 5 apps);
  the details are the next screen. Voice and video call buttons at the
  end, only in a chat with one other person (hiding them in groups is
  ours). With large text on a narrow screen the call buttons go under the
  name.
- **The patient**, when there is one: "About" and the name, then the
  number on its own line with Similar name beside it, as on the patient
  rows (Miami screens review: no dot left hanging), and "Open chart". The
  number is never broken across lines. One tap opens the chart.
- **The consult**, when it is one: its specialty, its state in words
  (Ordered, not yet accepted; Ordered, accepted by …; Following; Signed
  off) and the three steps marked. The consulting team sees one button,
  Mark Following, then Sign off; the person who ordered it sees the state
  only. Each change adds a line to the chat ("You marked the consult
  Following · 08:30"). The snackbar offers Undo while that chat is open;
  Undo takes back the state and its own line, and keeps anything written
  since (FHIR R4B Task allows "back to "in-progress" from ... "completed"",
  read on hl7.org/fhir/R4B/task.html 2026-12-18; Undo itself is ours).
  After a change the focus moves to the next button, or to the state.
  Writing in the chat never changes the state (Grey 2026-12-17).
- **The messages**, oldest at the top. The first line says how long they
  are kept: "Messages are deleted 10 days after they are sent. Anything
  that matters goes in the chart." The number is the organisation's,
  set by its enrollers for everyone (SPEC.md); the line is ours (no app
  counted puts it at the top). Days are marked (Today, Yesterday, then
  the date). Mine are on the right and theirs on the left. In a group or
  a consult, the sender's name sits over the first of each run.
  - Under each message: its time and the days it has left ("06:30 · 9
    days left": TigerConnect shows "30 days left" on each message, Signal
    a countdown). "9 days left" and the status never break inside; at
    large text they go to the next line whole.
  - Under mine also Sending, Sent, Delivered or Seen. All 6 apps put a
    mark on your own message. I use words, as Apple and TigerConnect do,
    because they need no colour or key.
  - In a group, "Seen by 2 of 4" (TigerConnect's "1/3 Read"); who saw it
    is in the message's details (4 of 4 apps that say let you find who).
  - Offline, "Not sent yet" (WhatsApp's clock; the words are ours).
  - The consult order shows as the first message, labelled "Consult
    order".
  - A photo shows as a link: "Photo: ECG, in Marie Jean-Baptiste's
    chart", "Open in chart". No copy is sent (SPEC.md).
  - Screen readers hear "Message sent", "Seen by …" and each consult
    change from a live region outside the redrawn list (ours).
- **Message details**: tap the time, or press and hold the message
  (WhatsApp, Signal). For mine: each person, delivered when, seen when,
  or "Not seen yet". For any message: the day and time it will be
  deleted "on every phone and the server" (TigerConnect shows a message's
  lifespan here too).
- **The box**: a camera (only in a chat about a patient), the message
  box, and Send.
  - The camera shows only there because files not about a patient are
    not in the first version (SPEC.md). The camera itself is designed
    later.
  - The box grows to six lines, at most a third of the screen, then
    scrolls.
  - Send with nothing written says "Write a message first."
  - Each chat keeps its own unsent text.
- **A consult request not yet accepted**: "Accept to reply. Daniel Moïse
  ordered this consult." and Accept, in the box's place.
  - Accepting opens the chat with the person who ordered it (SPEC.md).
  - The chat then takes their name, and their specialty shows under it.
  - The chat adds "You accepted the consult", and the call buttons
    appear.

Pinned while reading: what is pinned takes at most half the screen, and
the box at most a third. All of this rule is ours, on the same idea as New
chat's box rule.
- First choice: the top bar, the patient and the box.
- Next: the top bar scrolls away; the patient and the box stay.
- Last: nothing is pinned. The chat is one page, with the box at the end
  and the newest message directly above it. Over the box: "To Paul
  Etienne", then the patient with number and Similar name (Miami screens
  review: sending to the wrong colleague is the error this screen can
  cause, so who it goes to stays next to where you write, as well as which
  patient). The back arrow scrolls away with the top bar; the phone's own
  back (Android back button or gesture, iOS swipe) still works.
- The box's side padding is 12 dp, so "Message" fits beside camera and
  Send at 200% text on a turned phone and the lines over it fit on the
  screen with it.

Measured (Flutter's Roboto files; tool/flow-messages-v3.mjs):
- Room for messages between what is pinned, in a chat about a patient:
  424 px at 360x640, 699 at 412x915, 995 at 820x1180, 715 at 1440x900.
- At 640x360 the top bar scrolls away, leaving 239 px.
- At 200% text, in a chat about a patient, nothing is pinned at any of the
  three phone sizes. A group chat at 412x915 keeps its top bar and box
  (554 px between).
- A group chat of 4 messages shows all 4 whole at 360x640 and wider, and
  1 at 640x360.
- Nothing is cut off, covered or scrolls sideways.
- Flow check 822/822 at eight sizes.
- New chat's checks on v3's data: 682/682 (tool/flow-messages-v3-newchat.mjs).
- Each of 58 broken copies fails a check (tool/break-messages-v3.py).

Hazards:
- The wrong patient. The patient line stays on screen while writing. When
  nothing can be pinned (200% text on a phone), it is at the top of the
  page and named again over the box.
- A consult closed by accident. Sign off has Undo while the chat is open;
  writing a note or a message never closes it.
- Seen read as agreed. Seen means the message was shown in the open chat
  on their phone (Teams: seeing it in a notification does not count). It
  says nothing about acting on it.

Not drawn:
- the chat's details (people, add, leave, the patient, attaching a
  patient);
- the call screen;
- the camera;
- replying to or forwarding one message;
- copying a message;
- notifications;
- a message arriving while the chat is open.

## 9. A chat's details (prototype: the-tinkering messages-v4)

What it has to do: show who is in a chat and let any member add people
(GROUPS.md: nobody adds themselves); offer up to 100 recent messages to
someone added (GROUPS.md, Grey 2026-12-17); let anyone leave; show the
patient, attach one or change it, everyone told (PATIENT-LINK.md); say
how long messages are kept (SPEC.md). Evidence: UI-EVIDENCE §19 (9 apps).

Opens from the chat's name at the top (6 of 9 apps), in the conversation's
place, with a back arrow, at every width (as a message's details do). Back
returns to the chat with focus on its name.

Top to bottom:

- **Head**: the chat's picture and name, and under it a person's
  occupation and specialty or a group's number of people. A consult is
  headed by the consult ("Cardiology consult"), the other party labelled
  under it by role: "Consultant: <name>" for the asker, "Ordered by
  <name>" for the consultant (Grey, 2026-12-19: "We should definitely
  label consultant and patient in the banner/chat"; Miami screens review:
  staff and patient names collide). The same in the chat list and the
  chat's top bar; the patient line reads "Patient: <name>" everywhere. A group's name
  can be changed (7 of 9 apps); everyone is told in the chat (Signal).
  Left blank, the chat takes its members' names.
- **Patient**: name, number, Similar name, Open chart. A chat's patient is
  never changed: for another patient, start a new chat (a consult: order a
  new consult). Grey, 2026-12-19: "You can't change a chat about a
  patient. If it's the wrong patient, then you have to create a new chat.
  Because otherwise you could multiple patients in a single chat, that's
  confusing and dangerous." A chat about no patient: Attach a patient,
  from patient search (PATIENT-LINK.md; Epic attaches while writing a
  message); everyone is told.
- **People**: Add people first, then each person as a New chat row (photo,
  name, occupation and specialty, Similar name), You last. Tapping someone
  shows them, with Message (your own chat with them, or New chat to them)
  and, in a chat of three or more, Remove: any member may, and the
  organisation can limit it. A consult's asker and consultant cannot be
  removed.
- **Notifications**: Mute for 1 hour, 8 hours, 1 day, 7 days or Always
  (Signal's choices), with a mark on its row (Signal, Apple). A muted chat
  still counts as unread, in its row and the Messages badge (ours; Signal
  hides muted badges by default: a missed clinical message costs more than
  a badge).
- **Keeping messages**: 10 days, and recent messages for people added,
  both set by the organisation for every chat; read-only.
- **Leave chat**, in every chat but your own chat with one person about no
  patient (GROUPS.md: anyone can leave; WhatsApp and Apple leave only
  groups) and a request not yet accepted; with a confirming tap; everyone
  is told (Teams). The chat then stays, read-only; you are no longer
  counted or listed, and nothing can be marked or muted. Leaving a consult
  does not sign it off (ours). A consult's asker and consultant can leave
  too; the organisation can keep them in until sign-off (Miami screens
  asked for that by default; Grey, 2026-12-19: "I think for right now we
  can let anyone do it, and allow the organization to change if they
  want").

Add people: New chat's picker under "Add"; people already in the chat are
marked "In this chat" and cannot be picked. Send recent messages is off
until turned on (WhatsApp; Teams: "choose how much of the chat
history to include"), then the last 25, 50 or 100: only messages
not yet deleted, each keeping its own deletion day; everyone is told.
Adding to a two-person chat about no patient makes a new group and leaves
that chat as it was (Teams, Apple, Slack), recent messages offered as
anywhere (Slack brings history over; Teams does not); a chat about a patient, or a
consult, takes the new people in place so the patient's thread stays one
(ours).

Not here: shared files (photos live in the chart), a per-chat timer (the
organisation sets it), safety numbers (the roster vouches for each key,
tremulator D2), block (a staff list, not strangers).

Who may remove someone: the apps split (WhatsApp and Signal only admins,
Teams only if the organisation allows, Apple any member; Google and
TigerConnect do not say). Grey, 2026-12-19: any member for now, each
organisation can change it. A confirming tap, everyone told; the removed
person keeps what they already have until it is deleted (Teams,
WhatsApp).

Checks: flow 1161/1161 at 8 sizes; the conversation's 822/822 (four
expectations moved to the labels) and New chat's 682/682 on v4; 55
broken copies caught.

Escape goes back one level (a dialog, the picker, the details); focus
lands on what was acted on after every action. Add people's footer is
pinned only while it takes at most a third of the screen (the box's rule).

Reviewer, 2026-12-19 (fresh, adversarial): 8 prototype findings and 3
citation corrections, all taken; see the-tinkering DESIGN-LOG.

Miami screens review, 2026-12-19: no clash with the patient or people
screens. Taken: the consult head. Superseded by Grey the same day: each
message's own patient (no chat's patient is changed now) and the consult's
two parties staying until sign-off (an organisation setting, off). Raised for Grey by Miami: singular
occupation titles ("Generalist medical practitioner") for both sessions'
screens, so unchanged here until he decides; Mute "Always" on a consult or
patient chat could hide an urgent reply (kept as Signal's for now; a muted
chat still counts as unread).

## 10. A call (prototype: the-tinkering messages-v5)

What it has to do: a voice or video call between two people, started
from their chat (SPEC.md first case: field phone to a consultant's
computer; D20: two people in the first version); not recorded (SPEC.md);
every notification says only "Incoming call" (LOCK-SCREEN.md). Evidence:
UI-EVIDENCE §20 (Signal, Wire and Telegram source; WhatsApp, Signal,
Apple, Google Meet, Teams help; Android and Apple platform rules).

Starting: Voice call and Video call in the chat's top bar, as now, in a
chat with one other person. Starting a call during another asks first
("End your call with <name> and call <name>?", Wire).

Ringing someone: on a locked phone, or with Scarab closed, a call screen
saying only "Incoming call": on iPhone the system's (CallKit), on Android
Scarab's own full-screen call screen (Android launches it for calling
apps; refused, a heads-up notification), with Answer and Decline.
Answering there connects the sound; nothing else of Scarab shows, no back
arrow, no list beside it; who is calling shows once Scarab is signed in
(LOCK-SCREEN.md: "Opening the EHR shows the rest"). Ending or declining
returns to the lock screen. With Scarab open: the caller's picture, the chat's title, the
person's role or the consult label, the patient, "Video call" or "Voice
call"; Decline on the left, Answer on the right, and Answer without video
above them for a video call (Signal). Escape or Back does nothing here: a
ringing call is answered or declined.

The call, top to bottom:

- **Top**: a back arrow ("Back to chat": the call goes on, shown as a bar
  across the top of every screen, "On call with <name> · 03:12 · Return",
  Signal, Apple's green indicator); the chat's title and the role line, as
  in the chat ("Cardiology consult", "Consultant: <name>"); the status:
  "Calling…", "Ringing…", the timer, "Reconnecting…".
- **Patient**: "Patient: <name> · <number>", Similar name, Open chart
  (ours, PATIENT-LINK.md, Grey 2026-12-19). Open chart leaves the call
  running in the bar.
- **Middle**: a voice call shows the other person's picture. A video call
  shows their video full size and yours small in a corner, with Flip
  camera on it (Signal, Wire, FaceTime). Their camera off: their picture
  and "Camera off".
- **Weak connection**: a line under the status, "Weak connection: video
  may freeze", and on a video call Turn off their video, keep the sound
  (Wire's "Turn off other videos", which stops only theirs; field links
  measured weak, GATE2-CALLS-PLAN.md). Losing the network: "Reconnecting…",
  the timer waiting (Signal, Telegram).
- **Bottom row**, each a round button with its label under it (Wire,
  Telegram): Speaker (Flip in its place is not needed: flip is on your own
  picture), Camera, Mute, End last and red (Signal, Wire, Telegram).
  Turning the camera on during a voice call makes it a video call
  (Signal, Wire, Telegram) and turns the speaker on (Signal); the other
  person's camera stays as it was. Speaker starts on for video, off for
  voice (Signal). Microphone and camera look as in Signal's CallButton.kt:
  on, a dark button with the plain icon; off (muted, camera off), a light
  button with the icon struck through. Speaker on is light (ours). The
  call is one screen high with the buttons at its foot; on a sideways
  phone they sit beside the video and the call takes the whole width.
  Where it cannot all fit (large text on a small phone) the call scrolls;
  nothing is pinned over it, so nothing covers who the call is about
  (Miami screens review 2026-12-19). The title takes its own row under the
  back arrow when it has too little room, and never breaks a word.

Ending: End ends it at once (no app confirms). "Call ended · 4:12" shows
for a moment, then the chat. No answer 60 seconds after calling (Signal's RingRTC
timeout, counted from when the call is placed): "No answer", with Call again and Back to chat (Signal, Apple). Declined:
"Declined", the same buttons. The other phone on another call: "On
another call" (Telegram's "Busy").

A second call while on one: a banner, "Incoming call from <name>", with
Decline and End and answer (WhatsApp's call waiting); in the call bar if
the call is minimised. The call's own buttons stay while it rings, so
Mute and End are always there. Leaving a chat ends its call.

The chat records each call as a line in the thread (Signal, Teams):
"Voice call · 4:12", "Video call · 12:03", "Missed voice call" with Call
back, "No answer". The length is ours (Signal's lines carry none); a
consult's length may matter to the note. These lines are messages: they are deleted with the
chat's other messages (SPEC.md, 10 days).

Wide screens (a consultant's computer): the call takes the conversation's
place; the chat list stays, and the call bar follows to every screen.
Escape on the call goes back to the chat; it never ends the call.

Not here: recording or video messages (SPEC.md: not recorded), adding
people (D20), reactions, screen sharing. Photos during a call are the
camera screen, next.

## 11. Taking a photo for the chart (prototype: the-tinkering messages-v7)

What it has to do: in a chat about a patient, take a photo (or, rarely, a
short video) that is saved straight to that patient's chart as FHIR Media
and linked from the consult order when the chat is a consult; the chat
carries a link, not the picture; nothing goes to the phone's gallery or
files, and the only copy on the phone is the chart's own, in Scarab's
encrypted store (SPEC.md,
Grey 2026-12-16; PHOTOS-AND-DATA.md; F16). Evidence: UI-EVIDENCE §21
(WhatsApp, Google Messages, Teams, Signal, Apple; Epic Secure Chat and
Haiku, Connect Care, TigerConnect; HIMSS-SIIM; four institutions'
policies).

Starting: the camera button by the message box, only in a chat about a
patient (as now). On a wide screen the camera takes the conversation's
place beside the list; on a phone it fills the screen.

The camera, top to bottom:

- **Top**: Close ("Close the camera. Nothing is saved."), the title
  "Photo for the chart", and the patient: "For: <name> · <number>",
  Similar name (ours: a photo filed to the wrong chart is this screen's
  error; Epic and Connect Care start capture from the patient's chart).
  Under it: "It goes to the chart, never to this phone's gallery."
- **Middle**: what the camera sees, with Flip camera.
- **Bottom**: Photo or Video (Teams, Apple); the round shutter in the
  middle (Take photo; for video Start recording, then Stop, with the time
  running); on its left From the chart (where consumer apps put the
  gallery: Epic "Attach Image From Chart", Connect Care).

Review (always, before anything is saved: 5 of 5):

- The picture large; under it the ones already taken this time, each with
  Remove; Add another (Epic, WhatsApp, Signal) and Retake (ours). Retake
  opens the camera with Keep it, back to the review unchanged.
- "What it shows (optional)", one line (Signal "Add a message", Epic
  "Description"); it becomes the photo's description in the chart and its
  line in the chat.
- If the organisation asks for consent (on here; each organisation sets
  it, as with leaving and removing): "Did the patient agree to the
  photo?" Yes / Could not ask (for example, unconscious). One answer is
  required, and asked again whenever a photo is added or retaken. Help: "If they said no, discard the photo." (No agreement
  across institutions on whether consent is needed; HIMSS-SIIM records
  "Consent to share" per image; NHS Scotland: the app should require it.)
- **Save to chart and send** (filled) and **Discard** ("Discard 2
  photos? They are not saved anywhere.").

From the chart: the patient's chart photos, newest first, each with what
it shows, who took it and when; choose one or more, then Send. No phone
gallery anywhere. In a consult chat, a chart photo sent is linked to the
consult order too (ours; SPEC.md says it for new photos). Not offered
while photos taken this time wait for review (sending would leave them).
An empty chart says so and has no Send.

Photos taken and not yet saved belong to their chat: leaving it (another
chat, a tab, a call) keeps them there, and the chat says "1 photo taken,
not saved yet" with Review. Nothing taken is dropped without Discard's
question.

In the chat: the photo as a picture in the bubble (read from the chart
copy on this phone), its line, and "In <name>'s chart"; tapping it opens
it in the chart. Offline: saved to the chart on this phone and the
message "Not sent yet", both going when the network is back (as for any
message, D5).

Camera not allowed: "Scarab can't use the camera. Allow it in the
phone's settings: Apps, Scarab, Permissions, Camera." From the chart
still works (ours; Signal says "Allow access to your camera" on its call
screen).

A short screen turned sideways: the camera's picture on the left, held
in place, the words and controls beside it (ours).

Not in the first version: drawing, text or blur on the photo (consumer
only; NYU: not altered to avoid consent); choosing quality; a warning on
sensitive or gruesome photos (HIMSS-SIIM; one source, for Grey); the
phone's gallery. Open before the build: how the consent answer is stored
in FHIR (no element in R4B Media; no guide found).

## 12. To-do list (proposed; prototype to come: the-tinkering messages-v10)

What it has to do: show each clinician the follow-ups that are theirs, apart from chats
(Grey 2026-12-23: "ok, separate list"). First items, from the photo consent plan
(tremulator docs/PHOTO-CONSENT-STORAGE.md, accepted 2026-12-22):
- Co-sign: a photo taken with no one able to agree names an attending, who co-signs
  within a set time (OpenEvidence ruling 5; no hard stop before the photo).
- Tell the patient: once the patient can decide or a decision-maker is found, they are
  told of the photo and offered the chance to object (OpenEvidence ruling 2). The item has
  an owner, fires when capacity returns or before discharge, and closes as agreed,
  objected, died, discharged unasked, or capacity never regained.
Later items (not drawn): co-signing notes and orders (the-tinkering DESIGN-LOG, notes
entry: co-signature "Not drawn").

Where to-act items live in widely used apps (pages saved 2026-12-23):
- Epic: In Basket is "Epic's communication hub, where you can send and receive messages
  and work through tasks"; "an order that requires your signature" arrives there, in
  Cosign folders (University of Massachusetts and TriHealth In Basket guides). On the
  phone (Haiku, Houston Methodist guide 2022), In Basket is an activity reached "from the
  tabs on the bottom of the screen"; the folder shows the unread count, "red if any of the
  unread messages are high priority"; a message with a due date that has passed "appears
  as overdue"; "Only the person who has responsibility for a message can mark it as done."
- Microsoft Teams: the Activity feed, apart from chats; a red circle on Activity when
  something is new; "When a message reminder becomes due, it can also appear in your
  Activity feed"; items kept 30 days.
- Slack: "Use the Activity tab on desktop or mobile to quickly review all of your
  notifications"; reminders are one of its filters; cleared items stay findable under
  "Cleared notifications".
- GitHub: the notifications inbox (web and GitHub Mobile); "Done: Marks a notification as
  completed and removes the notification from your inbox", Done items kept 3 months;
  default filters include "assigned" and "requested to review".
- Todoist: Today lists dated tasks; overdue tasks sit in their own Overdue section with
  "Reschedule"; priority 1 tasks show "at the top of your Today view in red".
- Google Tasks: due dates and notifications; tasks can be assigned in Chat spaces.
- TigerConnect: its three guides (Grey's downloads) have no tasks (searched: task, to-do,
  co-sign, reminder; "Inbox" found, so the text was readable).
Navigation: Material 3 navigation bars hold "three to five destinations"; Apple: "aim for
a default list of five or fewer". Scarab has three (Patients, Lists, Messages), so a
fourth, To-do, fits.

FHIR (R4B, read from the package): each item is a Task. owner = the responsible
clinician ("Responsible individual"); for = the patient; focus = the Consent (co-sign:
code "approve", "Activate/approve the focal resource") or the Media; restriction.period
end = due by; status and statusReason record how it closed.
