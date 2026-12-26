#!/bin/bash
# SERIAL=<phone> PHONE_HOST=<laptop Wi-Fi address> ORDER=<phases> \
#   [HOLD=10] [SETTLE=60] [APK=<built hold_app apk>] run_hold_power.sh OUTDIR
#
# What Scarab's held sockets cost a real phone, measured on the phone's own
# power meters through the whole run and its network counts per app at
# each phase's start and end. Phases and their kinds: hold_app.dart.
# ORDER rules: one waiting and one live at most, waiting before live (an
# approval cannot be undone, and a second live phase would meet the
# binding's renewal at 55 minutes).
#
# - Energy: one Perfetto trace for the whole run (android.power,
#   collect_power_rails, polled every 250 ms), decoded by rails.py; each
#   phase's energy per rail is read from it between the phase's start and
#   end, on the phone's boot-time clock (rail timestamps), which the
#   offset recorded at the start ties to this laptop's clock. On
#   2026-12-24 `dumpsys android.hardware.power.stats.IPowerStats/default`
#   answered FAILED_TRANSACTION and `dumpsys powerstats` lists the 24
#   rails with no readings. Rails are measured downstream of the battery,
#   so the cable does not change them
#   (perfetto.dev/docs/data-sources/battery-counters).
# - Data: `dumpsys netstats --poll` (empties the pending bytes), then
#   `dumpsys netstats detail`; and the main server's relay, which logs
#   each chunk (CHUNKS) and each connection's address.
# - The app is the real one (hold_app.dart, a profile build started with
#   `am start`), not a test under flutter drive; adb stays on the USB
#   cable, so its traffic is not on the Wi-Fi.
#
# With the phone's owner there: the install wipes Scarab on the phone,
# and the owner types the phone's screen lock when the join asks for it.
# Bluetooth must be off (it shares the Wi-Fi rail) and "Stay awake" on
# (the screen stays on while the cable is in: Scarab locks when it leaves
# the screen). Nothing is typed on the phone by this script. Android's
# battery history and logs are left alone. The app's screen cannot be
# captured (FLAG_SECURE): the GPU rail shows whether it drew frames.
#
# Changed on the phone and put back at the end, whatever happens, from a
# copy kept outside OUTDIR (OWNER_SETTINGS) until a run has put them back:
# screen_off_timeout (two hours while running) and brightness (fixed
# manual, so the screen draws alike in every phase). This build is
# uninstalled at the end, only if this run installed it.
#
# OUTDIR must not exist. Writes steps.tsv, server.log, logcat.txt,
# phone_state.txt, rails.tsv (every reading), <phase>-{start,end}.netstats.txt,
# <phase>-{start,end}.battery.txt and .radio.txt (Wi-Fi signal, thermal
# status), settings.txt, clock.txt, checks.tsv and events.tsv
# (hold_power_events.py). Readout files hold the Wi-Fi network's name:
# never commit them.
# Exit 0 only when every check passed and the phone was put back.
set -u
OUT=${1:?OUTDIR}
S=${SERIAL:?SERIAL is the phone}
HOST=${PHONE_HOST:?PHONE_HOST is this laptop\'s Wi-Fi address}
ORDER=${ORDER:?ORDER, e.g. none,beacon,waiting,live,none2,closed}
HOLD=${HOLD:-10}
SETTLE=${SETTLE:-60}
DEVICE=${DEVICE:-panther}
HERE=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$HERE/../.." && pwd)
# Kept outside ~/.cache/claude-tmp, whose cleaner deletes after 2 days.
OWNER_SETTINGS=${OWNER_SETTINGS:-$HOME/.cache/scarab-hold/owner-settings-$S.txt}
mkdir -p "$(dirname "$OWNER_SETTINGS")"
case "$S" in emulator-*|*:*) echo "a real phone on its USB cable only"; exit 2 ;; esac
case "$HOLD" in ''|*[!0-9]*) echo "HOLD is whole minutes"; exit 2 ;; esac
case "$SETTLE" in ''|*[!0-9]*) echo "SETTLE is whole seconds"; exit 2 ;; esac
# The app touches the session at each phase's begin and end only: settle +
# hold stays under the 15-minute idle lock (SessionController.idleLimit)
# with a minute to spare.
[ "$HOLD" -ge 2 ] && [ "$SETTLE" -ge 30 ] && [ $((SETTLE + HOLD * 60)) -le 840 ] \
  || { echo "need HOLD >= 2, SETTLE >= 30, SETTLE + HOLD*60 <= 840 s"; exit 2; }
