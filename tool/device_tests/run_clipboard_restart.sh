#!/bin/bash
# SERIAL=emulator-5588 run_clipboard_restart.sh OUTDIR
#
# The recovery code left on the phone's clipboard by a Scarab that Android
# stopped is cleared by the next Scarab started (ScarabClipboard.kt keeps
# the copy's time on disk). Runs integration_test/clipboard_restart_copy_test.dart,
# whose process ends with the code on the clipboard, then installs
# clipboard_restart_back_test.dart over it, keeping the app's data, and
# runs that. Emulators only: the first install wipes Scarab.
#
# Writes OUTDIR/steps.tsv, OUTDIR/test_lines.tsv (CLIP_TEST lines),
# OUTDIR/logcat_{copy,back}.txt and OUTDIR/instrument_{copy,back}.txt.
# Exit 0 only when both halves reported every test passed.
set -u
OUT=$1; S=${SERIAL:-emulator-5588}
case "$S" in emulator-*) ;; *) echo "emulators only, not $S"; exit 2 ;; esac
mkdir -p "$OUT"
HERE=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$HERE/../.." && pwd)
PKG=dev.fhirfli.scarab
A="adb -s $S"
STEPS=$OUT/steps.tsv; : > "$STEPS"
step() { printf '%s\t%s\t%s\n' "$(date +%T)" "$1" "$2" >> "$STEPS"; echo "$1 $2"; }

( cd "$ROOT" && exec flutter build apk --debug --config-only ) > "$OUT/config.log" 2>&1 \
  || { step build "config failed"; exit 1; }
build() {  # $1 half name
  rm -rf "$ROOT/build/app/outputs/apk/androidTest" "$ROOT/build/app/outputs/flutter-apk/app-debug.apk"
  ( cd "$ROOT/android" && exec ./gradlew -q app:assembleAndroidTest app:assembleDebug \
      "-Ptarget=$ROOT/integration_test/clipboard_restart_$1_test.dart" ) > "$OUT/build_$1.log" 2>&1
  local rc=$?; step "build_$1" "rc=$rc"; [ $rc -ne 0 ] && return 1
  cp "$ROOT/build/app/outputs/flutter-apk/app-debug.apk" "$OUT/app_$1.apk"
  cp "$(find "$ROOT/build/app/outputs/apk/androidTest" -name '*.apk' | head -1)" "$OUT/test_$1.apk"
}
build copy || exit 1
build back || exit 1

# No screen lock in the way: a PIN left by run_vault_test.sh (1357) is
# cleared, and the screen woken and kept on.
$A shell locksettings clear --old 1357 > /dev/null 2>&1
$A shell svc power stayon true
$A shell input keyevent 224
$A shell wm dismiss-keyguard
run() {  # $1 half name
  $A logcat -c
  $A logcat -v time > "$OUT/logcat_$1.txt" 2>&1 &
  local cat=$!
  $A shell am instrument -w -r -e class $PKG.MainActivityTest \
    $PKG.test/androidx.test.runner.AndroidJUnitRunner > "$OUT/instrument_$1.txt" 2>&1
  step "instrument_$1" "rc=$?"
  sleep 1; kill $cat 2>/dev/null
  grep -q "I/flutter.*All tests passed!" "$OUT/logcat_$1.txt"
}
$A uninstall $PKG > /dev/null 2>&1
$A uninstall $PKG.test > /dev/null 2>&1
$A install -r "$OUT/app_copy.apk" > "$OUT/install.log" 2>&1 && $A install -r "$OUT/test_copy.apk" >> "$OUT/install.log" 2>&1
step install_copy "rc=$?"
run copy; ok_copy=$?
# Make sure no Scarab process is left from the first half.
$A shell am force-stop $PKG
# Over the first: the app's data (the copy's time) is kept.
$A install -r "$OUT/app_back.apk" >> "$OUT/install.log" 2>&1 && $A install -r "$OUT/test_back.apk" >> "$OUT/install.log" 2>&1
step install_back "rc=$?"
run back; ok_back=$?
cat "$OUT"/logcat_*.txt | sed -n 's/^.*I\/flutter *( *[0-9]*): \(CLIP_TEST\)\t/\1\t/p' > "$OUT/test_lines.tsv"
if [ $ok_copy = 0 ] && [ $ok_back = 0 ]; then step test pass; exit 0; fi
step test "fail copy=$ok_copy back=$ok_back"; exit 1
