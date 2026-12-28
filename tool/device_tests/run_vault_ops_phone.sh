#!/bin/bash
# SERIAL=<phone> [TEST=integration_test/hardware_keys_timing_test.dart] run_vault_ops_phone.sh OUTDIR
#
# Runs integration_test/vault_ops_test.dart (or TEST) on a real phone that holds a
# Scarab install someone needs, without touching that install: the app and
# its test are built under their own application id (dev.fhirfli.scarab.vaultops),
# so the install and uninstall below reach only that copy, and its key store
# keys are its own. The phone's owner keeps it unlocked; this script never
# changes the phone's screen lock. It checks dev.fhirfli.scarab's install
# time before and after, and fails if it changed.
#
# Writes OUTDIR/steps.tsv, OUTDIR/test_lines.tsv (VAULT_OPS and HW_KEYS lines),
# OUTDIR/logcat.txt, OUTDIR/instrument.txt, and OUTDIR/too_many.txt (every
# log line naming TOO_MANY_OPERATIONS). Exit 0 only when the Dart test
# reported every test passed and the other install is untouched.
set -u
OUT=$1; S=${SERIAL:?set SERIAL}
mkdir -p "$OUT"
HERE=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$HERE/../.." && pwd)
KEEP=dev.fhirfli.scarab
PKG=dev.fhirfli.scarab.vaultops
A="adb -s $S"
TEST=${TEST:-integration_test/vault_ops_test.dart}
GRADLE=$ROOT/android/app/build.gradle.kts
STEPS=$OUT/steps.tsv; : > "$STEPS"
step() { printf '%s\t%s\t%s\n' "$(date +%T)" "$1" "$2" >> "$STEPS"; echo "$1 $2"; }
installed() { $A shell -n "dumpsys package $KEEP" | grep -m1 lastUpdateTime | tr -d '\r '; }

before=$(installed); step keep "before: ${before:-absent}"
grep -q "applicationId = \"$KEEP\"" "$GRADLE" || { step build "applicationId line not found"; exit 1; }
cp "$GRADLE" "$OUT/build.gradle.kts.orig"
trap 'cp "$OUT/build.gradle.kts.orig" "$GRADLE"' EXIT
sed -i "s/applicationId = \"$KEEP\"/applicationId = \"$PKG\"/" "$GRADLE"
( cd "$ROOT" && exec flutter build apk --debug --config-only ) > "$OUT/config.log" 2>&1 \
  || { step build "config failed"; exit 1; }
# A build with nothing changed leaves the test APK untouched, so the
# check below for a fresh one needs the old one gone first.
rm -rf "$ROOT/build/app/outputs/apk/androidTest" "$ROOT/build/app/outputs/flutter-apk/app-debug.apk"
( cd "$ROOT/android" && exec ./gradlew -q app:assembleAndroidTest app:assembleDebug \
    "-Ptarget=$ROOT/$TEST" ) > "$OUT/build.log" 2>&1
rc=$?; cp "$OUT/build.gradle.kts.orig" "$GRADLE"; step build "rc=$rc"; [ $rc -ne 0 ] && exit 1
APK=$ROOT/build/app/outputs/flutter-apk/app-debug.apk
TAPK=$(find "$ROOT/build/app/outputs/apk/androidTest" -name '*.apk' -newer "$OUT/config.log" | head -1)
[ -n "$TAPK" ] || { step build "no fresh test apk"; exit 1; }
id=$("$HOME/Android/Sdk/build-tools/37.0.0/aapt2" dump badging "$APK" 2>/dev/null | sed -n "s/^package: name='\([^']*\)'.*/\1/p")
[ -z "$id" ] && id=$(unzip -p "$APK" AndroidManifest.xml | strings | grep -m1 -o "$PKG" || true)
step build "apk id=${id:-unknown}"
[ "$id" = "$PKG" ] || { step build "refusing: apk id is not $PKG"; exit 1; }

$A install -r "$APK" > "$OUT/install.log" 2>&1 && $A install -r "$TAPK" >> "$OUT/install.log" 2>&1
rc=$?; step install "rc=$rc"; [ $rc -ne 0 ] && exit 1

$A logcat -c
$A logcat -v time > "$OUT/logcat.txt" 2>&1 &
CAT=$!
$A shell am instrument -w -r -e class $KEEP.MainActivityTest \
  $PKG.test/androidx.test.runner.AndroidJUnitRunner > "$OUT/instrument.txt" 2>&1
step instrument "rc=$?"
sleep 2; kill $CAT 2>/dev/null
sed -n 's/^.*I\/flutter *( *[0-9]*): \(VAULT_OPS\|HW_KEYS\)\t/\1\t/p' "$OUT/logcat.txt" > "$OUT/test_lines.tsv"
grep -i "TOO_MANY_OPERATIONS" "$OUT/logcat.txt" > "$OUT/too_many.txt"
step too_many "$(wc -l < "$OUT/too_many.txt")"

$A uninstall $PKG.test > /dev/null 2>&1; $A uninstall $PKG > "$OUT/uninstall.log" 2>&1
step uninstall "rc=$? $(tr -d '\r' < "$OUT/uninstall.log")"
after=$(installed); step keep "after: ${after:-absent}"
[ "$before" = "$after" ] && [ -n "$after" ] || { step keep "CHANGED"; exit 1; }
if grep -q "I/flutter.*All tests passed!" "$OUT/logcat.txt"; then step test pass; exit 0; fi
step test fail; exit 1
