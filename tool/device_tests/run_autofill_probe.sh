#!/bin/bash
# SERIAL=emulator-5588 run_autofill_probe.sh OUTDIR
#
# What Scarab hands the phone's autofill service (hipaa-program
# REQUEST-scarab item 18). Builds and installs the autofill probe
# (autofill_probe/: a test service that fills nothing, asks to save every
# text view, and logs what it is handed), makes it the phone's autofill
# service, opens a fresh Scarab, types a name in the first screen's box,
# goes on, leaves Scarab with Back, and taps Save if Android offers it.
# Puts the phone's own autofill service back and removes the probe.
#
# Writes OUTDIR/steps.tsv and OUTDIR/probe.tsv (the probe's lines).
# Exit 0: the probe was handed no text box and no value, and Android made
# no Save offer. Exit 1 otherwise (steps.tsv says which). The number of
# fill requests is reported too: none when every box on the screen turns
# autofill off itself, one with no box in it when only the view does.
# Emulators only: Scarab's data is cleared.
set -u
OUT=$1; S=${SERIAL:-emulator-5588}
case "$S" in emulator-*) ;; *) echo "emulators only, not $S"; exit 2 ;; esac
mkdir -p "$OUT/ui"
HERE=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$HERE/../.." && pwd)
PKG=dev.fhirfli.scarab
A="adb -s $S"
WORDS=Achieng
STEPS=$OUT/steps.tsv; : > "$STEPS"
step() { printf '%s\t%s\t%s\n' "$(date +%T)" "$1" "$2" >> "$STEPS"; echo "$1 $2"; }

"$HERE/autofill_probe/build.sh" "$OUT/probe" > "$OUT/probe_build.log" 2>&1 \
  || { step build "probe failed"; exit 2; }
( cd "$ROOT" && exec flutter build apk --debug \
    --dart-define=SCARAB_EMULATOR_KEYSTORE=true ) > "$OUT/build.log" 2>&1
rc=$?; step build "rc=$rc"; [ $rc -ne 0 ] && exit 2
WAS=$($A shell settings get secure autofill_service | tr -d '\r')
step service "was $WAS"
restore() {
  $A shell settings put secure autofill_service "$WAS"
  $A uninstall dev.fhirfli.autofillprobe > /dev/null 2>&1
}
trap restore EXIT
$A install -r "$OUT/probe/autofill_probe.apk" > "$OUT/install.log" 2>&1
$A shell settings put secure autofill_service dev.fhirfli.autofillprobe/.ProbeService
$A uninstall $PKG > /dev/null 2>&1
$A install -r "$ROOT/build/app/outputs/flutter-apk/app-debug.apk" >> "$OUT/install.log" 2>&1
rc=$?; step install "rc=$rc"; [ $rc -ne 0 ] && exit 2
. "$HERE/unlock_phone.sh"
unlock_phone "$A" "$OUT" || { step unlock "lock screen still up"; exit 2; }

# The centre of the first node whose text or label (or, for a text box,
# hint) is $1, in every window on screen.
at() {
  $A shell uiautomator dump --windows /sdcard/af_ui.xml > /dev/null 2>&1
  $A pull /sdcard/af_ui.xml "$OUT/ui/$2.xml" > /dev/null 2>&1
  python3 -I - "$OUT/ui/$2.xml" "$1" <<'PY'
import re, sys
xml = open(sys.argv[1], encoding='utf-8').read()
for node in re.findall(r'<node [^>]*>', xml):
    got = [m.group(1) for k in ('content-desc', ' text', 'hint')
           for m in [re.search(k + r'="([^"]*)"', node)] if m]
    if sys.argv[2] not in got:
        continue
    x1, y1, x2, y2 = map(int, re.search(
        r'bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"', node).groups())
    print((x1 + x2) // 2, (y1 + y2) // 2, flush=True)
    break
PY
}
$A logcat -c
$A shell am start -n $PKG/.MainActivity > "$OUT/start.log" 2>&1
box=
for _ in $(seq 1 30); do box=$(at "Your name" first); [ -n "$box" ] && break; sleep 2; done
[ -z "$box" ] && { step open "no name box"; exit 2; }
$A shell input tap $box; sleep 1
$A shell input text "$WORDS"; sleep 2
next=$(at "Next" typed); [ -n "$next" ] && $A shell input tap $next; sleep 4
$A shell input keyevent KEYCODE_BACK; sleep 3
save=$(at "Save" left)
if [ -n "$save" ]; then
  step offer "Android offered to save"
  $A shell input tap $save; sleep 4
else
  step offer "no Save offer"
fi
$A logcat -d -s AUTOFILL_PROBE > "$OUT/logcat.txt" 2>&1
sed -n 's/^.*AUTOFILL_PROBE: \t//p' "$OUT/logcat.txt" > "$OUT/probe.tsv"
fills=$(grep -c "^fill	request" "$OUT/probe.tsv")
saves=$(grep -c "^save	request" "$OUT/probe.tsv")
given=$(grep -c "^save	.*value=\[$WORDS\]" "$OUT/probe.tsv")
boxes=$(grep -c " type=1 " "$OUT/probe.tsv")
step probe "fill requests=$fills save requests=$saves text boxes handed=$boxes views handed with the typed words=$given"
if [ "$boxes" = 0 ] && [ "$saves" = 0 ] && [ "$given" = 0 ] && [ -z "$save" ]; then
  step result "no box and no value handed to the autofill service"; exit 0
fi
step result "handed to the autofill service"; exit 1
