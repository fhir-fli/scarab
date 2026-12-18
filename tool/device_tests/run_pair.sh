#!/bin/bash
# PHONE_A=SERIAL PHONE_B=SERIAL run_pair.sh OUTDIR [TEST]
#
# The phones come in the environment, not the arguments: the OnePlus's
# "is anyone else using it" check counts every laptop process whose command
# line names its serial, and would count this script.
#
# The device tests of the Tremulator feature list (tremulator
# docs/features.json, F00 onward). Builds Scarab and its device test once,
# starts a test fhirant server on this laptop, installs the app fresh on both
# phones, tells each its role (A or B), runs the test on both at once, then
# reads from the laptop what the app cannot see itself: Scarab's own
# notifications, the server's rows and the phones' galleries.
#
# Writes OUTDIR/steps.tsv (one line per step as it ends: time, step, device,
# result), OUTDIR/A.instrument.txt and B.instrument.txt (the test runner's
# output), OUTDIR/server.log, and the readers' outputs. Exit 0 only when both
# phones' tests passed.
#
# The OnePlus (3C15B1003EJ00000) is a person's own phone: the run waits until
# nothing else is using it (fhirant tool/device_checks/wait_phone_free.sh),
# never captures its screen, and reads only Scarab's own notifications and
# gallery items made during the run, as counts and Scarab's own text. The
# Pixel 7 (29081FDH2000E6) is never used.
#
# Needs: TREMULATOR (default ../tremulator next to the fhir checkout) with
# packages/tremulator_test_server, and adb.
set -u
OUT=$1; SA=$PHONE_A; SB=$PHONE_B; TEST=${2:-integration_test/f00_harness_test.dart}
mkdir -p "$OUT"
HERE=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$HERE/../.." && pwd)
TREM=${TREMULATOR:-/home/grey/dev/fhir/tremulator}
PKG=dev.fhirfli.scarab
PORT=${PORT:-47124}
STEPS=$OUT/steps.tsv; : > "$STEPS"
step() { printf '%s\t%s\t%s\t%s\n' "$(date +%T)" "$1" "$2" "$3" >> "$STEPS"; echo "$1 $2 $3"; }

for s in "$SA" "$SB"; do
  [ "$s" = 29081FDH2000E6 ] && { step refuse "$s" "the Pixel 7 is never used"; exit 2; }
done

# 1. Build once: the app with this test as its entry, and the runner.
# SKIP_BUILD=1 reuses the last build of the same TEST.
if [ -z "${SKIP_BUILD:-}" ]; then
  # The Gradle wrapper and the plugin list are generated, not kept in git.
  # --debug: a release list leaves out integration_test, a dev dependency,
  # and the runner then never hears the result.
  ( cd "$ROOT" && exec flutter build apk --debug --config-only ) > "$OUT/config.log" 2>&1 \
    || { step build all "config failed"; exit 1; }
  B64=$(printf 'SCARAB_EMULATOR_KEYSTORE=true' | base64 -w0)
  ( cd "$ROOT/android" && exec ./gradlew -q app:assembleAndroidTest app:assembleDebug \
      "-Ptarget=$ROOT/$TEST" "-Pdart-defines=$B64" ) > "$OUT/build.log" 2>&1
  rc=$?; step build all "rc=$rc"; [ $rc -ne 0 ] && exit 1
else step build all skipped; fi
APK=$ROOT/build/app/outputs/flutter-apk/app-debug.apk
TAPK=$ROOT/build/app/outputs/apk/androidTest/debug/app-debug-androidTest.apk
[ -f "$TAPK" ] || TAPK=$(find "$ROOT/build/app/outputs/apk/androidTest" -name '*.apk' | head -1)

# 2. The test server, stopped by its own pid at the end.
( cd "$TREM/packages/tremulator_test_server" && exec dart run tremulator_test_server:serve "$PORT" ) \
  > "$OUT/server.log" 2>&1 &
