#!/usr/bin/env python3
"""Rebuild assets/pin_blocklist.txt from the published RockYou 6-digit PINs.

Source: Markert, Bailey, Golla, Duermuth, Aviv, "This PIN Can Be Easily
Guessed" (IEEE S&P 2020; ACM TOPS 2021). The project page
(this-pin-can-be-easily-guessed.github.io) recommends blocking "the 2,000
most popular" six-digit PINs. This keeps every PIN whose count is at least
the count of the 2,000th, so ties at the cut are all kept.

Usage: python3 -I tool/pin_blocklist.py RockYou-6-digit.txt > assets/pin_blocklist.txt
(the .txt inside media/RockYou-6-digit.zip on the project page).
"""
import sys
from collections import Counter

HEADER = """\
# The {n} six-digit PINs chosen {cut} or more times in the RockYou 6-digit set
# published by Markert, Bailey, Golla, Duermuth and Aviv, "This PIN Can Be
# Easily Guessed" (IEEE S&P 2020; ACM TOPS 2021), this-pin-can-be-easily-guessed.github.io,
# media/RockYou-6-digit.zip, downloaded 2026-11-09. The authors recommend blocking
# the 2,000 most popular six-digit PINs; {cut} is the count of the 2,000th, and all
# PINs tied at it are kept. Regenerate with tool/pin_blocklist.py."""


def main(path):
    with open(path) as fh:
        counts = Counter(
            line.strip() for line in fh
            if len(line.strip()) == 6 and line.strip().isdigit())
    cut = counts.most_common(2000)[-1][1]
    keep = sorted(p for p, n in counts.items() if n >= cut)
    print(HEADER.format(n=f"{len(keep):,}", cut=cut), flush=True)
    for pin in keep:
        print(pin, flush=True)


if __name__ == "__main__":
    main(sys.argv[1])
