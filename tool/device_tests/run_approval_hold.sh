#!/bin/bash
# SERIAL=<phone> PHONE_HOST=<this laptop's Wi-Fi address> [HOLD=12] [WIFI_ADB=1] run_approval_hold.sh OUTDIR
#
# What holding the approval watch open costs a real phone
# (integration_test/approval_hold_test.dart), against a real fhirant main
# server on this laptop that the phone reaches over Wi-Fi
# (live_main_server.dart with PHONE_HOST, approving only when asked).
#
# For a real phone, with its owner there: the install wipes Scarab on it,
# the owner unlocks it before the start, and types the phone's own screen
# lock when joining asks for it. Nothing is typed on the phone by this
# script.
#
# The phone is counted as on battery (`dumpsys battery unplug`) so Android
# keeps its battery counts while it is plugged in, and its screen kept on
# (screen_off_timeout one hour: Scarab locks when it leaves the screen).
# Both are put back at the end, whatever happens.
#
# At each phase's start the battery counts are reset; at its end Android's
# counts for Scarab are saved as OUTDIR/<phase>.batterystats.txt. Also
# OUTDIR/steps.tsv (this script), OUTDIR/hold_steps.tsv (the test's own
# steps, from the log), OUTDIR/server.log (with the relay's byte counts at
# each mark and each minute), OUTDIR/instrument.txt and OUTDIR/settings.txt
# (the phone's settings before). Exit 0 only when the test passed.
#
# WIFI_ADB=1: adb and the test's driver go over the Wi-Fi, not the cable
# (adb tcpip, then adb connect to the phone's wlan0 address). On
# 2026-12-24 the Pixel 7's USB link dropped at 21:23:58 after 27 steady
# minutes and flutter drive died with it (Service connection disposed).
# Over Wi-Fi a cable drop does not end the run, and the cable can be
# pulled for a true on-battery reading. adb usb at the end turns the
# phone's adb port back off.
set -u
OUT=$1
S=${SERIAL:?SERIAL is the phone}
HOST=${PHONE_HOST:?PHONE_HOST is this laptop\'s Wi-Fi address}
HOLD=${HOLD:-12}
case "$S" in emulator-*) echo "a real phone only; emulators use run_live.sh"; exit 2 ;; esac
mkdir -p "$OUT"
if [ "${WIFI_ADB:-0}" = 1 ]; then
  IP=$(adb -s "$S" shell ip -4 addr show wlan0 | sed -n 's/.*inet \([0-9.]*\)\/.*/\1/p' | head -1)
  [ -n "$IP" ] || { echo "no Wi-Fi address on $S"; exit 1; }
  adb -s "$S" tcpip 5555 > /dev/null || exit 1
  for _ in $(seq 1 20); do
    adb connect "$IP:5555" 2>&1 | grep -q "connected to" && break; sleep 1
  done
  adb -s "$IP:5555" get-state 2>/dev/null | grep -q device || { echo "adb connect $IP:5555 failed"; exit 1; }
  S=$IP:5555; WIFI=1
else
  WIFI=0
fi
HERE=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$HERE/../.." && pwd)
PKG=dev.fhirfli.scarab
A="adb -s $S"
SERVER_PORT=47130; PHONE_PORT=47131; CONTROL_PORT=47132
STEPS=$OUT/steps.tsv; : > "$STEPS"
step() { printf '%s\t%s\t%s\n' "$(date +%T)" "$1" "$2" >> "$STEPS"; echo "$1 $2"; }

