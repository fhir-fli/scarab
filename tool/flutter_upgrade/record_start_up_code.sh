#!/bin/bash
# SERIAL=emulator-5588 record_start_up_code.sh OUTDIR
#
# After a Flutter upgrade (hipaa-program REQUEST-scarab item 15 c).
# ScarabFlutterFragment repeats for Scarab's view what Flutter's start-up
# code does for its own, so an upgrade can leave a step out with nothing
# failing on a laptop. test/unit/core/security/flutter_start_up_code_test.dart
# fails until this has been run on the new Flutter.
#
# First read that test's "New" and "Gone" lines against the list in
# ScarabFlutterFragment.kt and change the fragment if Flutter does
# something new with its view. Then run this: it runs the keyboard test on
# an emulator whose keyboard is Gboard (run_keyboard_clipboard.sh: copy,
# cut, paste, leaving and coming back, low memory, Back) and, only when
# that passes, writes tool/flutter_upgrade/start_up_code.txt for the
# Flutter in use. Commit the file with the upgrade.
#
# Writes OUTDIR/keyboard/ (the phone test's own output), OUTDIR/record.log
# and OUTDIR/status.txt. Exit 0 only when the file was written and the
# test then passes against it.
set -u
OUT=$1; export SERIAL=${SERIAL:-emulator-5588}
mkdir -p "$OUT"
HERE=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$HERE/../.." && pwd)
STATUS=$OUT/status.txt; : > "$STATUS"
say() { printf '%s\t%s\n' "$(date +%T)" "$1" >> "$STATUS"; echo "$1"; }

"$ROOT/tool/device_tests/run_keyboard_clipboard.sh" "$OUT/keyboard"
rc=$?; say "keyboard test on $SERIAL rc=$rc"
[ $rc -ne 0 ] && { say "not recorded: the phone test did not pass"; exit 1; }

T=test/unit/core/security/flutter_start_up_code_test.dart
( cd "$ROOT" && SCARAB_RECORD_START_UP_CODE=yes exec flutter test "$T" ) \
  > "$OUT/record.log" 2>&1
rc=$?; say "record rc=$rc"; [ $rc -ne 0 ] && exit 1
( cd "$ROOT" && exec flutter test "$T" ) >> "$OUT/record.log" 2>&1
rc=$?; say "check against the file rc=$rc"; [ $rc -ne 0 ] && exit 1
say "recorded: $(sed -n 1p "$ROOT/tool/flutter_upgrade/start_up_code.txt")"
