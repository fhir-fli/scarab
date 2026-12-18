#!/bin/bash
# read_notifications.sh SERIAL PACKAGE
#
# Prints one line per notification PACKAGE has on the phone now: tab-separated
# package, title, text. The filtering runs on the phone, so no other app's
# notification leaves it (the OnePlus is a person's own phone). Exits 1 when
# adb fails or the phone's answer is not the notification service's dump (a
# failed read must not read as no notifications).
set -u
# One line, no tabs or quotes of its own: it is quoted for the phone's shell
# with printf %q.
prog='function emit() { if (inrec) { print want "\t" title "\t" text; n++ } inrec=0; title=""; text="" }'
prog+=' /Current Notification Manager state/ { dump=1 }'
# A record is its NotificationRecord line (indented 4) and the lines indented
# deeper below it; the first line at 4 or less ends it, so a later section of
# the dump can never be read as Scarab's (the dump's layout, read on an
# Android 16 emulator 2026-12-17).
prog+=' inrec && NF > 0 && match($0, /^ */) && RLENGTH <= 4 && $0 !~ /NotificationRecord\(/ { emit() }'
prog+=' /NotificationRecord\(/ { emit(); inrec = (index($0, "pkg=" want " ") > 0); next }'
prog+=' inrec && /android.title=/ && title == "" { t=$0; sub(/.*android.title=[A-Za-z]* \(/, "", t); sub(/\)$/, "", t); title=t }'
prog+=' inrec && /android.text=/ && text == "" { t=$0; sub(/.*android.text=[A-Za-z]* \(/, "", t); sub(/\)$/, "", t); text=t }'
prog+=' END { emit(); print "#dump" dump " rows" n+0 }'
out=$(adb -s "$1" shell "dumpsys notification --noredact | awk -v want=$(printf %q "$2") $(printf %q "$prog")" 2>&1)
rc=$?
last=$(printf '%s\n' "$out" | tail -1)
if [ $rc -ne 0 ] || ! printf '%s\n' "$last" | grep -q '^#dump1 rows[0-9]*$'; then
  echo "ERROR reading notifications: $(printf '%s\n' "$out" | tail -2 | tr '\n' ' ')" >&2
  exit 1
fi
printf '%s\n' "$out" | sed '$d' | grep -v '^$'
exit 0
