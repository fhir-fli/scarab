# FOR OPENEVIDENCE: 1 open

Questions must stand alone: they name no file, section, commit or earlier
conversation. Paste each one whole.

---

## Question 1: should a phone that recorded patient care before it was ever connected to a clinic's server be allowed to upload those records?

We are building an offline-first electronic health record for disaster
relief and low-resource clinics. Each clinic runs one main server (a phone
or small computer on the local network). Clinicians' phones keep a full,
encrypted copy of the clinic's records and sync with the main server when
they can reach it. A phone joins a server when the server's administrator
shows a one-time QR code and the phone scans it.

Usually a phone is joined to the server before it is used. But the app
also works on a phone that has never been joined. Example: a community
health worker is sent out before the clinic's server exists, or with a
phone that was never joined, records visits for days, then comes back and
wants those records in the clinic's record.

What other systems do (from their own documentation):
- DHIS2 Android Capture: "The users will need to have access to the
  internet for the first login of each account."
- CommCare: "The first time you log in, you must have internet
  connectivity." Its offline alternative is a demo mode, and a Dimagi
  forum answer says "demo users can't restore cases or other persistent
  data."
- ODK Collect asks for a server on first launch.
So the large community-health systems we found require the phone to reach
the server once before any real data is entered. None that we found
accepts records made before that.

What the server can know: everything the phone sends in its first upload
after joining was on the phone before it joined. So the server can hold
that first upload apart and ask its administrator to accept or refuse it.
What it cannot verify: who entered those records. The clinicians' accounts
on that phone were made on the phone, not issued by the server, so their
names are the phone's word.

Questions:
1. Should records created before a device was enrolled with the clinic's
   server be accepted into the clinical record at all? Is there guidance
   (WHO, HL7, ONC, national digital-health or health-records rules) on
   accepting clinical data from an unenrolled device, or with authorship
   the receiving system cannot verify?
2. If they are accepted, what safeguards are expected? For example: the
   administrator reviews and accepts the batch; each record is marked as
   entered on an unenrolled device; the author is recorded as unverified
   until a person at the clinic confirms it; a clinician reviews each
   record before it is treated as part of the chart.
3. Are there reported harms or incidents from importing records from
   unregistered or unmanaged devices (wrong patient, duplicate patients,
   fabricated records, unattributable entries)?
4. Is the safer design to forbid data entry until the phone has joined a
   server, as DHIS2 and CommCare do, and to handle the community health
   worker case by joining the phone before it leaves?
