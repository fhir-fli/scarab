#!/bin/bash
# pin.sh DIGITS : taps each digit then OK on the scarab PIN pad
U="$(dirname "$0")/ui.sh"
for d in $(echo "$1" | grep -o .); do $U tap "$d" >/dev/null || { echo "no key $d"; exit 1; }; done
$U tap OK
