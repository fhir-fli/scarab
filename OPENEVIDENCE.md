# FOR OPENEVIDENCE: 1 open

Questions must stand alone: they name no file, section, commit or earlier
conversation. Delete a question once it is answered; keep only the ruling,
in PROCESS-EVIDENCE.md.

## 1. Patient record numbers made offline on several phones

**Setting.** A field medical record for disaster relief and humanitarian
clinics. Each clinician or registration worker carries an Android phone.
Phones work offline for hours or days and sync with one ground server in
the camp or clinic, which syncs with one cloud server when there is a
connection. A typical deployment is 2 to 20 phones and a few thousand
patients.

**What the number is for.** At registration each patient gets a short
record number that staff say aloud, write on a card or wristband, and use
to search for the patient. (Each record also has a 36-character random
identifier that nobody sees; that one cannot collide.) The short number
today is 7 random digits plus one ISO 7064 MOD 37-2 check character, for
example 4827153-X. Random rather than sequential, following NHS
Improvement patient safety alert NHS/PSA/RE/2018/008 ("Safer temporary
identification criteria for unknown or unidentified patients"), which
advises against sequential numbers because adjacent numbers are easily
confused.

**The problem.** A phone can check only the numbers already on it. Two
phones offline at the same time can give two different patients the same
number. With 7 random digits, the chance that some two of 3,000 patients
share a number is about 1 in 3 (birthday problem: 3,000² / (2 × 9,000,000)
≈ 0.5 expected pairs). After sync, searching that number finds two
patients, and the wrong chart can be opened.

**Options we see.**
1. A two-letter code per phone in front of the digits (KQ-4827153-X),
   chosen by the phone at random. Shared code needs the same 2 letters
   (1 in 676) and the same 7 digits: about 1 in 1,350 at 3,000 patients.
2. The same code, but assigned uniquely by the ground server when the
   phone first joins it (every phone already joins once before use).
   Numbers from different phones can then never be the same; digits
   stay random; registering never needs the server after joining.
3. 9 random digits, no code: about 1 in 200 at 3,000 patients; longer to
   say aloud.
4. The server hands each phone a block of numbers in advance (as DHIS2
   Android "reserved values" and the OpenMRS ID generator's identifier
   pools do). No collisions, but blocks are usually sequential, and a
   phone that runs out cannot register anyone until it reaches the
   server.

**Precedent we found.** CommCare (Dimagi) recommends a per-user prefix
plus a counter for IDs made offline. DHIS2 Android reserves values from
the server before going offline (by default 100), and its patterns can
include the organisation unit code. OpenMRS's ID generator supports
batches of identifiers exported for offline use; the OpenMRS Android
client gives no identifier until it reconnects. Bahmni Connect uses a
location prefix in the primary identifier to route patients when
syncing. Published studies describe the harm of duplicate and "hybrid"
records (patient records with matching identifiers in 0.16% to 15.47% of
records across five US organisations; registration errors leading to
ABO discrepancies in transfusion), but we found none comparing ways to
make collision-free numbers offline.

**Question.** For short patient record numbers made offline on several
devices, is there evidence or published guidance (WHO, MSF, ICRC, UNHCR,
NHS, Joint Commission, ISO, HL7, or field reports) on which approach is
safest? Specifically: should a device or location code be part of the
number, and if so should a server assign it so it is unique, or may the
device choose it? Is there guidance on whether the code should be
letters or digits for numbers read aloud, and on how long a spoken
patient number should be? Are there field reports of duplicate numbers
from offline registration, and how they were found and fixed?
