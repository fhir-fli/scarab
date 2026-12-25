#!/bin/bash
# SERIAL=<phone> PHONE_HOST=<laptop Wi-Fi address> ORDER=<phases> \
#   [HOLD=10] [SETTLE=60] [APK=<built hold_app apk>] run_hold_power.sh OUTDIR
#
# What Scarab's held sockets cost a real phone, measured on the phone's own
# power meters and its network counts per app, at the start and end of
# each phase. Phases and their kinds: tool/device_tests/hold_app.dart.
#
# - Energy: a 3-second Perfetto trace (android.power, collect_power_rails)
#   decoded by rails.py into each rail's cumulative energy. On 2026-12-24
#   `dumpsys android.hardware.power.stats.IPowerStats/default` answered
#   FAILED_TRANSACTION and `dumpsys powerstats` lists the 24 rails with no
#   readings. Rails are measured downstream of the battery, so the cable
#   does not change them (perfetto.dev/docs/data-sources/battery-counters).
# - Data: `dumpsys netstats --poll` (empties the pending bytes), then
#   `dumpsys netstats detail`.
# - The app is the real one (hold_app.dart, a profile build started with
#   `am start`), not a test under flutter drive; adb stays on the USB
#   cable, so its traffic is not on the Wi-Fi.
#
# With the phone's owner there: the install wipes Scarab on the phone,
# and the owner types the phone's screen lock when the join asks for it.
# Nothing is typed on the phone by this script. Android's battery history
# and logs are left alone.
#
# Changed on the phone and put back at the end, whatever happens, from a
# copy kept outside OUTDIR (OWNER_SETTINGS) the first time it is read, so
# a leftover from a run that could not put them back is never taken for
# the owner's: screen_off_timeout (one hour while running: Scarab locks
# when it leaves the screen) and brightness (fixed manual, so the screen
# draws alike in every phase). This build is uninstalled at the end, only
# if this run installed it.
#
# OUTDIR must not exist. Writes steps.tsv, server.log, logcat.txt,
# phone_state.txt, <phase>-{start,end}.{power,netstats}.txt, settings.txt
# and checks.tsv. Exit 0 only when every check passed and the phone was
# put back.
set -u
OUT=${1:?OUTDIR}
S=${SERIAL:?SERIAL is the phone}
HOST=${PHONE_HOST:?PHONE_HOST is this laptop\'s Wi-Fi address}
ORDER=${ORDER:?ORDER, e.g. none,ping,waiting,live,none2,closed}
HOLD=${HOLD:-10}
SETTLE=${SETTLE:-60}
DEVICE=${DEVICE:-panther}
HERE=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$HERE/../.." && pwd)
OWNER_SETTINGS=${OWNER_SETTINGS:-$HOME/.cache/claude-tmp/scarab-hold-owner-settings-$S.txt}
case "$S" in emulator-*|*:*) echo "a real phone on its USB cable only"; exit 2 ;; esac
case "$HOLD" in ''|*[!0-9]*) echo "HOLD is whole minutes"; exit 2 ;; esac
case "$SETTLE" in ''|*[!0-9]*) echo "SETTLE is whole seconds"; exit 2 ;; esac
# The app touches the session at each phase's begin and end only: the
# longest stretch untouched (settle + hold, and end to the next phase's
# begin, 30 s) stays under the 15-minute idle lock
# (SessionController.idleLimit) with a minute to spare.
[ "$HOLD" -ge 2 ] && [ $((SETTLE + HOLD * 60)) -le 840 ] && [ "$SETTLE" -ge 30 ] \
  || { echo "need HOLD >= 2, SETTLE >= 30, SETTLE + HOLD*60 <= 840 s"; exit 2; }
for ph in ${ORDER//,/ }; do
  case "$ph" in closed*|none*|ping*|waiting*|live*) ;; *) echo "unknown phase $ph"; exit 2 ;; esac
