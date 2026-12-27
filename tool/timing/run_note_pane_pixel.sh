#!/bin/bash
# The note pane timing run (integration_test/note_pane_timing_test.dart) on
# the Pixel 7, profile build, LABEL $1. Safe beside an installed Scarab.
#
# flutter drive uninstalls, when it ends, the app id of the APK already in
# build/ when it started (a stale id; measured 2026-12-26: a run after a
# dev.fhirfli.scarab build wiped the phone's own Scarab, its account and
# keys). So this builds under its own id first (dev.fhirfli.scarab.timing),
# so that drive's uninstall can only hit that id, puts the id back after,
# and checks that the phone's Scarab install is the same one as before.
set -u
cd "$(dirname "$0")/../.."
S=${S:-$PWD/build/timing}; mkdir -p "$S"
log="$S/$1.log"; : > "$log"
D="adb -s 29081FDH2000E6"
gradle=android/app/build.gradle.kts
scarab() { $D shell dumpsys package dev.fhirfli.scarab | grep -m1 firstInstallTime; }
before=$(scarab)
echo "scarab before: ${before:-not installed}" >> "$log"
restore() { sed -i 's/applicationId = "dev.fhirfli.scarab.timing"/applicationId = "dev.fhirfli.scarab"/' $gradle; }
trap restore EXIT
sed -i 's/applicationId = "dev.fhirfli.scarab"/applicationId = "dev.fhirfli.scarab.timing"/' $gradle
grep -q 'applicationId = "dev.fhirfli.scarab.timing"' $gradle || { echo "refused: id not changed" >> "$log"; exit 1; }
flutter build apk --profile >> "$log" 2>&1 || { echo "refused: build failed" >> "$log"; exit 1; }
grep -q '"applicationId": "dev.fhirfli.scarab.timing"' build/app/outputs/flutter-apk/output-metadata.json 2>/dev/null \
  || grep -rq '"applicationId": "dev.fhirfli.scarab.timing"' build/app/outputs/apk/profile/output-metadata.json \
  || { echo "refused: built APK is not the timing id" >> "$log"; exit 1; }
flutter drive --profile -d 29081FDH2000E6 \
  --driver=test_driver/integration_test.dart \
  --target=integration_test/note_pane_timing_test.dart >> "$log" 2>&1
echo "rc=$?" >> "$log"
$D uninstall dev.fhirfli.scarab.timing >> "$log" 2>&1
after=$(scarab)
echo "scarab after: ${after:-not installed}" >> "$log"
[ "$before" = "$after" ] || { echo "ALERT: Scarab install changed" >> "$log"; exit 2; }
