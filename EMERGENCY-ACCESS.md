# Emergency access

HIPAA 45 CFR 164.312(a)(2)(ii), "Emergency access procedure (Required).
Establish (and implement as needed) procedures for obtaining necessary
electronic protected health information during an emergency."

NIST SP 800-66 rev 2 (February 2024), Key Activity 7 under 164.312(a)
(p. 67, read from the PDF 2026-11-19): "Identify a method for supporting
continuity of operations should the normal access procedures be disabled or
unavailable due to system problems."

## What the standard requires (read 2026-11-19)

NIST SP 800-63B-4 (July 2025), read from the PDF:

- §4.2.1: "CSPs SHALL support one or more of these" (saved recovery codes,
  issued recovery codes, recovery contacts, repeated identity proofing).
  Any other method "SHALL be based on a risk analysis and documented".
- §4.2.1.1 Saved recovery codes: issued at enrollment (SHOULD); "at least
  64 bits from an approved random bit generator"; kept offline ("printed
  or written down"); throttled per §3.2.2; stored only in one-way form;
  "Following the use of a saved recovery code, the CSP SHALL invalidate
  that recovery code and SHALL issue a new saved recovery code."
- §4.2.2.2 Recovery at AAL2: one recovery code "plus authentication with a
  single-factor authenticator that is bound to the subscriber account", or
  two codes from different methods.
- §4.2.3: "account recovery SHALL cause a notification to be sent to the
  subscriber or their designee."
- §4.1.2.1: subscribers SHOULD keep "at least two separate means of
  authentication".

Of the four methods, only a saved code works on a phone with no network:
issued codes and recovery contacts need a message sent, and re-proofing
needs a person who can vouch. "A colleague on the same phone resets you"
(what Step 10 built) is an application-specific method. It stays, but on a
phone with one account there is no colleague to do it, so it cannot be the
only method.

OpenSRP and CommCare send a locked-out worker to their supervisor, which
needs a network; neither has an on-phone code (sources read 2026-11-09).

## Design (follows §4.2.1.1)

1. **Saved recovery code at setup.** When the first account is made, the
   app shows a code once: 24 characters of base32 from the system random
   generator (120 bits), typed by hand. The supervisor keeps it on paper,
   off the phone. It goes away only when its last four characters are
   typed back. (No QR code: reading one needs the camera and its
   permission, and §4.2.1.1 lets the code be entered by hand.)
2. **Stored one-way.** The code is never stored. It locks a further copy
   of the store key exactly as a PIN does (Argon2id, then the hardware
   vault). Without the code, the stored copy gives nothing.
3. **Second factor (§4.2.2.2, derived).** Every use of the locked copy needs
   the phone's screen lock through the hardware vault, the same as a PIN.
   The code plus the phone's screen lock is read as "one recovery code plus
   a single-factor authenticator". This reading is ours; NIST does not
   discuss a shared offline device.
4. **Throttled.** Ten wrong codes delete that copy, as for a PIN, with the
   count written before each try.
5. **Single use.** A correct code opens a recovery session that can only
   set a new PIN for an existing account or add an account. The used code
   is then destroyed and a new one is shown at once, to be written down.
6. **Notification.** Each use writes an AuditEvent (who was recovered,
   when, which account was set or added), and every account sees it at its
   next sign-in until it acknowledges it.
7. **Replace on request.** A signed-in account may ask for a new code; the
   old one is destroyed and the replacement is notified as in 6.

## Built (2026-11-19)

`lib/core/security/recovery_code.dart`, `recovery_audit.dart`,
`session.dart` (`recover`, `recoverySetPin`, `recoveryAddAccount`,
`replaceRecoveryCode`, `acknowledgeNotices`),
`lib/features/auth/screens/recovery_screens.dart`. Tests:
`test/unit/core/security/recovery_test.dart` (21),
`test/widget/features/auth/recovery_flow_test.dart` (1). Ten mutations,
one rule removed each, all caught (`tool/mutations/`).

Checked on an Android 16 emulator (screen lock 1357): setup shows the
code after two screen-lock prompts (one for the PIN's copy, one for the
code's; since 2026-12-16, none: storing no longer asks); ten wrong PINs stop the account; a wrong code says 9 tries left;
the paper code typed in lower case with dashes opens recovery after two
prompts and shows a new code; a new PIN set there signs in; both notices
show at that sign-in; a code made on the People screen voids the one
before it.

Known limits:
- The used code is void the moment it opens recovery. If the app closes
  while the new code is on screen, nobody has a working code; the People
  screen then says "Never written down. Make a new one."
- Making a code from the People screen returns to the patient list
  afterwards, not to People.
- Each read from the vault asks for the phone's screen lock; storing asks
  nothing (2026-12-16, `KeyVault.kt`). Setup asks no times and recovery
  once. Measured on an Android 16 emulator, 2026-12-16: setup 2 prompts
  before, 0 after; sign-in 1; recovery 1.

## Not covered

The phone's screen lock removed or reset: Android destroys the vault key,
so every locked copy (PINs and the code) is useless. Nothing on the phone
can recover from that, by design. The answer is sync: records copied to a
server can be restored to a new phone. Until sync exists, this is data
loss, and deployment instructions must say so.
