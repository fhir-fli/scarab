#!/bin/bash
# Web store smoke: builds tool/web_store_smoke/main.dart for the web (fake
# data only), serves it with COOP/COEP, and loads it twice in one headless
# Chromium profile. Run 1 creates a Patient and finds it by family name;
# run 2, a fresh page on the same profile, must find it before creating
# another (the store kept it). Pass/fail from the page's `SMOKE` console
# lines. Usage: tool/web_store_smoke.sh <output dir>
# CHROME_EXECUTABLE picks the browser (default google-chrome); always
# headless, never a window.
set -u
out=$(realpath -m "${1:?output dir}")
mkdir -p "$out"
cd "$(dirname "$0")/.." || exit 2
browser=${CHROME_EXECUTABLE:-google-chrome}
port=${SMOKE_PORT:-8765}

flutter build web -t tool/web_store_smoke/main.dart -o "$out/site" \
  --dart-define=SCARAB_WEB_DEMO=true > "$out/build.log" 2>&1
echo "build exit $?" > "$out/result.txt"

python3 tool/serve_web.py "$out/site" "$port" > "$out/server.log" 2>&1 &
server=$!
sleep 1
rm -rf "$out/profile"

run() {  # run <n>
  "$browser" --headless=new --disable-gpu --no-first-run \
    --no-default-browser-check --enable-logging=stderr --v=1 \
    --user-data-dir="$out/profile" --remote-debugging-port=0 \
    "http://127.0.0.1:$port/" > "$out/browser$1.log" 2>&1 &
  local b=$!
  for _ in $(seq 1 120); do
    grep -q 'SMOKE DONE\|SMOKE FAIL' "$out/browser$1.log" && break
    sleep 1
  done
  # The browser command may be a wrapper script that starts the browser
  # as its child and does not pass a signal on (Brave's does this): stop
  # the launched pid's children, then the pid, then wait for the profile
  # lock to go so the next run can use the same profile.
  local kids
  kids=$(pgrep -P "$b")
  kill $kids "$b" 2>/dev/null
  wait "$b" 2>/dev/null
  for _ in $(seq 1 30); do
    [ -e "$out/profile/SingletonLock" ] || [ -L "$out/profile/SingletonLock" ] || break
    sleep 1
  done
  grep -o 'SMOKE [^"]*' "$out/browser$1.log" > "$out/smoke$1.txt"
  sed "s/^/run$1: /" "$out/smoke$1.txt" >> "$out/result.txt"
}
run 1
# The first browser was stopped by a signal, so it would restore its tab
# beside the new one and the page would run twice. The session goes; the
# store (the profile's origin-private file system) stays.
rm -rf "$out/profile/Default/Sessions"
run 2
kill "$server"

ok=1
grep -q 'run1: SMOKE before=0' "$out/result.txt" || ok=0
grep -q 'run1: SMOKE after=1 found_created=true' "$out/result.txt" || ok=0
grep -q 'run2: SMOKE before=1' "$out/result.txt" || ok=0
grep -q 'run2: SMOKE after=2 found_created=true' "$out/result.txt" || ok=0
grep -q 'run2: SMOKE other_name=0' "$out/result.txt" || ok=0
if [ $ok = 1 ]; then echo "SMOKE PASS" >> "$out/result.txt"; else echo "SMOKE FAIL" >> "$out/result.txt"; fi
cat "$out/result.txt"
[ $ok = 1 ]
