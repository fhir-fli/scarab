#!/bin/bash
# SERIAL=<phone> PHONE_HOST=<laptop Wi-Fi address> ORDER=closed,none,waiting,live \
#   [HOLD=12] [SETTLE=60] [APK=<built hold_app apk>] run_hold_power.sh OUTDIR
#
# What Scarab's held sockets cost a real phone, measured on the phone's own
# power meters (the Pixel's on-device power rails: a 3-second Perfetto
# trace with android.power collect_power_rails, decoded by rails.py; on
# 2026-12-24 `dumpsys android.hardware.power.stats.IPowerStats/default`
# answered FAILED_TRANSACTION and `dumpsys powerstats` lists the rails but
# no readings) and its network counts per app (`dumpsys netstats --poll`,
# which empties the pending bytes, then `dumpsys netstats detail`), at the
# start and end of each phase. The app is the real one (tool/device_tests/hold_app.dart,
# a profile build started with `am start`), not a test under flutter
# drive, and adb stays on the USB cable so its traffic is not on the
# Wi-Fi. The phases and their times come from the laptop main server
# (live_main_server.dart with ORDER, HOLD, SETTLE): see hold_app.dart.
#
# With the phone's owner there: the install wipes Scarab on the phone,
# and the owner types the phone's screen lock when the join asks for it.
# Nothing is typed on the phone by this script. Android's battery history
# is left alone (no batterystats reset).
#
# Changed on the phone and put back at the end, whatever happens:
# screen_off_timeout (one hour while running: Scarab locks when it leaves
# the screen) and screen brightness (fixed, so the screen draws the same in
# every phase); this build is uninstalled at the end.
#
# OUTDIR must not exist. Writes steps.tsv, server.log, logcat.txt,
# <phase>-{start,end}.{power,netstats}.txt (power: rails.py's rows),
# settings.txt and checks.tsv.
# Exit 0 only when every check passed and the phone was put back.
set -u
OUT=${1:?OUTDIR}
S=${SERIAL:?SERIAL is the phone}
HOST=${PHONE_HOST:?PHONE_HOST is this laptop\'s Wi-Fi address}
ORDER=${ORDER:?ORDER, e.g. closed,none,waiting,live}
HOLD=${HOLD:-12}
SETTLE=${SETTLE:-60}
case "$S" in emulator-*|*:*) echo "a real phone on its USB cable only"; exit 2 ;; esac
# Under the 15-minute idle lock (SessionController.idleLimit): the app
# touches the session at each phase boundary only.
[ "$HOLD" -ge 1 ] && [ "$HOLD" -le 13 ] || { echo "HOLD must be 1..13 minutes"; exit 2; }
[ -e "$OUT" ] && { echo "$OUT exists: use a fresh OUTDIR"; exit 2; }
mkdir -p "$OUT"
HERE=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$HERE/../.." && pwd)
PKG=dev.fhirfli.scarab
A="adb -s $S"
SERVER_PORT=47130; PHONE_PORT=47131; CONTROL_PORT=47132
STEPS=$OUT/steps.tsv; : > "$STEPS"
step() { printf '%s\t%s\t%s\n' "$(date +%T)" "$1" "$2" >> "$STEPS"; echo "$1 $2"; }
ms() { date +%s%3N; }
sleep_until() { local d=$(( $1 - $(ms) )); [ "$d" -gt 0 ] && sleep "$(awk "BEGIN{print $d/1000}")"; return 0; }

$A get-state 2>/dev/null | grep -q device || { echo "$S not attached"; exit 1; }

# The phone's settings, read and checked before anything changes.
setting() { $A shell settings get system "$1" | tr -d '\r'; }
TIMEOUT0=$(setting screen_off_timeout)
BMODE0=$(setting screen_brightness_mode)
BRIGHT0=$(setting screen_brightness)
printf 'screen_off_timeout\t%s\nscreen_brightness_mode\t%s\nscreen_brightness\t%s\n' \
  "$TIMEOUT0" "$BMODE0" "$BRIGHT0" > "$OUT/settings.txt"