# Phase names: a kind, then digits only (the app and the checks drop
# trailing digits the same way).
N=0; SEEN_WAIT=0; SEEN_LIVE=0
IFS=, read -r -a PHASES <<< "$ORDER"
[ "${ORDER: -1}" = , ] && { echo "ORDER ends in a comma"; exit 2; }
for ph in "${PHASES[@]}"; do
  [[ "$ph" =~ ^(closed|none|beacon|waiting|live)[0-9]*$ ]] || { echo "bad phase name '$ph'"; exit 2; }
  k=${BASH_REMATCH[1]}
  [ "$k" = waiting ] && { [ "$SEEN_WAIT" = 1 ] && { echo "two waiting phases"; exit 2; }; SEEN_WAIT=1; }
  [ "$k" = live ] && { [ "$SEEN_WAIT" = 1 ] || { echo "live before waiting"; exit 2; }
                       [ "$SEEN_LIVE" = 1 ] && { echo "two live phases"; exit 2; }; SEEN_LIVE=1; }
  N=$((N + 1))
done
[ "$(printf '%s\n' "${PHASES[@]}" | sort | uniq -d)" = "" ] || { echo "a phase name twice in ORDER"; exit 2; }
RUN_S=$(( N * (SETTLE + HOLD * 60 + 30) + 10 ))
[ "$RUN_S" -le 6600 ] || { echo "the run would take $RUN_S s: over 110 minutes"; exit 2; }
[ -e "$OUT" ] && { echo "$OUT exists: use a fresh OUTDIR"; exit 2; }
mkdir -p "$OUT"
PKG=dev.fhirfli.scarab
# KILL: this laptop's timeout (uutils) sends TERM, which a child may ignore.
A="timeout -s KILL 60 adb -s $S"
SERVER_PORT=47130; PHONE_PORT=47131; CONTROL_PORT=47132
STEPS=$OUT/steps.tsv; : > "$STEPS"
step() { printf '%s\t%s\t%s\n' "$(date +%T)" "$1" "$2" >> "$STEPS"; echo "$1 $2"; }
# Epoch ms from %N: this laptop's date (uutils 0.10.0) prints %3N wrong
# when the milliseconds are under 100 (1798177105083 came out as ...797).
ms() { local n; n=$(date +%s%N); echo "${n:0:13}"; }
# A sleep a TERM can cut short (the trap runs once the wait returns).
sleep_until() {
  local d=$(( $1 - $(ms) ))
  [ "$d" -gt 0 ] || return 0
  sleep "$(awk "BEGIN{print $d/1000}")" & wait $!
}
sh_() { $A shell -n "$@"; }
RUN_FROM=$(ms)
# The phone's USB link going and coming back, from this laptop's kernel
# log (usb_events.py): each reconnection is work on the phone, so a phase
# with any fails its checks (2026-12-25: 391 in one afternoon, unseen).
# Written aside and moved in only when whole: a reader killed part-way
# (Ctrl-C in cleanup) must not leave an empty or cut file that reads as
# "no drops" (review of ceec05e).
usb_log() {
  python3 -I "$HERE/usb_events.py" "$S" "$RUN_FROM" "$(ms)" > "$OUT/usb_events.tsv.part" 2> "$OUT/usb_events.err" \
    && mv "$OUT/usb_events.tsv.part" "$OUT/usb_events.tsv"
}
TRACE_STARTED=0
# Waits (30 s at most) until process $1 on the phone has exited. Only the
# phone's own answer "gone" ends the wait: an adb failure while the link
# is down is not the process exiting (review of 13e9b69).
gone() {
  local i
  for i in $(seq 1 30); do
    [ "$(sh_ "kill -0 $1 2>/dev/null && echo alive || echo gone" 2>/dev/null | tr -d '\r')" = gone ] && return 0
    sleep 1
  done
  return 1
}

