#!/bin/bash
# The note pane timing run (integration_test/note_pane_timing_test.dart) on
# the Pixel 7, profile build, LABEL $1.
#
# flutter drive installs this build as dev.fhirfli.scarab and, when it
# ends, uninstalls the app id of the build BEFORE it (a stale id; measured
# 2026-12-26: a run after a dev.fhirfli.scarab build wiped the phone's own
# Scarab, its account and keys; the next left its own install behind). So
# this refuses to run while Scarab is on the phone, and removes its own
# install when done.
cd "$(dirname "$0")/../.."
S=${S:-$PWD/build/timing}; mkdir -p "$S"
if adb -s 29081FDH2000E6 shell pm list packages | grep -q '^package:dev.fhirfli.scarab$'; then
  echo "refused: Scarab is installed on the phone; flutter drive would wipe it" > "$S/$1.log"
  exit 1
fi
flutter drive --profile -d 29081FDH2000E6 \
  --driver=test_driver/integration_test.dart \
  --target=integration_test/note_pane_timing_test.dart > "$S/$1.log" 2>&1
echo "rc=$?" >> "$S/$1.log"
# Ours: the check above found no Scarab before the run.
adb -s 29081FDH2000E6 uninstall dev.fhirfli.scarab >> "$S/$1.log" 2>&1