for v in "$TIMEOUT0" "$BMODE0" "$BRIGHT0"; do
  case "$v" in ''|*[!0-9]*) echo "could not read the phone's settings: $v"; exit 1 ;; esac
done
# One hour is what this script sets: a leftover from a run that could not
# put it back, never the owner's setting.
[ "$TIMEOUT0" = 3600000 ] && { echo "screen_off_timeout is 3600000, a leftover: put it back first"; exit 1; }

SERVER=; RESTORED=0
cleanup() {
  trap '' INT TERM HUP
  if [ -n "$SERVER" ]; then kill "$SERVER" 2>/dev/null; wait "$SERVER" 2>/dev/null; fi
  if ! timeout 300 $A wait-for-device; then
    step restored "FAILED: $S gone for 5 minutes; settings NOT put back (timeout $TIMEOUT0, brightness $BMODE0/$BRIGHT0)"
    exit 1
  fi
  $A shell am force-stop $PKG > /dev/null 2>&1
  $A uninstall $PKG > /dev/null 2>&1
  $A shell settings put system screen_off_timeout "$TIMEOUT0"
  $A shell settings put system screen_brightness "$BRIGHT0"
  $A shell settings put system screen_brightness_mode "$BMODE0"
  local t b m
  t=$(setting screen_off_timeout); b=$(setting screen_brightness); m=$(setting screen_brightness_mode)
  if [ "$t" = "$TIMEOUT0" ] && [ "$b" = "$BRIGHT0" ] && [ "$m" = "$BMODE0" ]; then
    RESTORED=1
    step restored "timeout $t, brightness mode $m value $b, this build uninstalled"
  else
    step restored "FAILED: timeout $t (was $TIMEOUT0), brightness $m/$b (was $BMODE0/$BRIGHT0)"
    exit 1
  fi
}
trap cleanup EXIT
trap 'exit 130' INT TERM HUP

PHONE_IP=$($A shell ip -4 addr show wlan0 | sed -n 's/.*inet \([0-9.]*\)\/.*/\1/p' | head -1)
[ -n "$PHONE_IP" ] || { step wifi "the phone has no Wi-Fi address"; exit 1; }

# 1. The main server, answering only the phone and this laptop.
( cd "$ROOT" && PHONE_HOST=$HOST HOLD_APPROVAL=1 ALLOW_FROM=$PHONE_IP \
    ORDER=$ORDER HOLD=$HOLD SETTLE=$SETTLE \
    exec dart run tool/device_tests/live_main_server.dart \
    $SERVER_PORT $PHONE_PORT $CONTROL_PORT ) > "$OUT/server.log" 2>&1 &
SERVER=$!
for _ in $(seq 1 300); do grep -q "	listening	" "$OUT/server.log" && break; sleep 1; done
grep -q "	listening	" "$OUT/server.log" || { step server "never listened"; exit 1; }
step server "listening, pid $SERVER; phone $PHONE_IP reaches it at $HOST:$PHONE_PORT"
$A shell "nc -z -w 5 $HOST $PHONE_PORT" > /dev/null 2>&1 \
  || { step wifi "phone cannot reach $HOST:$PHONE_PORT"; exit 1; }

# 2. The phone: unlocked by its owner, then this build alone.
for i in $(seq 1 120); do
  f=$($A shell dumpsys window 2>/dev/null | grep -m1 mCurrentFocus)
  case "$f" in *NotificationShade*|*Keyguard*) ;; *) break ;; esac
  [ "$i" = 1 ] && step phone "locked: waiting for its owner to unlock it"
  sleep 5