$A get-state 2>/dev/null | grep -q device || { echo "$S not attached"; exit 1; }
MODEL=$(sh_ getprop ro.product.device | tr -d '\r')
[ "$MODEL" = "$DEVICE" ] || { echo "$S is a '$MODEL', not '$DEVICE': refused"; exit 2; }

# The APK: built from this tree for this laptop's address.
APK=${APK:-$ROOT/build/app/outputs/flutter-apk/app-profile.apk}
[ -s "$APK" ] && [ -s "$APK.info" ] || { echo "no APK and APK.info at $APK (build_hold_apk.sh)"; exit 1; }
grep -q "^control	http://$HOST:$CONTROL_PORT\$" "$APK.info" \
  || { echo "the APK was built for another address: $(cat "$APK.info")"; exit 1; }
cp "$APK.info" "$OUT/apk.info"

# The owner's settings: the kept copy (a run that could not put them back
# left it), or read now and kept until this run has put them back.
setting() { sh_ settings get system "$1" | tr -d '\r'; }
if [ ! -s "$OWNER_SETTINGS" ]; then
  T0=$(setting screen_off_timeout); M0=$(setting screen_brightness_mode)
  B0=$(setting screen_brightness); F0=$(setting screen_brightness_float)
  for v in "$T0" "$M0" "$B0"; do
    case "$v" in ''|*[!0-9]*) echo "could not read the phone's settings: $v"; exit 1 ;; esac
  done
  [ "$T0" = 7200000 ] && { echo "screen_off_timeout is 7200000, this script's own: put the owner's back first"; exit 1; }
  printf '%s\t%s\t%s\t%s\n' "$T0" "$M0" "$B0" "$F0" > "$OWNER_SETTINGS"
fi
IFS=$'\t' read -r TIMEOUT0 BMODE0 BRIGHT0 BFLOAT0 < "$OWNER_SETTINGS"
printf 'owner (kept in %s)\ttimeout %s\tbrightness mode %s value %s float %s\n' \
  "$OWNER_SETTINGS" "$TIMEOUT0" "$BMODE0" "$BRIGHT0" "$BFLOAT0" > "$OUT/settings.txt"
printf 'before this run\ttimeout %s\tbrightness mode %s value %s float %s\n' \
  "$(setting screen_off_timeout)" "$(setting screen_brightness_mode)" \
  "$(setting screen_brightness)" "$(setting screen_brightness_float)" >> "$OUT/settings.txt"