done
[ "$(echo "$ORDER" | tr ',' '\n' | sort | uniq -d)" = "" ] || { echo "a phase name twice in ORDER"; exit 2; }
[ -e "$OUT" ] && { echo "$OUT exists: use a fresh OUTDIR"; exit 2; }
mkdir -p "$OUT"
PKG=dev.fhirfli.scarab
A="timeout 60 adb -s $S"
SERVER_PORT=47130; PHONE_PORT=47131; CONTROL_PORT=47132
STEPS=$OUT/steps.tsv; : > "$STEPS"
step() { printf '%s\t%s\t%s\n' "$(date +%T)" "$1" "$2" >> "$STEPS"; echo "$1 $2"; }
ms() { date +%s%3N; }
sleep_until() { local d=$(( $1 - $(ms) )); [ "$d" -gt 0 ] && sleep "$(awk "BEGIN{print $d/1000}")"; return 0; }
sh_() { $A shell -n "$@"; }

$A get-state 2>/dev/null | grep -q device || { echo "$S not attached"; exit 1; }
MODEL=$(sh_ getprop ro.product.device | tr -d '\r')
[ "$MODEL" = "$DEVICE" ] || { echo "$S is a '$MODEL', not '$DEVICE': refused"; exit 2; }

# The APK: built from this tree for this laptop's address.
APK=${APK:-$ROOT/build/app/outputs/flutter-apk/app-profile.apk}
[ -s "$APK" ] && [ -s "$APK.info" ] || { echo "no APK and APK.info at $APK (build_hold_apk.sh)"; exit 1; }
grep -q "^control	http://$HOST:$CONTROL_PORT\$" "$APK.info" \
  || { echo "the APK was built for another address: $(cat "$APK.info")"; exit 1; }
cp "$APK.info" "$OUT/apk.info"

# The owner's settings: the kept copy, or read now and kept.
setting() { sh_ settings get system "$1" | tr -d '\r'; }
if [ ! -s "$OWNER_SETTINGS" ]; then
  T0=$(setting screen_off_timeout); M0=$(setting screen_brightness_mode)
  B0=$(setting screen_brightness); F0=$(setting screen_brightness_float)
  for v in "$T0" "$M0" "$B0"; do
    case "$v" in ''|*[!0-9]*) echo "could not read the phone's settings: $v"; exit 1 ;; esac
  done
  [ "$T0" = 3600000 ] && { echo "screen_off_timeout is 3600000, this script's own: put the owner's back first"; exit 1; }
  printf '%s\t%s\t%s\t%s\n' "$T0" "$M0" "$B0" "$F0" > "$OWNER_SETTINGS"
fi
IFS=$'\t' read -r TIMEOUT0 BMODE0 BRIGHT0 BFLOAT0 < "$OWNER_SETTINGS"
printf 'owner (kept in %s)\ttimeout %s\tbrightness mode %s value %s float %s\n' \
  "$OWNER_SETTINGS" "$TIMEOUT0" "$BMODE0" "$BRIGHT0" "$BFLOAT0" > "$OUT/settings.txt"
printf 'before this run\ttimeout %s\tbrightness mode %s value %s float %s\n' \
  "$(setting screen_off_timeout)" "$(setting screen_brightness_mode)" \
  "$(setting screen_brightness)" "$(setting screen_brightness_float)" >> "$OUT/settings.txt"

SERVER=; INSTALLED=0; LOGFROM=$(sh_ date +%s.000 | tr -d '\r')
TRACE=/data/misc/perfetto-traces/scarab_hold.pftrace
cleanup() {
  trap '' INT TERM HUP
  if [ -n "$SERVER" ]; then kill "$SERVER" 2>/dev/null; wait "$SERVER" 2>/dev/null; fi
  if ! timeout 300 adb -s "$S" wait-for-device; then
    step restored "FAILED: $S gone for 5 minutes; settings NOT put back (owner's: $(cat "$OWNER_SETTINGS"))"
    exit 1
  fi
  # The app's log first: the uninstall deletes it.
  $A logcat -d -T "$LOGFROM" > "$OUT/logcat.txt" 2>&1
  sh_ rm -f $TRACE
  if [ "$INSTALLED" = 1 ]; then
    sh_ am force-stop $PKG; $A uninstall $PKG > /dev/null 2>&1
  fi
  sh_ settings put system screen_brightness_mode "$BMODE0"
  sh_ settings put system screen_brightness "$BRIGHT0"
  case "$BFLOAT0" in ''|null) ;; *) sh_ settings put system screen_brightness_float "$BFLOAT0" ;; esac
  sh_ settings put system screen_off_timeout "$TIMEOUT0"
  local t m b f
  t=$(setting screen_off_timeout); m=$(setting screen_brightness_mode)
  b=$(setting screen_brightness); f=$(setting screen_brightness_float)
  if [ "$t" = "$TIMEOUT0" ] && [ "$m" = "$BMODE0" ] && [ "$b" = "$BRIGHT0" ]; then
    step restored "timeout $t, brightness mode $m value $b float $f (owner's float $BFLOAT0); installed by this run: $INSTALLED, removed"
  else
    step restored "FAILED: timeout $t (owner $TIMEOUT0), brightness $m/$b (owner $BMODE0/$BRIGHT0)"
    exit 1
  fi
}
trap cleanup EXIT
trap 'exit 130' INT TERM HUP