SERVER=$!
# The dart command is a wrapper script: stop its child, then it.
stop_server() { pkill -P $SERVER 2>/dev/null; kill $SERVER 2>/dev/null; }
trap stop_server EXIT
trap 'exit 130' INT TERM
# The first start compiles the server (measured over 60 s on 2026-12-17).
for _ in $(seq 1 300); do grep -q "listening $PORT$" "$OUT/server.log" && break; sleep 1; done
grep -q "listening $PORT$" "$OUT/server.log" || { step server laptop "never listened"; exit 1; }
step server laptop "listening $PORT pid $SERVER"

# 3. Each phone: free, fresh install, the server reachable as its own
# localhost, its role.
prepare() {
  local s=$1 role=$2 a="adb -s $1"
  if [ "$s" = 3C15B1003EJ00000 ]; then
    # Its arguments: the log it writes, then hours to wait (here 2).
    "${WAIT_PHONE_FREE:-/home/grey/dev/fhir/fhirant/tool/device_checks/wait_phone_free.sh}" \
      "$OUT/$role.wait.txt" 2 || { step free "$s" "not free in 2 hours"; return 1; }
  fi
  # An emulator is unlocked with its test PIN (1357, set by
  # `locksettings set-pin`); a real phone must already be unlocked by its
  # owner. Locked, the app's files and the gallery cannot be reached.
  case "$s" in emulator-*)
    # Kept awake through the run: a screen that sleeps brings back the lock
    # screen and the test stalls behind it (seen 2026-12-17).
    $a shell svc power stayon true
    $a shell settings put system screen_off_timeout 1800000
    $a shell input keyevent 224; sleep 1; $a shell wm dismiss-keyguard; sleep 2
    if ! $a shell dumpsys user | grep -q RUNNING_UNLOCKED; then
      $a shell input text 1357; $a shell input keyevent 66; sleep 5
    fi ;;
  esac
  local u=0
  for _ in $(seq 1 30); do
    $a shell dumpsys user > "$OUT/$role.user.txt" 2>&1
    grep -q 'State: RUNNING_UNLOCKED' "$OUT/$role.user.txt" && { u=1; break; }
    sleep 1
  done
  [ $u = 1 ] || { step unlocked "$s" "phone is locked"; return 1; }
  $a uninstall $PKG > /dev/null 2>&1
  $a uninstall $PKG.test > /dev/null 2>&1
  $a install -t "$APK" > "$OUT/$role.install.txt" 2>&1 || { step install "$s" failed; return 1; }
  $a install -t "$TAPK" >> "$OUT/$role.install.txt" 2>&1 || { step install "$s" "runner failed"; return 1; }
  $a reverse tcp:$PORT tcp:$PORT > /dev/null || { step reverse "$s" failed; return 1; }
  $a shell "echo $role | run-as $PKG sh -c 'mkdir -p files && cat > files/device_test_role'" \
    || { step role "$s" failed; return 1; }
  # The run's start on the phone's own clock, for the gallery reader.
  $a shell date +%s > "$OUT/$role.start.txt"
  step prepare "$s" "role $role"
}
prepare "$SA" A || exit 1
prepare "$SB" B || exit 1

# 4. Both at once.
run() {
  adb -s "$1" shell am instrument -w -r -e class $PKG.MainActivityTest \
    $PKG.test/androidx.test.runner.AndroidJUnitRunner > "$OUT/$2.instrument.txt" 2>&1
}
run "$SA" A & PA=$!
run "$SB" B & PB=$!
wait $PA; wait $PB
# A pass is JUnit's "OK (N tests)" with N at least 1: a Dart failure outside
# testWidgets reports no test at all, and then "OK (0 tests)".
passed() { grep -qE '^OK \([1-9][0-9]* tests?\)' "$1"; }
ok=0
for r in A B; do
  s=$SA; [ $r = B ] && s=$SB
  if passed "$OUT/$r.instrument.txt"; then step test "$s" pass
  else step test "$s" fail; ok=1; fi
done

