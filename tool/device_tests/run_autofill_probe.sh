#!/bin/bash
# SERIAL=emulator-5588 run_autofill_probe.sh OUTDIR [app|view]
#
# What Scarab hands the phone's autofill service (hipaa-program
# REQUEST-scarab item 18). Builds and installs the autofill probe
# (autofill_probe/: a test service that fills nothing, asks to save every
# text view, and logs what it is handed) and makes it the phone's autofill
# service. First the known positive: it opens autofill_probe/positive (one
# ordinary Android text box) and stops unless the probe logs that box.
# Then it opens a fresh Scarab, types a name in the first screen's box,
# goes on, leaves Scarab with Back, and taps Save if Android offers it.
# Puts the phone's own autofill service back and removes the probe.
#
# app (the default): the real app. Its first box turns autofill off
#   itself, so this shows a box that does is not offered.
# view: Scarab's Android window around autofill_view_main.dart, one box
#   that does not turn autofill off itself (as the search bar and the note
#   editor's link and colour boxes do not). This shows what
#   ScarabFlutterView alone lets through: one fill request with no box in
#   it, and nothing else.
#
# Writes OUTDIR/steps.tsv and OUTDIR/probe.tsv (the probe's lines).
# Exit 0: the probe was handed no text box and no value of Scarab's, and
# Android made no Save offer. Exit 1: it was (steps.tsv says which).
# Exit 2: the run could not tell (called wrongly, a build or install
# failed, the probe did not log the known positive or the phone's log no
# longer holds it, the name never reached the box, Scarab was not left).
# Emulators only: Scarab's data is cleared, and the build is left
# installed.
set -u
S=${SERIAL:-emulator-5588}
case "$S" in emulator-*) ;; *) echo "emulators only, not $S"; exit 2 ;; esac
[ $# -ge 1 ] || { echo "usage: run_autofill_probe.sh OUTDIR [app|view]"; exit 2; }
MODE=${2:-app}
case "$MODE" in
  app) TARGET=lib/main.dart ;;
  view) TARGET=tool/device_tests/autofill_view_main.dart ;;
  *) echo "app or view, not $MODE"; exit 2 ;;
esac
mkdir -p "$1/ui" || exit 2
OUT=$(cd "$1" && pwd)
HERE=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$HERE/../.." && pwd)
PKG=dev.fhirfli.scarab
PROBE=dev.fhirfli.autofillprobe
POSITIVE=dev.fhirfli.autofillpositive
A="adb -s $S"
WORDS=Achieng
STEPS=$OUT/steps.tsv; : > "$STEPS"
step() { printf '%s\t%s\t%s\n' "$(date +%T)" "$1" "$2" >> "$STEPS"; echo "$1 $2"; }

"$HERE/autofill_probe/build.sh" "$OUT/probe" > "$OUT/probe_build.log" 2>&1 \
  || { step build "probe failed"; exit 2; }
( cd "$ROOT" && exec flutter build apk --debug -t "$TARGET" \
    --dart-define=SCARAB_EMULATOR_KEYSTORE=true ) > "$OUT/build.log" 2>&1
rc=$?; step build "$MODE rc=$rc"; [ $rc -ne 0 ] && exit 2
WAS=$($A shell settings get secure autofill_service | tr -d '\r')
[ -z "$WAS" ] && { step service "could not read the phone's setting"; exit 2; }
step service "was $WAS"
restore() {
  if [ "$WAS" = null ]; then
    $A shell settings delete secure autofill_service > /dev/null 2>&1
  else
    $A shell settings put secure autofill_service "$WAS"
  fi
  $A uninstall $PROBE > /dev/null 2>&1
  $A uninstall $POSITIVE > /dev/null 2>&1
  $A shell rm -f /sdcard/af_ui.xml > /dev/null 2>&1
  # Written to the phone's disk now: an emulator stopped with "emu kill"
  # straight after came back with the probe still set as its service
  # (measured 2026-12-29).
  $A shell sync
}
trap restore EXIT
: > "$OUT/install.log"
for apk in "$OUT/probe/autofill_probe.apk" "$OUT/probe/autofill_positive.apk"; do
  $A install -r "$apk" >> "$OUT/install.log" 2>&1 \
    || { step install "failed: $apk"; exit 2; }
done
$A shell settings put secure autofill_service $PROBE/.ProbeService
NOW=$($A shell settings get secure autofill_service | tr -d '\r')
[ "$NOW" = "$PROBE/.ProbeService" ] \
  || { step service "the probe is not the autofill service: $NOW"; exit 2; }
$A uninstall $PKG > /dev/null 2>&1
$A install -r "$ROOT/build/app/outputs/flutter-apk/app-debug.apk" >> "$OUT/install.log" 2>&1
rc=$?; step install "rc=$rc"; [ $rc -ne 0 ] && exit 2
. "$HERE/unlock_phone.sh"
unlock_phone "$A" "$OUT" || { step unlock "lock screen still up"; exit 2; }

