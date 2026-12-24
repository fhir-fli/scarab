#!/bin/bash
# SERIAL=emulator-5554 run_live.sh OUTDIR
#
# Live updates on a phone (integration_test/live_updates_test.dart) against
# a real fhirant main server on this laptop (live_main_server.dart). Builds
# the app with the test as its entry, starts the main server, installs the
# app fresh, makes the main server reachable from the phone as its own
# 127.0.0.1 (adb reverse), runs the test, and answers the phone's own
# screen-lock prompt (phone PIN 1357, set with `locksettings set-pin`) when
# joining asks for it.
#
# Emulators only: the install wipes Scarab on the phone, and the prompt is
# answered by typing on it.
#
# Writes OUTDIR/steps.tsv (this script's steps as they end), OUTDIR/live_steps.tsv
# (the test's own steps, read from the phone at the end), OUTDIR/server.log,
# OUTDIR/prompts.log (each screen-lock prompt answered) and
# OUTDIR/instrument.txt. Exit 0 only when the test passed.
set -u
OUT=$1; S=${SERIAL:-emulator-5554}
case "$S" in emulator-*) ;; *) echo "emulators only, not $S"; exit 2 ;; esac
mkdir -p "$OUT"
HERE=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$HERE/../.." && pwd)
PKG=dev.fhirfli.scarab
A="adb -s $S"
SERVER_PORT=47130; PHONE_PORT=47131; CONTROL_PORT=47132
PHONE_PIN=1357
STEPS=$OUT/steps.tsv; : > "$STEPS"
step() { printf '%s\t%s\t%s\n' "$(date +%T)" "$1" "$2" >> "$STEPS"; echo "$1 $2"; }

# 1. Build: the app with the test as its entry, and the runner.
if [ -z "${SKIP_BUILD:-}" ]; then
  ( cd "$ROOT" && exec flutter build apk --debug --config-only ) > "$OUT/config.log" 2>&1 \
    || { step build "config failed"; exit 1; }
  B64=$(printf 'SCARAB_EMULATOR_KEYSTORE=true' | base64 -w0)
  ( cd "$ROOT/android" && exec ./gradlew -q app:assembleAndroidTest app:assembleDebug \
      "-Ptarget=$ROOT/integration_test/live_updates_test.dart" "-Pdart-defines=$B64" ) \
    > "$OUT/build.log" 2>&1
  rc=$?; step build "rc=$rc"; [ $rc -ne 0 ] && exit 1
else step build skipped; fi
APK=$ROOT/build/app/outputs/flutter-apk/app-debug.apk
TAPK=$(find "$ROOT/build/app/outputs/apk/androidTest" -name '*.apk' | head -1)

# 2. The main server, stopped by its own pid at the end.
( cd "$ROOT" && exec dart run tool/device_tests/live_main_server.dart \
    $SERVER_PORT $PHONE_PORT $CONTROL_PORT ) > "$OUT/server.log" 2>&1 &
SERVER=$!
WATCH=
cleanup() {
  [ -n "$WATCH" ] && kill "$WATCH" 2>/dev/null
  pkill -P $SERVER 2>/dev/null; kill $SERVER 2>/dev/null
  $A reverse --remove tcp:$PHONE_PORT > /dev/null 2>&1
  $A reverse --remove tcp:$CONTROL_PORT > /dev/null 2>&1
}
trap cleanup EXIT
trap 'exit 130' INT TERM
for _ in $(seq 1 300); do grep -q "	listening	" "$OUT/server.log" && break; sleep 1; done
grep -q "	listening	" "$OUT/server.log" || { step server "never listened"; exit 1; }
step server "listening, pid $SERVER"

# 3. The phone: awake, unlocked, a fresh install, the ports.
$A shell svc power stayon true
$A shell settings put system screen_off_timeout 1800000
# What has the focus decides: the lock screen (NotificationShade) is
# unlocked with the phone PIN, and a System UI that stalls after boot
# ("isn't responding", seen 2026-12-21 and 2026-12-23) is told to wait.
export SCARAB_UI_DIR=$OUT/ui
clear_way() {
  local f
  f=$($A shell dumpsys window 2>/dev/null | grep -m1 mCurrentFocus)
  case "$f" in
    *"Not Responding"*) "$ROOT/tool/emulator/ui.sh" tap Wait > /dev/null
      echo "$(date +%T) told a stalled System UI to wait"; return 1 ;;
    *NotificationShade*) $A shell input keyevent 224; $A shell wm dismiss-keyguard
      sleep 2; $A shell input text $PHONE_PIN; $A shell input keyevent 66
      echo "$(date +%T) unlocked the lock screen"; return 1 ;;
  esac
  return 0
}
$A shell input keyevent 224
ready=0
for _ in $(seq 1 12); do clear_way >> "$OUT/prompts.log" && { ready=1; break; }; sleep 10; done
[ $ready = 1 ] || { step phone "lock screen or stalled System UI would not clear"; exit 1; }
$A uninstall $PKG > /dev/null 2>&1
$A uninstall $PKG.test > /dev/null 2>&1
$A install -t "$APK" > "$OUT/install.txt" 2>&1 || { step install failed; exit 1; }
$A install -t "$TAPK" >> "$OUT/install.txt" 2>&1 || { step install "runner failed"; exit 1; }
$A reverse tcp:$PHONE_PORT tcp:$PHONE_PORT > /dev/null || { step reverse failed; exit 1; }
$A reverse tcp:$CONTROL_PORT tcp:$CONTROL_PORT > /dev/null || { step reverse failed; exit 1; }
step phone "installed, ports reversed"

# 4. The phone's own screen-lock prompt, answered when it has the focus.
# Logs every change of focus, so a prompt it does not recognise shows.
(
  last=
  while :; do
    f=$($A shell dumpsys window 2>/dev/null | grep -m1 mCurrentFocus)
    if [ "$f" != "$last" ]; then echo "$(date +%T) focus $f"; last=$f; fi
    clear_way || { sleep 3; continue; }
    if echo "$f" | grep -qiE 'BiometricPrompt|Credential|AuthContainer'; then
      sleep 1; $A shell input text $PHONE_PIN; $A shell input keyevent 66
      echo "$(date +%T) typed phone PIN"; sleep 3
    fi
    sleep 1
  done
) >> "$OUT/prompts.log" 2>&1 &
WATCH=$!

# 5. The test.
$A shell am instrument -w -r -e class $PKG.MainActivityTest \
  $PKG.test/androidx.test.runner.AndroidJUnitRunner > "$OUT/instrument.txt" 2>&1
$A shell "run-as $PKG cat files/live_steps.tsv" > "$OUT/live_steps.tsv" 2>&1
if grep -qE '^OK \([1-9][0-9]* tests?\)' "$OUT/instrument.txt"; then
  step test pass; exit 0
fi
step test fail; exit 1
