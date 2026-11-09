# Emergency access: draft for Grey to judge (not built)

HIPAA 45 CFR 164.312(a)(2)(ii), "Emergency access procedure (Required).
Establish (and implement as needed) procedures for obtaining necessary
electronic protected health information during an emergency."

## What exists now (Step 10)

| Situation | What happens |
|---|---|
| One person forgets their PIN, or hits 10 wrong tries | Any colleague who can sign in on that phone sets a new PIN (People screen). |
| The only person on the phone is locked out | Records on that phone cannot be opened. Nothing else unlocks them. |
| The phone's screen lock is removed or reset | Android destroys the vault key. Records on that phone are gone for good. |
| Phone lost or stolen | Records stay encrypted. Nothing to do on the phone. |

## Proposal

1. **Recovery code at setup.** When the first account is made, the app
   shows a 24-character recovery code once. It locks a third copy of the
   store key, the same way a PIN does (Argon2id, then the hardware vault).
   The supervisor keeps it on paper, off the phone. Ten wrong codes remove
   that copy, as for a PIN.
2. **Using it** opens a break-glass session that can only set a new PIN
   for an existing account or add one. It writes an AuditEvent naming who
   used it and when, shown at the next sign-in of every account.
3. **Screen lock removed or reset** stays unrecoverable on the phone by
   design. The answer is sync: records copied to a server can be restored
   to a new phone. Until sync exists, this is data loss.

Same pattern elsewhere: OpenSRP and CommCare send a locked-out worker to
their supervisor; neither has an on-phone recovery code.

## Decide

Build the recovery code (1 and 2), or rely on "a second account on every
phone" as the procedure and write that into deployment instructions.