SERVER=; INSTALLED=0; PERFETTO=
LOGFROM=$(sh_ date +%s.000 | tr -d '\r')
TRACE=/data/misc/perfetto-traces/scarab_hold.pftrace
# The trace's pid, written on the phone, so cleanup finds it even when this
# laptop never read it (Ctrl-C while it started).
TPID=/data/local/tmp/scarab_hold.pid
cleanup() {
  # A handler, not an ignore: children get the default action back, so
  # the timeouts below still work.
  trap 'true' INT TERM HUP
  if [ -n "$SERVER" ]; then kill "$SERVER" 2>/dev/null; wait "$SERVER" 2>/dev/null; fi
  if ! timeout -s KILL 300 adb -s "$S" wait-for-device; then
    step restored "FAILED: $S gone for 5 minutes. NOT put back: settings (owner's: $(cat "$OWNER_SETTINGS")); this build may be installed (installed by this run: $INSTALLED); a rail trace may still run (pid in $TPID) and $TRACE may be on the phone"
    exit 1
  fi
  local tp
  tp=$(sh_ cat $TPID 2>/dev/null | tr -d '\r' | tail -1)
  case "$tp" in ''|*[!0-9]*) ;; *)
    sh_ kill "$tp" 2>/dev/null
    # As the normal path: wait (30 s at most) until it has written and gone.
    gone "$tp" ;;
  esac
  sh_ rm -f $TPID
  $A logcat -d -T "$LOGFROM" > "$OUT/logcat.txt" 2>&1
  # A run cut short keeps what it recorded: run 3 of 2026-12-25 lost 4 of
  # its 6 phases when this removed the trace unread.
  # Only this run's own trace (an earlier run's may still be on the phone
  # until this one starts its own), and only when it was not pulled whole.
  if [ "$TRACE_STARTED" = 1 ] && [ ! -s "$OUT/rails.pftrace" ] && sh_ ls $TRACE > /dev/null 2>&1; then
    if timeout -s KILL 300 adb -s "$S" pull $TRACE "$OUT/rails-partial.pftrace.part" > /dev/null 2>&1; then
      mv "$OUT/rails-partial.pftrace.part" "$OUT/rails-partial.pftrace"
      step trace "cut short: kept as rails-partial.pftrace ($(stat -c %s "$OUT/rails-partial.pftrace") bytes)"
    else
      step trace "cut short: pull of the trace FAILED; left on the phone at $TRACE"
      SKIP_TRACE_RM=1
    fi
  fi
  usb_log || step usb "FAILED: $(tail -1 "$OUT/usb_events.err")"
  [ "${SKIP_TRACE_RM:-0}" = 1 ] || sh_ rm -f $TRACE
  local removed=no
  if [ "$INSTALLED" = 1 ]; then
    sh_ am force-stop $PKG
    $A uninstall $PKG > /dev/null 2>&1
    sh_ pm list packages $PKG | grep -q "package:$PKG\$" && removed=FAILED || removed=yes
  fi
  # The value first, then the mode: a value written while adaptive
  # brightness is on could be taken as the owner's adjustment.
  sh_ settings put system screen_brightness "$BRIGHT0"
  sh_ settings put system screen_brightness_mode "$BMODE0"
  case "$BFLOAT0" in ''|null) ;; *) sh_ settings put system screen_brightness_float "$BFLOAT0" ;; esac
  sh_ settings put system screen_off_timeout "$TIMEOUT0"
  local t m b f
  t=$(setting screen_off_timeout); m=$(setting screen_brightness_mode)
  b=$(setting screen_brightness); f=$(setting screen_brightness_float)
  # With adaptive brightness (mode 1) the phone sets the value itself, so
  # only the mode is the owner's to compare (it moved 14 -> 15 in a run).
  local bok=no
  if [ "$m" = "$BMODE0" ] && { [ "$BMODE0" = 1 ] || [ "$b" = "$BRIGHT0" ]; }; then bok=yes; fi
  if [ "$t" = "$TIMEOUT0" ] && [ "$bok" = yes ] && [ "$removed" != FAILED ]; then
    rm -f "$OWNER_SETTINGS"
    step restored "timeout $t, brightness mode $m value $b float $f (owner's float $BFLOAT0); this build removed: $removed"
  else
    step restored "FAILED: timeout $t (owner $TIMEOUT0), brightness $m/$b (owner $BMODE0/$BRIGHT0), removed $removed"
    exit 1
  fi
}
trap cleanup EXIT
trap 'exit 130' INT TERM HUP

PHONE_IP=$(sh_ ip -4 addr show wlan0 | sed -n 's/.*inet \([0-9.]*\)\/.*/\1/p' | head -1)
[ -n "$PHONE_IP" ] || { step wifi "the phone has no Wi-Fi address"; exit 1; }
echo "$PHONE_IP" > "$OUT/phone_ip.txt"

# The phone's state, for the record, and what must hold.
gset() { sh_ settings get "$1" "$2" | tr -d '\r'; }
{
  for k in airplane_mode_on bluetooth_on ble_scan_always_enabled wifi_scan_always_enabled stay_on_while_plugged_in; do
    echo "$k $(gset global $k)"
  done
  for k in location_mode night_display_activated ui_night_mode; do echo "$k $(gset secure $k)"; done
  sh_ dumpsys battery | grep -E "level|temperature|AC powered|USB powered"
} > "$OUT/phone_state.txt" 2>&1
# The radio's own state: the bluetooth_on setting can read 2 while the
# radio is off (airplane mode on, 2026-12-25 on the Pixel 7).
BT=$(sh_ dumpsys bluetooth_manager | sed -n 's/^  State: *//p' | head -1 | tr -d '\r')
echo "bluetooth state $BT" >> "$OUT/phone_state.txt"
[ "$BT" = OFF ] \
  || { step phone "Bluetooth is '$BT': it shares the Wi-Fi power rail; turn it off first"; exit 1; }