PHONE_IP=$(sh_ ip -4 addr show wlan0 | sed -n 's/.*inet \([0-9.]*\)\/.*/\1/p' | head -1)
[ -n "$PHONE_IP" ] || { step wifi "the phone has no Wi-Fi address"; exit 1; }

# The phone's state, for the record: what else draws on the same rails.
{
  echo "airplane_mode_on $(sh_ settings get global airplane_mode_on | tr -d '\r')"
  echo "bluetooth_on $(sh_ settings get global bluetooth_on | tr -d '\r')"
  echo "ble_scan_always_enabled $(sh_ settings get global ble_scan_always_enabled | tr -d '\r')"
  echo "wifi_scan_always_enabled $(sh_ settings get global wifi_scan_always_enabled | tr -d '\r')"
  echo "location_mode $(sh_ settings get secure location_mode | tr -d '\r')"
  echo "night_display_activated $(sh_ settings get secure night_display_activated | tr -d '\r')"
  echo "ui_night_mode $(sh_ settings get secure ui_night_mode | tr -d '\r')"
  sh_ dumpsys battery | grep -E "level|temperature|AC powered|USB powered"
  echo "clock phone-laptop ms $(( $(sh_ date +%s%3N | tr -d '\r') - $(ms) ))"
} > "$OUT/phone_state.txt" 2>&1
grep -q "^bluetooth_on 0" "$OUT/phone_state.txt" \
  || { step phone "Bluetooth is on: it shares the Wi-Fi power rail; turn it off first"; exit 1; }

# 1. The main server, answering only the phone and this laptop.
( cd "$ROOT" && PHONE_HOST=$HOST HOLD_APPROVAL=1 ALLOW_FROM=$PHONE_IP \
    ORDER=$ORDER HOLD=$HOLD SETTLE=$SETTLE \
    exec dart run tool/device_tests/live_main_server.dart \
    $SERVER_PORT $PHONE_PORT $CONTROL_PORT ) > "$OUT/server.log" 2>&1 &
SERVER=$!
for _ in $(seq 1 300); do grep -q "	listening	" "$OUT/server.log" && break; sleep 1; done
grep -q "	listening	" "$OUT/server.log" || { step server "never listened: $(tail -2 "$OUT/server.log")"; exit 1; }
step server "listening, pid $SERVER; phone $PHONE_IP reaches it at $HOST:$PHONE_PORT"
sh_ "nc -z -w 5 $HOST $PHONE_PORT" > /dev/null 2>&1 \
  || { step wifi "phone cannot reach $HOST:$PHONE_PORT"; exit 1; }

# 2. The phone: unlocked by its owner, then this build alone.
for i in $(seq 1 120); do
  f=$(sh_ dumpsys window 2>/dev/null | grep -m1 mCurrentFocus)
  case "$f" in *NotificationShade*|*Keyguard*|*null*|'') ;; *) break ;; esac
  [ "$i" = 1 ] && step phone "locked or dark: waiting for its owner to unlock it"
  sleep 5
done
case "$f" in *NotificationShade*|*Keyguard*|*null*|'') step phone "still locked after 10 min"; exit 1 ;; esac
INSTALLED=1
$A uninstall $PKG > /dev/null 2>&1
timeout 300 adb -s "$S" install "$APK" > "$OUT/install.txt" 2>&1 \
  || { step install "failed: $(tail -1 "$OUT/install.txt")"; exit 1; }
