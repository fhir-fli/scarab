#!/bin/bash
# Checks the dependency versions Scarab ships against the OSV vulnerability
# database (https://osv.dev), fails if any has a published advisory, and
# writes the software bill of materials (CycloneDX 1.6, ECMA-424) of the same lock
# files. CI runs it on every push, pull request and the weekly run
# (.github/workflows/ci.yml, job `osv`). Release checklist of the HIPAA
# risk analysis (hipaa-program 02-risk-analysis.md). Adapted from fhirant
# tool/osv_check.sh (fhirant #172).
#
# What it reads:
# - pubspec.lock: every Dart package, dev-only ones included (the bill of
#   materials keeps only those that ship).
# - the Rust crypto library's Cargo.lock: fhirant_crypto, built into the
#   APK as libfhirant_crypto.so, at the fhirant commit pubspec.lock pins.
#   Found through .dart_tool/package_config.json, so `flutter pub get` must
#   have run.
# - any further lock files named as arguments. CI passes the Android
#   release libraries written by tool/android_release_lock.sh.
#
# Not covered:
# - the SQLite3 Multiple Ciphers library (libsqlite3mc.so), a prebuilt
#   binary the sqlite3 package's build hook downloads; OSV has no record
#   for it. Its versions go in the bill of materials, with a CPE for
#   SQLite, so a CVE search can match it.
# - the Flutter engine (libflutter.so, with the Dart VM): the Android lock
#   lists it as io.flutter:*_release, for which OSV has no records (it
#   answers {} for every version, where okio returns its advisory). Its
#   revision goes in the bill of materials.
# - iOS: Scarab is not built for iOS here, and no Podfile is committed.
#
# Before the real check it proves the scanner finds a known advisory in each
# kind of lock file it reads (pub.dev, crates.io, Maven); see the self-test.
# Every lock file must also yield at least one package; a lock the scanner
# reads as empty would otherwise pass.
#
# Usage: tool/osv_check.sh <android gradle.lockfile> [extra lock file ...]
#   The Android lock is required: the bill of materials reads the
#   gradle.log tool/android_release_lock.sh writes beside it.
# Output: .dart_tool/osv (OSV_OUT overrides); the bill of materials is
# $OUT/sbom.cdx.json.
set -u
ROOT=$(cd "$(dirname "$0")/.." && pwd)
OUT=${OSV_OUT:-$ROOT/.dart_tool/osv}
mkdir -p "$OUT"
EXTRA=()
for f in "$@"; do EXTRA+=("$(cd "$(dirname "$f")" && pwd)/$(basename "$f")"); done
cd "$ROOT" || exit 2

. "$ROOT/tool/osv_scanner.sh"
BIN=$(osv_scanner_bin "$OUT") || exit 2

CARGO=$(python3 - <<'EOF'
import json
from pathlib import Path
from urllib.parse import urlparse, unquote
c = json.load(open('.dart_tool/package_config.json'))
for p in c['packages']:
    if p['name'] == 'fhirant_crypto':
        root = Path(unquote(urlparse(p['rootUri']).path))
        if not root.is_absolute():
            root = (Path('.dart_tool') / root).resolve()
        print(root / 'rust' / 'Cargo.lock')
EOF
)
if [ -z "$CARGO" ] || [ ! -f "$CARGO" ]; then
  echo "FAIL: fhirant_crypto's Cargo.lock not found (run flutter pub get): '$CARGO'"
  exit 2
fi
LOCKS=("$ROOT/pubspec.lock" "$CARGO" "${EXTRA[@]}")

# Self-test: for each kind of lock file read here, the scanner must flag a
# version with a known advisory. Each probe is a copy of a real lock with
# one version made old (or, for Gradle, one line), named as the scanner
# expects: it picks its reader by file name.
#   pub.dev    jose 0.3.2        GHSA-vm9r-h74p-hg97
#   crates.io  ring 0.17.11      RUSTSEC-2025-0009
#   Maven      okio 3.3.0        GHSA-w33c-445m-f8w7
rm -rf "$OUT/selftest"
mkdir -p "$OUT/selftest/pub" "$OUT/selftest/cargo" "$OUT/selftest/maven"
if ! python3 - "$OUT/selftest" "$CARGO" <<'EOF'
import re
import sys
out, cargo = sys.argv[1], sys.argv[2]
s = open('pubspec.lock').read()
assert 'packages:\n' in s and '\n  jose:\n' not in s
entry = (
    '  jose:\n    dependency: transitive\n    description:\n'
    '      name: jose\n      sha256: "' + '0' * 64 + '"\n'
    '      url: "https://pub.dev"\n    source: hosted\n'
    '    version: "0.3.2"\n')
open(out + '/pub/pubspec.lock', 'w').write(
    s.replace('packages:\n', 'packages:\n' + entry, 1))
