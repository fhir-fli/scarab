#!/bin/bash
# SERIAL=emulator-5580 [TEST=integration_test/vault_ops_test.dart] run_vault_test.sh OUTDIR
#
# Runs a phone-vault test on an emulator, with the screen lock set (phone
# PIN 1357). The default, integration_test/lock_removed_key_test.dart,
# makes the vault's screen-lock key pair and prints LOCK_TEST ready; this
# script then removes the screen lock, waits for LOCK_TEST cleared, and
# sets it again. Any other TEST runs with the lock left alone. Emulators
# only: the install wipes Scarab.
#
# Writes OUTDIR/steps.tsv (this script's steps), OUTDIR/test_lines.tsv (the
# test's LOCK_TEST and VAULT_OPS lines from the log), OUTDIR/logcat.txt and
# OUTDIR/instrument.txt. Exit 0 only when the Dart test reported every test
# passed: the instrumentation's own count can read 0 when System UI stalls.
set -u
OUT=$1; S=${SERIAL:-emulator-5580}
case "$S" in emulator-*) ;; *) echo "emulators only, not $S"; exit 2 ;; esac
mkdir -p "$OUT"
HERE=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$HERE/../.." && pwd)
PKG=dev.fhirfli.scarab
A="adb -s $S"
PIN=1357
TEST=${TEST:-integration_test/lock_removed_key_test.dart}
STEPS=$OUT/steps.tsv; : > "$STEPS"
step() { printf '%s\t%s\t%s\n' "$(date +%T)" "$1" "$2" >> "$STEPS"; echo "$1 $2"; }

( cd "$ROOT" && exec flutter build apk --debug --config-only ) > "$OUT/config.log" 2>&1 \
  || { step build "config failed"; exit 1; }
( cd "$ROOT/android" && exec ./gradlew -q app:assembleAndroidTest app:assembleDebug \
    "-Ptarget=$ROOT/$TEST" ) > "$OUT/build.log" 2>&1
rc=$?; step build "rc=$rc"; [ $rc -ne 0 ] && exit 1
APK=$ROOT/build/app/outputs/flutter-apk/app-debug.apk
TAPK=$(find "$ROOT/build/app/outputs/apk/androidTest" -name '*.apk' | head -1)

$A uninstall $PKG > /dev/null 2>&1
$A uninstall $PKG.test > /dev/null 2>&1
$A install -r "$APK" > "$OUT/install.log" 2>&1 && $A install -r "$TAPK" >> "$OUT/install.log" 2>&1
rc=$?; step install "rc=$rc"; [ $rc -ne 0 ] && exit 1
# A PIN left by an earlier run is cleared first: set-pin refuses over one.
$A shell locksettings clear --old $PIN > /dev/null 2>&1
step lock "set: $($A shell locksettings set-pin $PIN 2>&1 | tr -d '\r')"
# Neither the app nor the vault's keys work behind the lock screen
# (measured 2026-12-27: "Keystore operation failed" with the lock screen
# up). Wake the phone and unlock it with the PIN, telling a stalled System
# UI to wait, until neither has the focus (as run_live.sh does).
$A shell svc power stayon true
clear_way() {
  local f
  f=$($A shell dumpsys window 2>/dev/null | grep -m1 mCurrentFocus)
  case "$f" in
    *"Not Responding"*) SERIAL=$S SCARAB_UI_DIR=$OUT/ui "$ROOT/tool/emulator/ui.sh" tap Wait > /dev/null
      return 1 ;;
    *NotificationShade*|*"=null"*) $A shell input keyevent 224; $A shell wm dismiss-keyguard
      sleep 2; $A shell input text $PIN; $A shell input keyevent 66; sleep 2
      return 1 ;;
  esac
  return 0
}
ready=0
for _ in $(seq 1 12); do clear_way && { ready=1; break; }; sleep 5; done
step unlock "ready=$ready $($A shell dumpsys window | grep -m1 mCurrentFocus | tr -d '\r')"
[ $ready = 1 ] || exit 1

$A logcat -c
$A logcat -v time > "$OUT/logcat.txt" 2>&1 &
CAT=$!
$A shell am instrument -w -r -e class $PKG.MainActivityTest \
  $PKG.test/androidx.test.runner.AndroidJUnitRunner > "$OUT/instrument.txt" 2>&1 &
RUN=$!
trap 'kill $CAT $RUN 2>/dev/null' EXIT

wait_for() {
  for _ in $(seq 1 600); do
    grep -q "${2:-LOCK_TEST}	$1" "$OUT/logcat.txt" && return 0
    kill -0 $RUN 2>/dev/null || return 1
    sleep 0.5
  done
  return 1
}
case "$TEST" in *lock_removed_key_test.dart)
  wait_for ready || { step ready "never"; exit 1; }
  step ready seen
  $A shell locksettings clear --old $PIN > "$OUT/clear.log" 2>&1
  step lock "cleared rc=$?"
  wait_for cleared || { step cleared "never"; exit 1; }
  $A shell locksettings set-pin $PIN > "$OUT/setpin.log" 2>&1
  step lock "set again rc=$?" ;;
*clipboard_test.dart)
  # What the screen shows as the recovery code is copied (Android 13 and
  # later show a sensitive copy hidden in their copy preview; screenshots
  # come out empty on these emulators), then home and back when the test
  # leaves.
  wait_for copied CLIP_TEST || { step copied "never"; exit 1; }
  sleep 1
  $A shell uiautomator dump /sdcard/clip_ui.xml > /dev/null 2>&1
  $A pull /sdcard/clip_ui.xml "$OUT/copied_ui.xml" > /dev/null 2>&1
  step copied "screen dump rc=$?"
  wait_for leave CLIP_TEST || { step leave "never"; exit 1; }
  $A shell input keyevent KEYCODE_HOME
  step leave "home rc=$?"
  sleep 4
  $A shell am start -a android.intent.action.MAIN \
    -c android.intent.category.LAUNCHER -n $PKG/.MainActivity > "$OUT/back.log" 2>&1
  step back "rc=$?" ;;
*hardware_keys_test.dart)
  # Locks the phone when the test asks, so it sees the keys refused while
  # locked (Android 15 and later).
  wait_for lock_me HW_KEYS || { step lock_me "never"; exit 1; }
  $A shell svc power stayon false
  $A shell input keyevent 223
  step lock "screen off rc=$?" ;;
esac
wait $RUN
sleep 1
sed -n 's/^.*I\/flutter *( *[0-9]*): \(LOCK_TEST\|VAULT_OPS\|HW_KEYS\|CLIP_TEST\)\t/\1\t/p' "$OUT/logcat.txt" > "$OUT/test_lines.tsv"
if grep -q "I/flutter.*All tests passed!" "$OUT/logcat.txt"; then
  step test pass; exit 0
fi
step test fail; exit 1
