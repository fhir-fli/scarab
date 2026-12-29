#!/bin/bash
# SERIAL=emulator-5588 run_keyboard_clipboard.sh OUTDIR
#
# The keyboard's own Copy, Cut and Paste go through Scarab's clipboard
# (ScarabFlutterView.kt). Runs integration_test/keyboard_clipboard_test.dart
# on an emulator whose keyboard is Gboard, and taps the buttons the test
# names (CLIP_TEST <tab> tap <tab> x y <tab> buttons): the field at x y,
# then the buttons in Gboard's "Text editing" panel, found by their labels
# on screen. When the test says leave, sends the app from the front and
# back, counting Scarab's drawing surface before, while away and after
# (steps.tsv "surface"; none after is a failure); when it says memory,
# tells Scarab the phone is low on memory; when it says back, presses the
# phone's Back button. Emulators only: the install wipes Scarab.
#
# Writes OUTDIR/steps.tsv, OUTDIR/test_lines.tsv (CLIP_TEST lines),
# OUTDIR/logcat.txt, OUTDIR/instrument.txt and OUTDIR/ui/ (each screen
# read). Exit 0 only when the Dart test reported every test passed.
set -u
OUT=$1; S=${SERIAL:-emulator-5588}
case "$S" in emulator-*) ;; *) echo "emulators only, not $S"; exit 2 ;; esac
mkdir -p "$OUT/ui"
HERE=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$HERE/../.." && pwd)
PKG=dev.fhirfli.scarab
A="adb -s $S"
TEST=integration_test/keyboard_clipboard_test.dart
STEPS=$OUT/steps.tsv; : > "$STEPS"
step() { printf '%s\t%s\t%s\n' "$(date +%T)" "$1" "$2" >> "$STEPS"; echo "$1 $2"; }

ime=$($A shell settings get secure default_input_method | tr -d '\r')
case "$ime" in com.google.android.inputmethod.latin/*) ;; *) step keyboard "not Gboard: $ime"; exit 2 ;; esac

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
# Past the lock screen (the lock stays set), and the on-screen keyboard
# shown though the emulator has keys.
. "$HERE/unlock_phone.sh"
unlock_phone "$A" "$OUT" || { step unlock "lock screen still up"; exit 1; }
$A shell settings put secure show_ime_with_hard_keyboard 1

$A logcat -c
$A logcat -v time > "$OUT/logcat.txt" 2>&1 &
CAT=$!
$A shell am instrument -w -r -e class $PKG.MainActivityTest \
  $PKG.test/androidx.test.runner.AndroidJUnitRunner > "$OUT/instrument.txt" 2>&1 &
RUN=$!
trap 'kill $CAT $RUN 2>/dev/null' EXIT

N=0
# Taps the thing on screen whose label or text is exactly $1; 1 if absent.
tap() {
  N=$((N + 1))
  local f; f=$OUT/ui/$(printf '%03d' $N).xml
  $A shell uiautomator dump --windows /sdcard/kb_ui.xml > /dev/null 2>&1
  $A pull /sdcard/kb_ui.xml "$f" > /dev/null 2>&1
  local at
  at=$(python3 -I - "$f" "$1" <<'PY'
import re, sys
xml = open(sys.argv[1], encoding='utf-8').read()
for node in re.findall(r'<node [^>]*>', xml):
    label = re.search(r'content-desc="([^"]*)"', node)
    text = re.search(r' text="([^"]*)"', node)
    if sys.argv[2] not in ((label and label.group(1)), (text and text.group(1))):
        continue
    x1, y1, x2, y2 = map(int, re.search(
        r'bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"', node).groups())
    print((x1 + x2) // 2, (y1 + y2) // 2, flush=True)
    break
PY
  )
  [ -z "$at" ] && return 1
  $A shell input tap $at
  sleep 1.5
}
# Taps a button of Gboard's "Text editing" panel, opening the panel first
# when it is not up.
panel() {
  # Up to three tries: on a slow emulator a tap on the menu can land while
  # the keyboard is still settling (Android 11, 2026-12-28).
  for _ in 1 2 3; do
    tap "$1" && return 0
    # The menu's name differs by Gboard version (12.4 and 9.4: "More
    # features"); 9.4 covers it with a first-use tip.
    tap "Open features menu" || tap "More features"
    tap "GOT IT"
    tap "Text editing"
  done
  tap "$1"
}
# How many drawing surfaces Scarab has (Flutter draws on a SurfaceView;
# Android 11 lists it as "SurfaceView - package/...", Android 16 as
# "SurfaceView[package/...]").
surfaces() {
  $A shell dumpsys SurfaceFlinger --list 2> /dev/null | grep -c "SurfaceView.*$PKG/"
}
said() { grep -q "I/flutter.*CLIP_TEST	$1" "$OUT/logcat.txt"; }
done_taps=0; left=0; backed=0; low=0; front=1; drawing=1
for _ in $(seq 1 960); do
  kill -0 $RUN 2>/dev/null || break
  line=$(sed -n 's/^.*I\/flutter *( *[0-9]*): CLIP_TEST\ttap\t//p' "$OUT/logcat.txt" | sed -n "$((done_taps + 1))p")
  if [ -n "$line" ]; then
    done_taps=$((done_taps + 1))
    field=${line%%	*}; buttons=${line#*	}
    $A shell input tap $field; sleep 2
    IFS=, read -ra each <<< "$buttons"
    for b in "${each[@]}"; do
      panel "$b"; rc=$?; step "tap" "$field: $b rc=$rc"
      # A button not found after three tries is not offered on this field
      # (Gboard 12.4 and 9.4 show no panel on a password field), and the
      # field's other buttons are in the same panel. Looking for each of
      # them took about 100 s on Android 13, past the test's wait, so the
      # low-memory step came after the test had ended (HIPAA session,
      # 2026-12-28: 4 runs of 4 failed).
      [ $rc -ne 0 ] && { step "tap" "$field: no more buttons looked for"; break; }
    done
  fi
  if [ $left = 0 ] && said leave; then
    left=1
    front=$(surfaces); step surface "in front: $front"
    $A shell input keyevent KEYCODE_HOME; sleep 4
    step surface "away: $(surfaces)"
    $A shell am start -a android.intent.action.MAIN \
      -c android.intent.category.LAUNCHER -n $PKG/.MainActivity > "$OUT/return.log" 2>&1
    sleep 4
    drawing=$(surfaces); step surface "returned: $drawing"
  fi
  if [ $low = 0 ] && said memory; then
    low=1
    $A shell am send-trim-memory $PKG RUNNING_LOW > "$OUT/trim.log" 2>&1
    step memory "low sent rc=$?"
  fi
  if [ $backed -lt 3 ] && said back && ! said back_closed; then
    backed=$((backed + 1))
    $A shell input keyevent KEYCODE_BACK; step back "pressed"; sleep 3
  fi
  sleep 0.5
done
wait $RUN
sleep 1
sed -n 's/^.*I\/flutter *( *[0-9]*): \(CLIP_TEST\)\t/\1\t/p' "$OUT/logcat.txt" > "$OUT/test_lines.tsv"
if [ "$front" = 0 ]; then step test "fail: could not count the drawing surface"; exit 1; fi
if [ "$drawing" = 0 ]; then step test "fail: nothing drawn after the return"; exit 1; fi
if grep -q "I/flutter.*All tests passed!" "$OUT/logcat.txt"; then
  step test pass; exit 0
fi
step test fail; exit 1