STAY=$(gset global stay_on_while_plugged_in)
[ $(( ${STAY:-0} & 2 )) = 2 ] \
  || { step phone "Stay awake (while on USB) is off: the screen could go dark mid-run"; exit 1; }

# The two clocks: the phone's boot-time clock (rail timestamps) against
# this laptop's epoch ms, read in one round trip.
for _ in 1 2 3; do
  t1=$(ms); r=$(sh_ 'cat /proc/uptime; date +%s%3N' | tr -d '\r'); t2=$(ms)
  echo "laptop $t1 $t2 phone $(echo $r | tr '\n' ' ')" >> "$OUT/clock.txt"
done

# 1. The main server, answering only the phone and this laptop.
( cd "$ROOT" && PHONE_HOST=$HOST HOLD_APPROVAL=1 ALLOW_FROM=$PHONE_IP CHUNKS=1 \
    ORDER=$ORDER HOLD=$HOLD SETTLE=$SETTLE \
    exec dart run tool/device_tests/live_main_server.dart \
    $SERVER_PORT $PHONE_PORT $CONTROL_PORT ) > "$OUT/server.log" 2>&1 &
SERVER=$!
for _ in $(seq 1 300); do grep -q "	listening	" "$OUT/server.log" && break; sleep 1; done
grep -q "	listening	" "$OUT/server.log" || { step server "never listened: $(tail -2 "$OUT/server.log")"; exit 1; }
step server "listening, pid $SERVER; phone $PHONE_IP reaches it at $HOST:$PHONE_PORT"
sh_ "nc -z -w 5 $HOST $PHONE_PORT" > /dev/null 2>&1 \
  || { step wifi "phone cannot reach $HOST:$PHONE_PORT"; exit 1; }

# Call the owner: a buzz on the phone, a sound and a notice on this
# laptop. The prompt comes when the app asks, so nobody has to watch for it.
SOUND=/usr/share/sounds/freedesktop/stereo/message-new-instant.oga
call_owner() {
  sh_ cmd vibrator_manager synced -f oneshot 800 > /dev/null 2>&1
  notify-send -u critical "Scarab power run" "$1" 2> /dev/null
  [ -f "$SOUND" ] && timeout -s KILL 10 paplay "$SOUND" 2> /dev/null
  true
}

# 2. The phone: unlocked by its owner, then this build alone.
for i in $(seq 1 120); do
  f=$(sh_ dumpsys window 2>/dev/null | grep -m1 mCurrentFocus)
  case "$f" in *NotificationShade*|*Keyguard*|*null*|'') ;; *) break ;; esac
  [ "$i" = 1 ] && step phone "locked or dark: waiting for its owner to unlock it"
  [ $(( i % 6 )) = 1 ] && call_owner "Unlock the Pixel 7"
  sleep 5
done
case "$f" in *NotificationShade*|*Keyguard*|*null*|'') step phone "still locked after 10 min"; exit 1 ;; esac
INSTALLED=1
$A uninstall $PKG > /dev/null 2>&1
# Push, then install: a streamed install of this 530 MB APK failed on the
# Pixel 7 ("Failed to load asset path"); --no-streaming succeeded.
timeout -s KILL 300 adb -s "$S" install --no-streaming "$APK" > "$OUT/install.txt" 2>&1 \
  || { step install "failed: $(tail -1 "$OUT/install.txt")"; exit 1; }
UID_APP=$(sh_ cmd package list packages -U $PKG | sed -n "s/^package:$PKG uid:\([0-9]*\).*/\1/p" | tr -d '\r')
[ -n "$UID_APP" ] || { step install "no uid for $PKG"; exit 1; }
put() { sh_ settings put system "$1" "$2" && [ "$(setting "$1")" = "$2" ] \
  || { step phone "could not set $1 to $2"; exit 1; }; }