done
case "$f" in *NotificationShade*|*Keyguard*) step phone "still locked after 10 min"; exit 1 ;; esac
APK=${APK:-$ROOT/build/app/outputs/flutter-apk/app-profile.apk}
[ -s "$APK" ] || { step build "no APK at $APK"; exit 1; }
$A uninstall $PKG > /dev/null 2>&1
$A install "$APK" > "$OUT/install.txt" 2>&1 || { step install "failed: $(tail -1 "$OUT/install.txt")"; exit 1; }
UID_APP=$($A shell cmd package list packages -U $PKG | sed -n "s/^package:$PKG uid:\([0-9]*\).*/\1/p" | tr -d '\r')
[ -n "$UID_APP" ] || { step install "no uid for $PKG"; exit 1; }
$A shell settings put system screen_off_timeout 3600000
$A shell settings put system screen_brightness_mode 0
$A shell settings put system screen_brightness 128
$A logcat -c
step phone "installed (uid $UID_APP), screen on, brightness 128 manual"
$A shell am start -n $PKG/.MainActivity > /dev/null
step app "started: it sets up and joins; the owner types the phone's screen lock"

# 3. The timeline, once the app has joined (the owner may take 10 min).
TL=
for _ in $(seq 1 600); do
  TL=$(curl -s "http://127.0.0.1:$CONTROL_PORT/timeline")
  [ -n "$TL" ] && break
  sleep 1
done
[ -n "$TL" ] || { step join "no timeline after 10 minutes"; $A exec-out screencap -p > "$OUT/failed.png"; exit 1; }
echo "$TL" > "$OUT/timeline.json"
step join "joined; timeline $ORDER, $HOLD min each, $SETTLE s settle"

RAILS_CFG='buffers { size_kb: 1024 fill_policy: DISCARD }
data_sources { config { name: "android.power" android_power_config { battery_poll_ms: 1000 collect_power_rails: true } } }
duration_ms: 3000'
snap() {
  local tr=/data/misc/perfetto-traces/scarab_hold.pftrace
  echo "$RAILS_CFG" | $A shell perfetto --txt -c - -o $tr > "$OUT/$1.perfetto.log" 2>&1
  $A pull $tr "$OUT/$1.pftrace" > /dev/null 2>&1
  $A shell rm -f $tr
  python3 -I "$HERE/rails.py" "$OUT/$1.pftrace" > "$OUT/$1.power.txt" 2>&1
  $A shell dumpsys netstats --poll > /dev/null 2>&1
  $A shell dumpsys netstats detail > "$OUT/$1.netstats.txt" 2>&1
  [ -s "$OUT/$1.power.txt" ] && [ -s "$OUT/$1.netstats.txt" ] || step snap "EMPTY $1"
  step snap "$1"
}

# 4. Each phase: counts at its start and end; the app stopped for closed.
python3 -I -c 'import json,sys
for p in json.load(open(sys.argv[1])): print(p["phase"], p["begin"], p["start"], p["end"])' \
  "$OUT/timeline.json" > "$OUT/timeline.txt"
while read -r phase begin start end; do
  if [ "$phase" = closed ]; then
    sleep_until $((begin + 20000))
    $A shell am force-stop $PKG
    step app "stopped for closed"
  fi
  sleep_until "$start"; snap "$phase-start"
  sleep_until "$end"; snap "$phase-end"
  if [ "$phase" = closed ]; then
    $A shell am start -n $PKG/.MainActivity > /dev/null
    step app "started again after closed"
  fi
done < "$OUT/timeline.txt"
LAST_END=$(tail -1 "$OUT/timeline.txt" | cut -d' ' -f4)
sleep_until $((LAST_END + 30000))
$A logcat -d > "$OUT/logcat.txt" 2>&1

# 5. Checks.
python3 -I "$HERE/hold_power_checks.py" "$OUT" "$UID_APP" > "$OUT/checks.tsv"
CHECKS=$?
step checks "$(grep -c '	pass	' "$OUT/checks.tsv") pass, $(grep -c '	FAIL	' "$OUT/checks.tsv") fail"
[ "$CHECKS" = 0 ] || exit 1
exit 0