# The phone's settings, put back at the end.
TIMEOUT0=$($A shell settings get system screen_off_timeout | tr -d '\r')
printf 'screen_off_timeout\t%s\n' "$TIMEOUT0" > "$OUT/settings.txt"
SERVER=; WATCH=
cleanup() {
  [ -n "$WATCH" ] && kill "$WATCH" 2>/dev/null
  if [ -n "$SERVER" ]; then pkill -P "$SERVER" 2>/dev/null; kill "$SERVER" 2>/dev/null; fi
  # A dropped link would skip the put-back silently (it did at 21:23:58
  # on 2026-12-24): wait up to 5 minutes for the phone to come back.
  timeout 300 $A wait-for-device || step restored "FAILED: $S gone for 5 minutes; settings NOT put back"
  $A shell dumpsys battery reset > /dev/null 2>&1
  $A shell settings put system screen_off_timeout "$TIMEOUT0" > /dev/null 2>&1
  step restored "screen_off_timeout $($A shell settings get system screen_off_timeout | tr -d '\r'), battery counted as plugged in"
  if [ "$WIFI" = 1 ]; then $A usb > /dev/null 2>&1; adb disconnect "$S" > /dev/null 2>&1; step restored "adb back on the cable only"; fi
}
trap cleanup EXIT
trap 'exit 130' INT TERM
$A shell settings put system screen_off_timeout 3600000
$A shell input keyevent 224

# 1. The main server.
( cd "$ROOT" && PHONE_HOST=$HOST HOLD_APPROVAL=1 MARK_DONE=$OUT/markdone \
    exec dart run tool/device_tests/live_main_server.dart \
    $SERVER_PORT $PHONE_PORT $CONTROL_PORT ) > "$OUT/server.log" 2>&1 &
SERVER=$!
for _ in $(seq 1 300); do grep -q "	listening	" "$OUT/server.log" && break; sleep 1; done
grep -q "	listening	" "$OUT/server.log" || { step server "never listened"; exit 1; }
step server "listening, pid $SERVER, phone reaches it at $HOST:$PHONE_PORT"
if $A shell "nc -z -w 5 $HOST $PHONE_PORT" > /dev/null 2>&1; then
  step wifi "phone reaches $HOST:$PHONE_PORT"
else
  step wifi "phone cannot reach $HOST:$PHONE_PORT"; exit 1
fi

# 2. The phone: unlocked by its owner, Scarab removed, the control port.
for i in $(seq 1 120); do
  f=$($A shell dumpsys window 2>/dev/null | grep -m1 mCurrentFocus)
  case "$f" in *NotificationShade*|*Keyguard*) ;; *) break ;; esac
  [ "$i" = 1 ] && step phone "locked: waiting for its owner to unlock it"
  sleep 5
done
case "$f" in *NotificationShade*|*Keyguard*) step phone "still locked after 10 min"; exit 1 ;; esac
$A uninstall $PKG > /dev/null 2>&1
$A shell dumpsys battery unplug
step phone "unlocked, Scarab removed, counted as on battery"
# The control port is reached over the Wi-Fi too: on 2026-12-24 an adb
# reverse set here was gone four minutes later (Connection refused at
# 127.0.0.1:47132), with no step of this script removing it.

# 3. At each mark: reset the counts at a start, save them at an end, then
# let the phase go on.
(
  seen=0
  while :; do
    n=$(grep -c "	mark	" "$OUT/server.log")
    while [ "$seen" -lt "$n" ]; do
      seen=$((seen + 1))
      phase=$(grep "	mark	" "$OUT/server.log" | sed -n "${seen}p" | cut -f3)
      case "$phase" in
        *-start) $A shell dumpsys batterystats --reset > /dev/null ;;
        *-end) $A shell dumpsys batterystats $PKG > "$OUT/${phase%-end}.batterystats.txt" ;;
      esac
      touch "$OUT/markdone.$phase"
      step mark "$phase"
    done
    sleep 1
  done
) &
WATCH=$!

# 4. The test, in a profile build (Flutter's performance guide: a debug
# build's CPU use is not the app's).
( cd "$ROOT" && exec flutter drive --profile --no-dds -d "$S" \
    --driver=test_driver/long_test.dart \
    --target=integration_test/approval_hold_test.dart \
    --dart-define=HOLD=$HOLD \
    --dart-define=CONTROL=http://$HOST:$CONTROL_PORT ) > "$OUT/instrument.txt" 2>&1
sed -n 's/^.*I\/flutter *( *[0-9]*): STEP\t//p' "$OUT/instrument.txt" > "$OUT/hold_steps.tsv"
if grep -qE 'All tests passed' "$OUT/instrument.txt"; then
  step test pass; exit 0
fi
# What the phone showed when it failed.
$A exec-out screencap -p > "$OUT/failed.png" 2>/dev/null
step test fail; exit 1