c = open(cargo).read()
c, n = re.subn(r'(name = "ring"\nversion = )"[^"]+"', r'\1"0.17.11"', c)
assert n == 1, 'ring is not locked once in Cargo.lock'
open(out + '/cargo/Cargo.lock', 'w').write(c)
open(out + '/maven/gradle.lockfile', 'w').write(
    'com.squareup.okio:okio:3.3.0=releaseRuntimeClasspath\nempty=\n')
EOF
then
  echo "FAIL: could not build the self-test lock files"
  exit 2
fi
for probe in "pub/pubspec.lock GHSA-vm9r-h74p-hg97" \
             "cargo/Cargo.lock RUSTSEC-2025-0009" \
             "maven/gradle.lockfile GHSA-w33c-445m-f8w7"; do
  set -- $probe
  "$BIN" scan source -L "$OUT/selftest/$1" > "$OUT/selftest/$2.txt" 2>&1
  code=$?
  if [ "$code" -ne 1 ] || ! grep -q "$2" "$OUT/selftest/$2.txt"; then
    echo "FAIL: self-test: $1 was not flagged $2 (exit $code); see $OUT/selftest/$2.txt"
    exit 2
  fi
  echo "self-test: $1 flagged $2"
done

args=()
for f in "${LOCKS[@]}"; do args+=(-L "$f"); done
"$BIN" scan source "${args[@]}" > "$OUT/scan.txt" 2>&1
status=$?
cat "$OUT/scan.txt"

# Each lock file must have been read and must have held packages.
empty=0
for f in "${LOCKS[@]}"; do
  n=$(grep -F "$f file and found " "$OUT/scan.txt" | sed -E 's/.* found ([0-9]+) packages.*/\1/' | head -1)
  if [ -z "$n" ] || [ "$n" -eq 0 ]; then
    echo "FAIL: no packages read from $f"
    empty=1
  else
    echo "read $n packages from $f"
  fi
done
[ "$empty" -eq 0 ] || exit 2

# The bill of materials: every package that ships, from the same lock
# files, finished by tool/sbom_finish.py (metadata, graph, native libraries;
# its docstring lists what it corrects). Written whether or not an advisory
# was found.
"$BIN" scan source --all-packages --format cyclonedx-1-6 "${args[@]}" > "$OUT/sbom.raw.json" 2> "$OUT/sbom.log"
flutter pub deps --json > "$OUT/pub_deps.json" 2>> "$OUT/sbom.log" &&
  flutter --version --machine > "$OUT/flutter.json" 2>> "$OUT/sbom.log" || {
  echo "FAIL: flutter pub deps or flutter --version; see $OUT/sbom.log"
  exit 2
}
# The SQLite library the sqlite3 package downloads at build time: fetched
# from the release its hook names, checked against the hash it pins.
SQLITE=$(python3 "$ROOT/tool/sqlite_binary.py" "$OUT") ||
  { echo "FAIL: could not fetch and check libsqlite3mc"; exit 2; }
SQLITE_SO=$(echo "$SQLITE" | sed -n 1p)
SQLITE_URL=$(echo "$SQLITE" | sed -n 2p)
# The Rust crates fhirant_crypto builds for Android, and their graph.
cargo metadata --format-version 1 --locked --manifest-path "$(dirname "$CARGO")/Cargo.toml" \
  --filter-platform aarch64-linux-android --filter-platform armv7-linux-androideabi \
  --filter-platform x86_64-linux-android > "$OUT/cargo_metadata.json" 2>> "$OUT/sbom.log" ||
  { echo "FAIL: cargo metadata; see $OUT/sbom.log"; exit 2; }
# The Android graph: Gradle's tree, printed next to the Android lock.
GRADLE_LOG=
for f in "${EXTRA[@]}"; do
  case $f in */gradle.lockfile) GRADLE_LOG=$(dirname "$f")/gradle.log ;; esac
done
[ -f "$GRADLE_LOG" ] || { echo "FAIL: no gradle.log beside the Android lock (run tool/android_release_lock.sh)"; exit 2; }
if ! python3 "$ROOT/tool/sbom_finish.py" "$OUT/sbom.raw.json" "$OUT/sbom.cdx.json" \
    "$OUT/pub_deps.json" "$OUT/flutter.json" "$SQLITE_SO" "$SQLITE_URL" \
    "$OUT/cargo_metadata.json" "$GRADLE_LOG"; then
  echo "FAIL: no bill of materials; see $OUT/sbom.log"
  exit 2
fi

case $status in
  0) echo "PASS: ${#LOCKS[@]} lock files, no advisories" ;;
  1) echo "FAIL: advisories found in the lock files above" ;;
  *) echo "FAIL: OSV-Scanner exited $status" ;;
esac
exit $status
