#!/bin/bash
# vault_prompts.sh APK OUTDIR
#
# Counts the phone's own screen-lock prompts in first setup, sign-in and
# recovery, and in the biggest actions, on a running emulator (phone PIN
# 1357, three-button nav; see memory notes on the android-36 image).
# Installs APK fresh, so any setup on the emulator is lost. Writes
# OUTDIR/prompts.tsv, one line per phase as it ends: phase, prompts.
# Expected since the one-prompt sign-in (2026-12-19): setup 0, sign-in 0,
# then 1 for each of change-own-pin, add-person, set-their-pin, give-role
# and new-code ("Verify it's you": the Scarab PIN, then the phone's screen
# lock), and recovery 1. Turning on fingerprint sign-in and joining a main
# server ask for both too, but need a fingerprint and a camera this script
# does not drive. Before: sign-in 1 (2026-12-16); setup 2 before that.
set -u
APK=$1; OUT=$2; mkdir -p "$OUT"
export SCARAB_UI_DIR=$OUT/ui
H=$(cd "$(dirname "$0")" && pwd)
U=$H/ui.sh
A="${ADB:-adb} -s ${SERIAL:-emulator-5554}"
PHONE_PIN=1357
PIN=739215
TSV=$OUT/prompts.tsv; : > "$TSV"
count=0

# Waits, entering the phone PIN at each screen-lock prompt; prints the screen.
# Never run it in a pipeline: the count it keeps would stay in the subshell.
settle() {
  local out
  for _ in 1 2 3 4 5 6; do
    sleep 4
    out=$($U dump cur)
    # Right after boot the emulator's System UI can stall and Android asks
    # whether to close it; waiting lets it recover (seen 2026-12-21).
    if echo "$out" | grep -q "isn't responding"; then
      $U tap Wait >/dev/null; continue
    fi
    if echo "$out" | grep -q "Use the code that unlocks this phone"; then
      count=$((count + 1)); sleep 1
      $A shell input text $PHONE_PIN; $A shell input keyevent 66; continue
    fi
    break
  done
  echo "$out"
}
phase() { echo -e "$1\t$count" | tee -a "$TSV"; count=0; }
unlock_phone() {
  for _ in 1 2 3; do
    $U dump lock | grep -q "'Lock screen'" || return 0
    $A shell input keyevent 224; sleep 1; $A shell wm dismiss-keyguard; sleep 2
    $A shell input text $PHONE_PIN; $A shell input keyevent 66; sleep 3
  done
  $U dump lock | grep -q "'Lock screen'" && { echo "phone stays locked"; exit 1; }
}
launch() { $A shell am force-stop dev.fhirfli.scarab; unlock_phone
  $A shell monkey -p dev.fhirfli.scarab -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1; sleep 12; }