UID_APP=$(sh_ cmd package list packages -U $PKG | sed -n "s/^package:$PKG uid:\([0-9]*\).*/\1/p" | tr -d '\r')
[ -n "$UID_APP" ] || { step install "no uid for $PKG"; exit 1; }
put() { sh_ settings put system "$1" "$2" && [ "$(setting "$1")" = "$2" ] \
  || { step phone "could not set $1 to $2"; exit 1; }; }
put screen_off_timeout 3600000
put screen_brightness_mode 0
put screen_brightness 128
step phone "installed (uid $UID_APP), screen on, brightness 128 manual"
sh_ am start -n $PKG/.MainActivity > /dev/null || { step app "am start failed"; exit 1; }
step app "started: it sets up and joins; the owner types the phone's screen lock"

# 3. The timeline, once the app has joined (the owner may take 10 min).
TL=
for _ in $(seq 1 600); do
  TL=$(curl -s -m 5 "http://127.0.0.1:$CONTROL_PORT/timeline")
  [ -n "$TL" ] && break
  grep -q '	report	{"phase":"error"' "$OUT/server.log" && break
  sleep 1
done
if [ -z "$TL" ]; then
  step join "no timeline: $(grep -m1 '	report	' "$OUT/server.log" || echo 'not joined in 10 minutes')"
  $A exec-out screencap -p > "$OUT/failed.png"; exit 1
fi
echo "$TL" > "$OUT/timeline.json"
step join "joined; timeline $ORDER, $HOLD min each, $SETTLE s settle"
python3 -I -c 'import json,sys
for p in json.load(open(sys.argv[1])): print(p["phase"], p["begin"], p["start"], p["end"], p["next"])' \
  "$OUT/timeline.json" > "$OUT/timeline.txt"

RAILS_CFG='buffers { size_kb: 1024 fill_policy: DISCARD }
data_sources { config { name: "android.power" android_power_config { battery_poll_ms: 1000 collect_power_rails: true } } }
duration_ms: 3000'
# A reading that fails stops the run at once, not at its end.
snap() {
  sh_ rm -f $TRACE
  echo "$RAILS_CFG" | $A shell perfetto --txt -c - -o $TRACE > "$OUT/$1.perfetto.log" 2>&1
  $A pull $TRACE "$OUT/$1.pftrace" > /dev/null 2>&1
  sh_ rm -f $TRACE
  python3 -I "$HERE/rails.py" "$OUT/$1.pftrace" > "$OUT/$1.power.txt" 2> "$OUT/$1.power.err" \
    || { step snap "FAILED power $1: $(tail -1 "$OUT/$1.power.err")"; exit 1; }
  sh_ dumpsys netstats --poll > /dev/null
  sh_ dumpsys netstats detail > "$OUT/$1.netstats.txt" 2> "$OUT/$1.netstats.err"
  grep -q '^UID stats:' "$OUT/$1.netstats.txt" || { step snap "FAILED netstats $1"; exit 1; }
  $A exec-out screencap -p > "$OUT/$1.png" 2>/dev/null
  step snap "$1"
}

# 4. Each phase: read at its start and end; the app stopped for closed.
exec 3< "$OUT/timeline.txt"
while read -r -u 3 phase begin start end next; do
  if [ "${phase%%[0-9]*}" = closed ]; then
    sleep_until $((begin + 5000))
    sh_ am force-stop $PKG
    step app "stopped for $phase"
  fi
  sleep_until "$start"; snap "$phase-start"
  sleep_until "$end"; snap "$phase-end"
  if [ "${phase%%[0-9]*}" = closed ]; then
    sleep_until "$next"
    sh_ am start -n $PKG/.MainActivity > /dev/null
    step app "started again after $phase"
  fi
done
exec 3<&-
LAST=$(tail -1 "$OUT/timeline.txt" | cut -d' ' -f5)
sleep_until $((LAST + 5000))

# 5. Checks.
python3 -I "$HERE/hold_power_checks.py" "$OUT" "$UID_APP" > "$OUT/checks.tsv"
CHECKS=$?
step checks "$(grep -c '	pass	' "$OUT/checks.tsv") pass, $(grep -c '	FAIL	' "$OUT/checks.tsv") fail"
[ "$CHECKS" = 0 ] || exit 1
exit 0