put screen_off_timeout 7200000
put screen_brightness_mode 0
put screen_brightness 128
step phone "installed (uid $UID_APP), screen on, brightness 128 manual"

# The trace, for the whole run and a margin (the join may take 30 min).
TRACE_MS=$(( (RUN_S + 2100) * 1000 ))
printf 'buffers { size_kb: 65536 fill_policy: DISCARD }\ndata_sources { config { name: "android.power" android_power_config { battery_poll_ms: 250 collect_power_rails: true } } }\nduration_ms: %s\n' \
  "$TRACE_MS" > "$OUT/rails.pbtxt"
sh_ rm -f $TRACE
# perfetto prints its pid only to a pipe, not to a file: captured and
# written on the phone (checked on the Pixel 7 2026-12-25).
$A shell "p=\$(perfetto --background --txt -c - -o $TRACE); echo \"\$p\" > $TPID" < "$OUT/rails.pbtxt" 2> "$OUT/perfetto.log"
PERFETTO=$(sh_ cat $TPID | tr -d '\r' | tail -1)
TRACE_STARTED=1
case "$PERFETTO" in ''|*[!0-9]*) step trace "perfetto did not start: $PERFETTO $(tail -1 "$OUT/perfetto.log")"; exit 1 ;; esac
step trace "rails traced every 250 ms (perfetto pid $PERFETTO, $((TRACE_MS / 1000)) s at most)"

sh_ am start -n $PKG/.MainActivity > /dev/null || { step app "am start failed"; exit 1; }
step app "started: it sets up and joins; the owner types the phone's screen lock"

# 3. The timeline, once the app has joined (the owner may take 30 min).
# While the screen-lock prompt shows, call the owner every 30 s.
TL=; PROMPTS=0; LAST_CALL=0
for _ in $(seq 1 1800); do
  TL=$(curl -s -m 5 "http://127.0.0.1:$CONTROL_PORT/timeline")
  [ -n "$TL" ] && break
  grep -q '	report	{"phase":"error"' "$OUT/server.log" && break
  if sh_ dumpsys window 2>/dev/null | grep -m1 mCurrentFocus | grep -q BiometricPrompt; then
    [ "$PROMPTS" = 0 ] && step app "screen-lock prompt is up: calling the owner"
    PROMPTS=1
    now=$(date +%s)
    [ $(( now - LAST_CALL )) -ge 30 ] && { call_owner "Type the Pixel 7 screen lock"; LAST_CALL=$now; }
  fi
  sleep 1
done
if [ -z "$TL" ]; then
  step join "no timeline: $(grep -m1 '	report	' "$OUT/server.log" || echo 'not joined in 30 minutes')"; exit 1
fi
echo "$TL" > "$OUT/timeline.json"
step join "joined; timeline $ORDER, $HOLD min each, $SETTLE s settle, about $((RUN_S / 60)) min"
python3 -I -c 'import json,sys
for p in json.load(open(sys.argv[1])): print(p["phase"], p["begin"], p["start"], p["end"], p["next"])' \
  "$OUT/timeline.json" > "$OUT/timeline.txt"