bounds_of() { # centre of the first node whose class is $1
  python3 -I - "$SCARAB_UI_DIR/cur.xml" "$1" <<'PY'
import re,sys
for m in re.finditer(r'<node [^>]*>', open(sys.argv[1]).read()):
    n=m.group(0)
    if f'class="{sys.argv[2]}"' in n and 'scarab' in n:
        b=list(map(int,re.findall(r'\d+',re.search(r'bounds="([^"]*)"',n).group(1))))
        print((b[0]+b[2])//2,(b[1]+b[3])//2); break
PY
}
hint_of() { # centre of the first node whose hint is $1
  $U dump hint >/dev/null
  python3 -I - "$SCARAB_UI_DIR/hint.xml" "$1" <<'PY'
import re,sys
for m in re.finditer(r'<node [^>]*>', open(sys.argv[1]).read()):
    n=m.group(0)
    if f'hint="{sys.argv[2]}"' in n:
        b=list(map(int,re.findall(r'\d+',re.search(r'bounds="([^"]*)"',n).group(1))))
        print((b[0]+b[2])//2,(b[1]+b[3])//2); break
PY
}
# The work form: a role, then the occupation drop-down (found by its
# label, Occupation), then Next, which may sit below the fold.
work() {
  $U tap "$1" >/dev/null || { echo "no role $1"; exit 1; }; settle >/dev/null
  local xy; xy=$(hint_of Occupation); [ -z "$xy" ] && { echo "no occupation drop-down"; exit 1; }
  $A shell input tap $xy; settle >/dev/null
  $U tap "Generalist medical practitioner" >/dev/null || { echo "no occupation entry"; exit 1; }
  settle >/dev/null
  $U tap Next >/dev/null || { $A shell input swipe 540 1800 540 600; sleep 2; $U tap Next >/dev/null; } \
    || { echo "no Next under the work form"; exit 1; }
  settle >/dev/null
}

$A shell svc power stayon true
$A uninstall dev.fhirfli.scarab >/dev/null 2>&1
$A install "$APK" | tail -1
launch

# First setup: name, role, occupation, PIN twice, recovery code check.
settle >/dev/null; $A shell input tap $(bounds_of android.widget.EditText)
$A shell input text Ana; $A shell input keyevent 4; settle >/dev/null
$U tap Next >/dev/null; settle >/dev/null
# The first person is a clinician (no role starts ticked).
work Clinician
$H/pin.sh $PIN >/dev/null; settle >/dev/null
$H/pin.sh $PIN >/dev/null
settle > "$OUT/screen.txt"
code=$(grep -oE "'[A-Z0-9]{4}(-[A-Z0-9]{4}){5}'" "$OUT/screen.txt" | head -1 | tr -d "'")
[ -z "$code" ] && { echo "no recovery code shown"; exit 1; }
$A shell input tap $(bounds_of android.widget.EditText)
$A shell input text "${code##*-}"; $A shell input keyevent 4; sleep 2
$U tap "I have written it down" >/dev/null
settle > "$OUT/screen.txt"; grep -q "New patient" "$OUT/screen.txt" || { echo "setup did not finish"; exit 1; }
phase setup

# Sign-in.
launch; settle >/dev/null
$H/pin.sh $PIN >/dev/null
settle > "$OUT/screen.txt"; grep -q "New patient" "$OUT/screen.txt" || { echo "sign-in did not finish"; exit 1; }
phase sign-in

# The biggest actions: each asks "Verify it's you".
wait_screen() { for _ in $(seq 1 10); do $U dump wait | grep -q "$1" && return 0; sleep 2; done
  echo "never shown: $1"; exit 1; }
verify() { wait_screen "Verify it's you"; $H/pin.sh "$1" >/dev/null; settle >/dev/null; }
tap_settle() { $U tap "$1" >/dev/null || { echo "no $1"; exit 1; }; settle >/dev/null; }
# The account button reads as the initial only.
tap_settle A; tap_settle Settings; tap_settle "People on this phone"
tap_settle "Ana (you)"; tap_settle "Change my PIN or password"
PIN2=582904
$H/pin.sh $PIN2 >/dev/null; settle >/dev/null; $H/pin.sh $PIN2 >/dev/null
verify $PIN; PIN=$PIN2
phase change-own-pin

$A shell input keyevent 4; settle >/dev/null
tap_settle "Add a person"
$A shell input tap $(bounds_of android.widget.EditText)
$A shell input text Ben; $A shell input keyevent 4; settle >/dev/null
tap_settle Next; work Clinician
$H/pin.sh 604918 >/dev/null; settle >/dev/null; $H/pin.sh 604918 >/dev/null
verify $PIN
phase add-person

tap_settle Ben; tap_settle "Set new PIN or password"
$H/pin.sh 715029 >/dev/null; settle >/dev/null; $H/pin.sh 715029 >/dev/null
verify $PIN
phase set-their-pin

tap_settle Registration
verify $PIN
phase give-role

$A shell input keyevent 4; settle >/dev/null
tap_settle "Make a new code"
verify $PIN
settle > "$OUT/screen.txt"
code=$(grep -oE "'[A-Z0-9]{4}(-[A-Z0-9]{4}){5}'" "$OUT/screen.txt" | head -1 | tr -d "'")
[ -z "$code" ] && { echo "no new recovery code shown"; exit 1; }
$A shell input tap $(bounds_of android.widget.EditText)
$A shell input text "${code##*-}"; $A shell input keyevent 4; sleep 2
$U tap "I have written it down" >/dev/null; settle >/dev/null
phase new-code

# Recovery with the code.
launch; settle >/dev/null
$U tap "Nobody can sign in? Use the recovery code" >/dev/null; settle >/dev/null
$A shell input tap $(bounds_of android.widget.EditText)
$A shell input text "${code//-/}"; $A shell input keyevent 4; sleep 1
$U tap "Open with the code" >/dev/null
settle > "$OUT/screen.txt"; grep -q "Write down the recovery code" "$OUT/screen.txt" || { echo "recovery did not open"; exit 1; }
phase recovery