# 5. What the app cannot see itself.
for r in A B; do
  s=$SA; [ $r = B ] && s=$SB
  if "$HERE/read_notifications.sh" "$s" $PKG > "$OUT/$r.notifications.tsv" 2> "$OUT/$r.notifications.err"; then
    step notifications "$s" "$(grep -c . "$OUT/$r.notifications.tsv") rows"
  else
    step notifications "$s" "reader failed: $(head -1 "$OUT/$r.notifications.err")"; ok=1
  fi
  # The reader's known positive, on an emulator only (never a notice on a
  # person's phone): one the shell posts must be read, title and text.
  case "$s" in emulator-*)
    tag=device-test-control-$$
    adb -s "$s" shell "cmd notification post -t 'Control title' $tag 'Control text'" > /dev/null
    if "$HERE/read_notifications.sh" "$s" com.android.shell 2>/dev/null \
        | grep -qxF "com.android.shell	Control title	Control text"; then
      step notification-control "$s" read
    else
      step notification-control "$s" failed; ok=1
    fi ;;
  # Unproven there until Scarab may post notifications (F04): then a control
  # posts and cancels one of Scarab's own from the test package.
  *) step notification-control "$s" "not run on a person's phone: reader unproven there" ;;
  esac
  since=$(cat "$OUT/$r.start.txt")
  "$HERE/count_gallery.sh" "$s" $PKG "$since" > "$OUT/$r.gallery.txt" 2>&1 \
    || { step gallery "$s" "reader failed: $(head -1 "$OUT/$r.gallery.txt")"; ok=1; continue; }
  n=$(cat "$OUT/$r.gallery.txt")
  step gallery "$s" "$n"
  # The counter's known positive: an item Scarab owns must count, and go.
  control() {
    adb -s "$s" shell am instrument -w -r -e class "$PKG.GalleryControl#$1" \
      $PKG.test/androidx.test.runner.AndroidJUnitRunner > "$OUT/$r.control-$1.txt" 2>&1
    passed "$OUT/$r.control-$1.txt"
  }
  # One finished item and one left pending must both count; remove runs
  # whatever happened before it, so nothing is left in the gallery.
  added=0; control add && control addPending && added=1
  c1=$("$HERE/count_gallery.sh" "$s" $PKG "$since" 2>&1)
  control remove; removed=$?
  c2=$("$HERE/count_gallery.sh" "$s" $PKG "$since" 2>&1)
  if [ $added = 1 ] && [ "$c1" = $((n + 2)) ] && [ $removed = 0 ] && [ "$c2" = "$n" ]; then
    step gallery-control "$s" "counted and removed"
  else
    step gallery-control "$s" "failed: added=$added counted=$c1 (want $((n + 2))) removed=$removed after=$c2"; ok=1
  fi
done
BASE=http://127.0.0.1:$PORT
if python3 -I "$HERE/read_server.py" "$BASE" > "$OUT/server_rows.tsv" 2>&1; then
  step server-rows laptop "$(grep -c . "$OUT/server_rows.tsv") rows"
else
  step server-rows laptop "reader failed: $(head -1 "$OUT/server_rows.tsv")"; ok=1
fi
# The server reader's known positive: a row the laptop writes must be read,
# and gone once deleted.
cid=$(curl -s -m 10 -X POST -H 'Content-Type: application/fhir+json' "$BASE/Communication" \
  -d '{"resourceType":"Communication","status":"in-progress","category":[{"coding":[{"system":"urn:device-test","code":"control"}]}]}' \
  | python3 -I -c 'import json,sys; print(json.load(sys.stdin)["id"])')
# Each read goes to a file and its exit code is checked: a failed read must
# not pass for a row that is gone.
read_rows() { python3 -I "$HERE/read_server.py" "$BASE" > "$OUT/$1" 2>&1; }
if [ -n "$cid" ] && read_rows server_control_1.tsv && grep -q "^Communication	$cid	" "$OUT/server_control_1.tsv" \
   && [ "$(curl -s -m 10 -o /dev/null -w '%{http_code}' -X DELETE "$BASE/Communication/$cid")" -lt 300 ] \
   && read_rows server_control_2.tsv && ! grep -q "	$cid	" "$OUT/server_control_2.tsv"; then
  step server-control laptop "read and removed"
else
  step server-control laptop failed; ok=1
fi
exit $ok
