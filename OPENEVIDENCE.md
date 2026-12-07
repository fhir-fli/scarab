# FOR OPENEVIDENCE: 2 open

Questions must stand alone: they name no file, section, commit or earlier
conversation. Paste each one whole.

## Question 1: two devices change the same patient record while offline

We are building an offline-first electronic health record for disaster
relief and low-resource clinics. Each clinician's phone or tablet keeps a
full copy of the clinic's records. A server on the clinic's local network
(itself a phone) holds the reference copy, and a cloud server holds a
further copy when the internet is reachable. Devices work offline and sync
whenever they reach the local server.

When two devices change the same record before syncing, we keep both
changes if they touch different fields. If they change the same field, the
later save wins, timed by a hybrid logical clock (the device's clock plus a
counter and the device's id, as in Kulkarni et al., "Logical Physical Clocks
and Consistent Snapshots in Globally Distributed Databases", 2014). Nobody is
asked to choose between the two values. Every earlier value stays in the
record's history. A device whose clock is more than 5 minutes away from the
server's is refused until its clock is fixed.

A PubMed search for "conflict-free replicated data type" returns no papers,
and a search for "hybrid logical clock" returns nothing about this kind of
clock.

1. Is there published clinical or health-informatics evidence on how
   offline-first health record systems should resolve two devices changing
   the same record: keep the later save per field, let the server's copy
   win, keep the order the server received changes in, or ask a person?
2. Are there published reports of patient harm, or near misses, from edits
   lost or silently overwritten during synchronisation of health records?
3. Do any guidelines (WHO, HL7, national digital health agencies, ISO)
   recommend or forbid automatic resolution of such clashes for clinical
   data, for example for allergies, medication lists or problem lists?
4. Is a 5-minute limit on device clock difference reasonable for phones
   that may be offline for days, or is there evidence on how far phone
   clocks drift in field use?

## Question 2: the Red Cross Red Crescent Health Information System (RCHIS)

Holl F, Clarke L, Raffort T, Serres E, Archer L, Saaristo P. "The Red Cross
Red Crescent Health Information System (RCHIS): an electronic medical
records and health information management system for the red cross red
crescent emergency response units." Conflict and Health 2024;18(1):28.
doi:10.1186/s13031-024-00585-6. PMID 38589881.

The paper describes Android tablets and Windows laptops working online and
offline, a local Emergency Response Unit server that synchronises the
devices when the internet is down, and Microsoft Azure as the cloud store.
The pilot with the Portuguese Red Cross documented 243 patient files over
four days.

1. Does any publication, report or technical documentation describe how
   RCHIS handles two devices changing the same patient record before they
   synchronise (which copy wins, whether a person decides, whether history
   is kept)?
2. What happens to records created while a device cannot reach the local
   server or the cloud, and how is the local server's copy backed up?
3. Has RCHIS been evaluated in an international deployment since the 2024
   paper, and were any data loss or synchronisation problems reported?
4. Which software platform or vendor is RCHIS built on, and is its sync
   design published?