# Stops the run at once when the app or the main server has failed.
alive() {
  kill -0 "$SERVER" 2>/dev/null || { step server "died: $(tail -2 "$OUT/server.log")"; exit 1; }
  if grep -q '	report	{"phase":"error"' "$OUT/server.log"; then
    step app "failed: $(grep -m1 '	report	{"phase":"error"' "$OUT/server.log")"; exit 1
  fi
}
# One reading: true only when every part of it came back.
reading() {
  sh_ dumpsys netstats --poll > /dev/null || return 1
  sh_ dumpsys netstats detail > "$OUT/$1.netstats.txt" 2> "$OUT/$1.netstats.err" || return 1
  grep -q '^UID stats:' "$OUT/$1.netstats.txt" || return 1
  sh_ dumpsys battery > "$OUT/$1.battery.txt" 2>&1 || return 1
  grep -q 'level:' "$OUT/$1.battery.txt" || return 1
  { sh_ dumpsys wifi | grep -m2 -E "^mWifiInfo|RSSI:"; sh_ dumpsys thermalservice | grep -m1 "Thermal Status"; } \
    > "$OUT/$1.radio.txt" 2>&1
  grep -q 'RSSI' "$OUT/$1.radio.txt"
}
snap() {
  alive
  # The link may be down for a moment as the phone is moved: wait for it
  # (2 min at most) and take the whole reading once more. The checks fail
  # the phase if the link went inside it; a drop between phases costs
  # nothing measured.
  if ! reading "$1"; then
    step usb "reading $1 failed: waiting for the link"
    timeout -s KILL 120 adb -s "$S" wait-for-device && reading "$1" \
      || { step snap "FAILED reading $1"; exit 1; }
    step usb "reading $1 taken again"
  fi
  # The rail trace must still run: in run 3 of 2026-12-26 it stopped 59 min
  # into its 104 (5.9 MB of its 64 MB buffer), and the run went on 11 min
  # measuring nothing. Stop at the first reading that finds it gone.
  [ "$(sh_ "kill -0 $PERFETTO 2>/dev/null && echo alive || echo gone" | tr -d '\r')" = alive ] \
    || { step trace "FAILED: perfetto (pid $PERFETTO) stopped before $1"; exit 1; }
  step snap "$1"
}

# 4. Each phase: counts at its start and end; the app stopped for closed.
exec 3< "$OUT/timeline.txt"
while read -r -u 3 phase begin start end next; do
  if [[ "$phase" =~ ^closed[0-9]*$ ]]; then
    sleep_until $((begin + 5000)); alive
    timeout -s KILL 120 adb -s "$S" wait-for-device
    sh_ am force-stop $PKG || { step app "force-stop failed for $phase"; exit 1; }
    sh_ pidof $PKG > /dev/null && { step app "still running after force-stop"; exit 1; }
    step app "stopped for $phase"
  fi
  # The start reading just before start, so its own work is outside the
  # window; the end reading just after end.
  sleep_until $((start - 10000)); snap "$phase-start"
  sleep_until "$end"; snap "$phase-end"
  if [[ "$phase" =~ ^closed[0-9]*$ ]]; then
    sleep_until "$next"
    timeout -s KILL 120 adb -s "$S" wait-for-device
    sh_ am start -n $PKG/.MainActivity > /dev/null || { step app "am start failed after $phase"; exit 1; }
    step app "started again after $phase"
  fi
done
exec 3<&-
LAST=$(tail -1 "$OUT/timeline.txt" | cut -d' ' -f5)
sleep_until $((LAST + 5000)); alive

# 5. The trace: stopped (it has all it needs), pulled, decoded.
sh_ kill "$PERFETTO"
gone "$PERFETTO"
PERFETTO=
sh_ rm -f $TPID
timeout -s KILL 300 adb -s "$S" pull $TRACE "$OUT/rails.pftrace.part" > /dev/null 2>&1 \
  && mv "$OUT/rails.pftrace.part" "$OUT/rails.pftrace" || { step trace "pull failed"; exit 1; }
python3 -I "$HERE/rails.py" "$OUT/rails.pftrace" --series > "$OUT/rails.tsv" 2> "$OUT/rails.err" \
  || { step trace "decode failed: $(tail -1 "$OUT/rails.err")"; exit 1; }
step trace "$(wc -l < "$OUT/rails.tsv") rail readings"

# 6. Checks.
usb_log || { step usb "FAILED: $(tail -1 "$OUT/usb_events.err")"; exit 1; }
step usb "$(grep -c 'USB disconnect' "$OUT/usb_events.tsv") disconnects in the run"
python3 -I "$HERE/hold_power_checks.py" "$OUT" "$UID_APP" > "$OUT/checks.tsv"
CHECKS=$?
step checks "$(grep -c '	pass	' "$OUT/checks.tsv") pass, $(grep -c '	FAIL	' "$OUT/checks.tsv") fail"
python3 -I "$HERE/hold_power_events.py" "$OUT" > "$OUT/events.tsv" 2> "$OUT/events.err" \
  || step events "FAILED: $(tail -1 "$OUT/events.err")"
[ "$CHECKS" = 0 ] || exit 1
exit 0
