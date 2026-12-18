#!/bin/bash
# vault_prompts.sh APK OUTDIR
#
# Counts the phone's own screen-lock prompts in first setup, sign-in and
# recovery on a running emulator (phone PIN 1357, three-button nav; see
# memory notes on the android-36 image). Installs APK fresh, so any setup
# on the emulator is lost. Writes OUTDIR/prompts.tsv, one line per phase as
# it ends: phase, prompts. Expected since 2026-12-16 (KeyVault.kt key pair):
# setup 0, sign-in 1, recovery 1. Before, setup was 2.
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

$A shell svc power stayon true
$A uninstall dev.fhirfli.scarab >/dev/null 2>&1
$A install "$APK" | tail -1
launch

# First setup: name, role, occupation, PIN twice, recovery code check.
settle >/dev/null; $A shell input tap $(bounds_of android.widget.EditText)
$A shell input text Ana; $A shell input keyevent 4; settle >/dev/null
$U tap Next >/dev/null; settle >/dev/null
wait_for() { for _ in $(seq 1 10); do $U dump wait | grep -q "$1" && return 0; sleep 2; done
  echo "never shown: $1"; exit 1; }
# The occupation chooser is offered once Next is pressed with a role chosen.
$U tap Clinician >/dev/null; settle >/dev/null
$U tap Next >/dev/null; wait_for "Choose your occupation"
# The chooser's label is not its tap target: tap across the row.
y=$(grep -o "'Choose your occupation' \[[0-9]*,[0-9]*\]\[[0-9]*,[0-9]*\]" <($U dump occ) | grep -oE '[0-9]+' | sed -n '2p;4p' | paste -sd+ | bc)
$A shell input tap 540 $((y / 2)); settle >/dev/null
$U tap "Generalist Medical Practitioners" >/dev/null; settle >/dev/null
$U tap Next >/dev/null; settle >/dev/null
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

# Recovery with the code.
launch; settle >/dev/null
$U tap "Nobody can sign in? Use the recovery code" >/dev/null; settle >/dev/null
$A shell input tap $(bounds_of android.widget.EditText)
$A shell input text "${code//-/}"; $A shell input keyevent 4; sleep 1
$U tap "Open with the code" >/dev/null
settle > "$OUT/screen.txt"; grep -q "Write down the recovery code" "$OUT/screen.txt" || { echo "recovery did not open"; exit 1; }
phase recovery
