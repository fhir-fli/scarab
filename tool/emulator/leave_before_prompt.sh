#!/bin/bash
# leave_before_prompt.sh PIN NEWPIN OUTDIR
#
# Leaves the app in the moment between "Verify it's you" and the phone's
# screen-lock prompt, then checks the person can sign in again. Run on an
# APK built with a delay planted just before the prompt (_confirmBothChecked,
# before _askingPhone++), or the moment is too short to hit by hand. Starts
# signed in on the patient list, as the person whose initial is A.
# Writes OUTDIR/leave.tsv: step, result.
set -u
PIN=$1; NEW=$2; OUT=$3; mkdir -p "$OUT"
export SCARAB_UI_DIR=$OUT/ui
H=$(cd "$(dirname "$0")" && pwd); U=$H/ui.sh
A="${ADB:-adb} -s ${SERIAL:-emulator-5554}"
TSV=$OUT/leave.tsv; : > "$TSV"
row() { echo -e "$1\t$2" | tee -a "$TSV"; }
for t in A Settings "People on this phone" "Ana (you)" "Change my PIN or password"; do
  $U tap "$t" >/dev/null || { row "tap $t" missing; exit 1; }; sleep 4
done
$H/pin.sh "$NEW" >/dev/null; sleep 3; $H/pin.sh "$NEW" >/dev/null; sleep 4
$U dump v | grep -q "Verify it's you" || { row verify-screen missing; exit 1; }
for d in $(echo "$PIN" | grep -o .); do $U tap "$d" >/dev/null; done
$U dump pre >/dev/null
ok=$(grep -o 'content-desc="OK"[^>]*' "$SCARAB_UI_DIR/pre.xml" | grep -o 'bounds="[^"]*"' \
  | grep -oE '[0-9]+' | paste -sd' ' | awk '{print int(($1+$3)/2), int(($2+$4)/2)}')
$A logcat -c
$A shell "input tap $ok; input keyevent 3"
sleep 30
$A logcat -d > "$OUT/logcat.txt"
if grep -q "Called after onSaveInstanceState" "$OUT/logcat.txt"; then row prompt-after-leaving library-refused; else row prompt-after-leaving not-refused; fi
$A shell monkey -p dev.fhirfli.scarab -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1; sleep 8
$U dump back | grep -q "Who are you?" && row locked yes || row locked no
$U tap Ana >/dev/null; sleep 4; $H/pin.sh "$PIN" >/dev/null; sleep 10
$U dump after | grep -q "New patient" && row sign-in-old-pin yes || row sign-in-old-pin no
