#!/bin/bash
# count_gallery.sh SERIAL PACKAGE SINCE
#
# Prints how many photos and videos PACKAGE added to the phone's shared media
# (the gallery) at or after SINCE (seconds since 1970, the phone's clock).
# Only the count leaves the phone; nothing is opened. Items still pending
# and items in the trash count too: a plain query hides both (MediaStore's
# includePending and includeTrashed URI parameters; a pending item was missed
# without them, seen 2026-12-17). Exits 1, printing the
# phone's answer, when the media store did not answer with rows or "No result
# found." (a locked phone, or media not yet mounted, must not read as 0).
set -u
n=0
for t in images video; do
  ans=$(adb -s "$1" shell "content query --uri 'content://media/external/$t/media?includePending=1&includeTrashed=1' --projection _id \
    --where \"owner_package_name='$2' AND date_added>=$3\"" 2>&1)
  if [ "$ans" = "No result found." ]; then continue; fi
  if ! printf '%s\n' "$ans" | grep -q '^Row:' || printf '%s\n' "$ans" | grep -qv '^Row:'; then
    echo "ERROR $t: $ans" | head -3; exit 1
  fi
  n=$((n + $(printf '%s\n' "$ans" | grep -c '^Row:')))
done
echo "$n"
