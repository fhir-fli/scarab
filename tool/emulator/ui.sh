#!/bin/bash
# Drives a running emulator through uiautomator (screenshots fail on the
# android-36.1 image; see the device test notes in PLAN.md Step 10).
# ui.sh dump NAME  -> writes NAME.xml and prints labels; ui.sh tap LABEL -> taps centre of node with that text/desc
A="${ADB:-adb} -s ${SERIAL:-emulator-5554}"
D=${SCARAB_UI_DIR:-/tmp/claude-$(id -u)/scarab-ui}; mkdir -p "$D"
case "$1" in
dump)
  $A shell uiautomator dump /data/local/tmp/u.xml >/dev/null 2>&1
  $A pull /data/local/tmp/u.xml "$D/$2.xml" >/dev/null 2>&1
  python3 -I - "$D/$2.xml" <<'PY'
import sys,re
s=open(sys.argv[1]).read()
for m in re.finditer(r'<node [^>]*>', s):
    n=m.group(0)
    t=re.search(r' text="([^"]*)"',n).group(1); d=re.search(r'content-desc="([^"]*)"',n).group(1)
    pkg=re.search(r'package="([^"]*)"',n).group(1)
    if t or d: print(f"{pkg}: {t!r} {d!r} {re.search(r'bounds=\"([^\"]*)\"',n).group(1)}", flush=True)
PY
  ;;
tap)
  $A shell uiautomator dump /data/local/tmp/u.xml >/dev/null 2>&1
  $A pull /data/local/tmp/u.xml "$D/_tap.xml" >/dev/null 2>&1
  xy=$(python3 -I - "$D/_tap.xml" "$2" <<'PY'
import sys,re
s=open(sys.argv[1]).read(); want=sys.argv[2]
for m in re.finditer(r'<node [^>]*>', s):
    n=m.group(0)
    t=re.search(r' text="([^"]*)"',n).group(1); d=re.search(r'content-desc="([^"]*)"',n).group(1)
    # The whole label, or any one of its lines (a row reads its title,
    # name and subtitle as one label).
    if want in (t, d) or want in d.split('&#10;'):
        b=list(map(int,re.findall(r'\d+',re.search(r'bounds="([^"]*)"',n).group(1))))
        print((b[0]+b[2])//2,(b[1]+b[3])//2); break
PY
)
  [ -z "$xy" ] && { echo "NOT FOUND: $2"; exit 1; }
  $A shell input tap $xy; echo "tapped $2 at $xy"
  ;;
esac