# The probe's lines so far, into $1.
probe_lines() {
  $A logcat -d -s AUTOFILL_PROBE > "$OUT/logcat.txt" 2>&1 || return 1
  sed -n 's/^.*AUTOFILL_PROBE: \t//p' "$OUT/logcat.txt" > "$1"
}
# The centre of the first node whose text or label (or, for a text box,
# hint) is $1, in every window on screen; the dump is kept as $2. With $3,
# only a node of that app: the keyboard has a "Next" key of its own, and
# shows what was typed in its suggestions.
at() {
  $A shell uiautomator dump --windows /sdcard/af_ui.xml > /dev/null 2>&1
  $A pull /sdcard/af_ui.xml "$OUT/ui/$2.xml" > /dev/null 2>&1
  python3 -I - "$OUT/ui/$2.xml" "$1" "${3:-}" <<'PY'
import re, sys
xml = open(sys.argv[1], encoding='utf-8').read()
for node in re.findall(r'<node [^>]*>', xml):
    if sys.argv[3] and f'package="{sys.argv[3]}"' not in node:
        continue
    got = [m.group(1) for k in ('content-desc', ' text', 'hint')
           for m in [re.search(k + r'="([^"]*)"', node)] if m]
    if sys.argv[2] not in got:
        continue
    x1, y1, x2, y2 = map(int, re.search(
        r'bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"', node).groups())
    print((x1 + x2) // 2, (y1 + y2) // 2, flush=True)
    break
else:
    # The screen dump on Android 13 and 11 carries no hint attribute at
    # all (0 in the dump; 56 on Android 16; HIPAA session 2026-12-29, 8 of
    # 8 runs ended "no name box"), so the name box cannot be found by its
    # hint there. Then, for the name box only, take the app's one empty
    # text box; with two or none, nothing is taken and the run stops.
    boxes = [n for n in re.findall(r'<node [^>]*>', xml)
             if sys.argv[3] and f'package="{sys.argv[3]}"' in n
             and 'class="android.widget.EditText"' in n and ' text=""' in n]
    if sys.argv[2] == 'Your name' and ' hint=' not in xml and len(boxes) == 1:
        x1, y1, x2, y2 = map(int, re.search(
            r'bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"', boxes[0]).groups())
        print((x1 + x2) // 2, (y1 + y2) // 2, flush=True)
PY
}
$A logcat -c

# The known positive: the probe must log an ordinary text box.
$A shell am start -n $POSITIVE/.PositiveActivity > "$OUT/start_positive.log" 2>&1
seen=0
for _ in $(seq 1 15); do
  sleep 2
  probe_lines "$OUT/positive.tsv" || { step positive "could not read the phone's log"; exit 2; }
  seen=$(grep -c "^fill	$POSITIVE	.* type=1 " "$OUT/positive.tsv")
  [ "$seen" -gt 0 ] && break
done
# Left with Back. Force-stopping it and starting Scarab at once brought
# the emulator's system process down even with its window marked secure
# (1 run, 2026-12-28; see PositiveActivity for the crash).
$A shell input keyevent KEYCODE_BACK; sleep 2
if [ "${seen:-0}" -lt 1 ]; then
  step positive "the probe did not log the known text box: this run says nothing"
  exit 2
fi
step positive "the probe logged the known text box"

$A shell am start -n $PKG/.MainActivity > "$OUT/start.log" 2>&1
box=
for _ in $(seq 1 30); do box=$(at "Your name" first $PKG); [ -n "$box" ] && break; sleep 2; done
[ -z "$box" ] && { step open "no name box"; exit 2; }
$A shell input tap $box; sleep 1
$A shell input text "$WORDS"; sleep 2
next=$(at "Next" typed $PKG)
# The name as the text of a box of Scarab's, not anywhere on screen.
grep -o '<node [^>]*>' "$OUT/ui/typed.xml" > "$OUT/ui/typed_nodes.txt"
grep "package=\"$PKG\"" "$OUT/ui/typed_nodes.txt" \
  | grep 'class="android.widget.EditText"' | grep -q " text=\"$WORDS\"" \
  || { step typed "the name did not reach Scarab's box"; exit 2; }
[ -z "$next" ] && { step typed "no Next button"; exit 2; }
$A shell input tap $next; sleep 4
left=no
for _ in 1 2 3; do
  $A shell input keyevent KEYCODE_BACK; sleep 3
  $A shell dumpsys activity activities > "$OUT/activities.txt" 2>&1
  grep -E "(mResumedActivity|topResumedActivity|ResumedActivity)[:=]" \
    "$OUT/activities.txt" > "$OUT/resumed.txt"
  [ -s "$OUT/resumed.txt" ] \
    || { step left "could not read which app is in front"; exit 2; }
  grep -q "$PKG/" "$OUT/resumed.txt" || { left=yes; break; }
done
[ "$left" = yes ] || { step left "Scarab is still in front after Back three times"; exit 2; }
save=$(at "Save" left)
if [ -n "$save" ]; then
  step offer "Android offered to save"
  $A shell input tap $save; sleep 4
else
  step offer "no Save offer"
fi
probe_lines "$OUT/all.tsv" || { step probe "could not read the phone's log"; exit 2; }
# The known positive's line must still be in the phone's log: if the log
# has turned over since, Scarab's lines may have gone with it.
grep -q "^fill	$POSITIVE	.* type=1 " "$OUT/all.tsv" \
  || { step probe "the phone's log no longer holds the known positive"; exit 2; }
grep "	$PKG	" "$OUT/all.tsv" > "$OUT/probe.tsv"
fills=$(grep -c "^fill	.*depth=0 " "$OUT/probe.tsv")
saves=$(grep -c "^save	.*depth=0 " "$OUT/probe.tsv")
boxes=$(grep -c " type=1 " "$OUT/probe.tsv")
given=$(grep -c "^save	.*value=\[$WORDS\]" "$OUT/probe.tsv")
step probe "fill requests=$fills save requests=$saves text boxes handed=$boxes views handed with the typed words=$given"
if [ "$boxes" = 0 ] && [ "$saves" = 0 ] && [ "$given" = 0 ] && [ -z "$save" ]; then
  step result "no box and no value handed to the autofill service"; exit 0
fi
step result "handed to the autofill service"; exit 1
