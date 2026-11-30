#!/usr/bin/env python3
"""Rebuild assets/password_blocklist.txt from the UK NCSC's 100,000 most
breached passwords.

Source: the National Cyber Security Centre (UK) published the 100,000 most
common passwords in Have I Been Pwned's breach corpus in April 2019, at
https://www.ncsc.gov.uk/static-assets/documents/PwnedPasswordsTop100k.txt.
That address answered 404 on 2026-11-29, so the copy read is SecLists'
(MIT licence), Passwords/Common-Credentials/100k-most-used-passwords-NCSC.txt,
https://raw.githubusercontent.com/danielmiessler/SecLists/master/Passwords/Common-Credentials/100k-most-used-passwords-NCSC.txt.

NIST SP 800-63B-4 section 3.1.1.2: verifiers "SHALL compare the prospective
secret against a blocklist" of commonly used or compromised passwords, and
"The entire password SHALL be subject to comparison". Scarab compares the
whole password, normalised to NFC and lower-cased, so the list is kept the
same way. Entries shorter than scarab's minimum (6 characters, counted as
code points) can never be chosen, so they are left out.

Usage: python3 -I tool/password_blocklist.py 100k-most-used-passwords-NCSC.txt > assets/password_blocklist.txt
"""
import sys
import unicodedata

MIN_LENGTH = 6

HEADER = """\
# {n} passwords from the UK NCSC list of the 100,000 most common passwords in
# Have I Been Pwned's breaches (April 2019; ncsc.gov.uk PwnedPasswordsTop100k.txt,
# read through the SecLists copy 100k-most-used-passwords-NCSC.txt on 2026-11-29).
# Normalised to NFC and lower-cased, as scarab compares them; entries shorter than
# {m} characters left out ({short} of them), duplicates after lower-casing removed.
# Regenerate with tool/password_blocklist.py."""


def main(path):
    keep = set()
    short = 0
    with open(path, encoding="utf-8") as fh:
        for line in fh:
            word = unicodedata.normalize("NFC", line.rstrip("\r\n")).lower()
            if not word:
                continue
            if len(word) < MIN_LENGTH:
                short += 1
                continue
            keep.add(word)
    print(HEADER.format(n=f"{len(keep):,}", m=MIN_LENGTH, short=f"{short:,}"),
          flush=True)
    for word in sorted(keep):
        print(word, flush=True)


if __name__ == "__main__":
    main(sys.argv[1])
