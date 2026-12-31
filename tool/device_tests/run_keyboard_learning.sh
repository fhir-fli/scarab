#!/bin/bash
# SERIAL=emulator-5588 run_keyboard_learning.sh OUTDIR [app|view]
#
# Whether a text box of Scarab's asks the keyboard not to learn from what
# is typed in it (hipaa-program REQUEST-scarab item 19): Android's
# EditorInfo.IME_FLAG_NO_PERSONALIZED_LEARNING, set for every box by
# ScarabFlutterView.onCreateInputConnection. Builds and installs Scarab,
# opens it, taps its first text box, and reads the box's options back from
# the phone itself (`dumpsys input_method`): once as Android holds them
# for the box in focus (the input method service's record on Android 16,
# the app's own input method manager's on 13 and 11), once as the keyboard
# was given them (its InputMethodService's record).
#
# app (the default): the real app; its first box, "Your name".
# view: Scarab's Android window around autofill_view_main.dart, one plain
#   Flutter text box that sets nothing itself. This shows the flag comes
#   from ScarabFlutterView and not from the box.
#
# Writes OUTDIR/steps.tsv and OUTDIR/ime.txt (the phone's dump).
# Exit 0: the focused box is Scarab's and its options carry the flag, in
# the service's record and in the keyboard's. Exit 1: the box is Scarab's
# and the flag is missing from either. Exit 2: the run could not tell
# (called wrongly, a build or install failed, no box was found, the dump
# names no focused box of Scarab's (a record with input type 0 is a window
# with no box in focus), or the keyboard's own record of the box could not
# be found).
# Seen to exit 1 before the flag was set (2026-12-30, Android 16 emulator,
# Gboard: imeOptions=0x2000006). Its reader was also run on dumps taken on
# Android 13 and 11 with and without the flag (HIPAA session, 2026-12-30).
#
# What this does not show: that a keyboard obeys. Android's own text for
# the flag (EditorInfo.java, SDK sources android-36): "the flag is not a
# guarantee, and some IMEs may not respect it".
# Emulators only: Scarab's data is cleared, and the build is left
# installed.
set -u
S=${SERIAL:-emulator-5588}
case "$S" in emulator-*) ;; *) echo "emulators only, not $S"; exit 2 ;; esac
[ $# -ge 1 ] || { echo "usage: run_keyboard_learning.sh OUTDIR [app|view]"; exit 2; }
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
A="adb -s $S"
STEPS=$OUT/steps.tsv; : > "$STEPS"
step() { printf '%s\t%s\t%s\n' "$(date +%T)" "$1" "$2" >> "$STEPS"; echo "$1 $2"; }

( cd "$ROOT" && exec flutter build apk --debug -t "$TARGET" \
    --dart-define=SCARAB_EMULATOR_KEYSTORE=true ) > "$OUT/build.log" 2>&1
rc=$?; step build "$MODE rc=$rc"; [ $rc -ne 0 ] && exit 2
$A uninstall $PKG > /dev/null 2>&1
$A install -r "$ROOT/build/app/outputs/flutter-apk/app-debug.apk" > "$OUT/install.log" 2>&1
rc=$?; step install "rc=$rc"; [ $rc -ne 0 ] && exit 2
trap '$A shell rm -f /sdcard/kl_ui.xml > /dev/null 2>&1' EXIT
. "$HERE/unlock_phone.sh"
unlock_phone "$A" "$OUT" || { step unlock "lock screen still up"; exit 2; }
step keyboard "$($A shell settings get secure default_input_method | tr -d '\r')"

# The centre of Scarab's text box whose hint or label is "Your name"; the
# dump is kept as OUTDIR/ui/$1.xml. Where the dump carries no hint
# attribute at all (Android 13 and 11), Scarab's one empty text box.
box_at() {
  $A shell uiautomator dump --windows /sdcard/kl_ui.xml > /dev/null 2>&1
  $A pull /sdcard/kl_ui.xml "$OUT/ui/$1.xml" > /dev/null 2>&1
  python3 -I - "$OUT/ui/$1.xml" "$PKG" <<'PY'
import re, sys
xml = open(sys.argv[1], encoding='utf-8').read()
mine = [n for n in re.findall(r'<node [^>]*>', xml)
        if f'package="{sys.argv[2]}"' in n]
named = [n for n in mine
         if any(m and m.group(1) == 'Your name'
                for k in ('content-desc', ' text', 'hint')
                for m in [re.search(k + r'="([^"]*)"', n)])]
empty = [n for n in mine
         if 'class="android.widget.EditText"' in n and ' text=""' in n]
take = named[:1] or (empty if ' hint=' not in xml and len(empty) == 1 else [])
for n in take:
    x1, y1, x2, y2 = map(int, re.search(
        r'bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"', n).groups())
    print((x1 + x2) // 2, (y1 + y2) // 2, flush=True)
PY
}

$A shell am start -n $PKG/.MainActivity > "$OUT/start.log" 2>&1
box=
for _ in $(seq 1 30); do box=$(box_at first); [ -n "$box" ] && break; sleep 2; done
[ -z "$box" ] && { step open "no name box"; exit 2; }
$A shell input tap $box; sleep 3
$A shell dumpsys input_method > "$OUT/ime.txt" 2>&1 \
  || { step dump "could not read the phone's input method state"; exit 2; }

# Each record of a box in the dump is a line "inputType=… imeOptions=0x…
# privateImeOptions=…" with a "packageName=…" line within the next six,
# under a heading. A dump with no heading known here for a record leaves
# the run unable to tell.
python3 -I - "$OUT/ime.txt" "$PKG" > "$OUT/read.tsv" <<'PY'
import re, sys
lines = open(sys.argv[1], encoding='utf-8', errors='replace').read().splitlines()
FLAG = 0x1000000  # EditorInfo.IME_FLAG_NO_PERSONALIZED_LEARNING
def record(start):
    """(package, options) of the box record at or just after line start."""
    for i in range(start, min(start + 4, len(lines))):
        m = re.search(r'\binputType=0x([0-9a-fA-F]+) imeOptions=0x([0-9a-fA-F]+)'
                      r' privateImeOptions=', lines[i])
        if not m:
            continue
        for j in range(i, min(i + 7, len(lines))):
            p = re.search(r'\bpackageName=(\S+)', lines[j])
            if p:
                return p.group(1), int(m.group(2), 16), int(m.group(1), 16)
    return None
# The headings differ by Android version (dumps read 2026-12-30, Gboard:
# Android 16 has curEditorInfo, mInputEditorInfo and appEditorInfo; 13 has
# mCurrentTextBoxAttribute, mInputEditorInfo and appEditorInfo; 11 has
# mCurrentTextBoxAttribute and mInputEditorInfo). For each record, the
# first heading of its list that the dump has.
for name, heads in (('service', ('curEditorInfo', 'mCurrentTextBoxAttribute')),
                    ('keyboard', ('mInputEditorInfo', 'appEditorInfo'))):
    at = []
    for head in heads:
        at = [i for i, l in enumerate(lines)
              if re.match(r'^\s*' + head + r':\s*$', l)]
        if at:
            break
    got = record(at[0] + 1) if at else None
    if got is None:
        print(f'{name}\tnone\t\t', flush=True)
    elif got[2] == 0:
        # Scarab's window with no text box in focus is recorded too, with
        # input type 0: the tap did not reach a box, and this run says
        # nothing about one.
        print(f'{name}\tno box in focus ({got[0]})\t0x{got[1]:x}\t', flush=True)
    else:
        print(f'{name}\t{got[0]}\t0x{got[1]:x}\t{"set" if got[1] & FLAG else "unset"}',
              flush=True)
PY
result=0
for who in service keyboard; do
  line=$(grep "^$who	" "$OUT/read.tsv")
  pkg=$(printf '%s' "$line" | cut -f2); opts=$(printf '%s' "$line" | cut -f3)
  flag=$(printf '%s' "$line" | cut -f4)
  step "$who" "box of ${pkg:-none} imeOptions=${opts:-none} no-learning flag ${flag:-unread}"
  if [ "$pkg" != "$PKG" ]; then
    [ $result -ne 1 ] && result=2
  elif [ "$flag" != set ]; then
    result=1
  fi
done
case $result in
  0) step result "Scarab's box asks the keyboard not to learn" ;;
  1) step result "Scarab's box does not ask the keyboard not to learn" ;;
  *) step result "could not tell: no record of a focused box of Scarab's" ;;
esac
exit $result
