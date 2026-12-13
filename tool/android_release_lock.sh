#!/bin/bash
# Writes the Android libraries the release APK ships with, as a Gradle lock
# file OSV-Scanner reads, to $1/gradle.lockfile (default
# .dart_tool/osv/android/gradle.lockfile).
#
# The app's Android dependencies come from the Flutter plugins (for example
# ML Kit's barcode reader from mobile_scanner) and no lock file for them is
# committed. Gradle writes one when dependency locking is on; an init script
# turns it on for this run only, so the build itself is unchanged.
#
# Only `releaseRuntimeClasspath` is kept: that is what goes into the release
# APK. The other configurations are build and test tooling (in fhirant on
# 2026-12-12 they held netty and bouncycastle with advisories, from the
# Android Gradle plugin's test platform, not in the app).
#
# Copied from fhirant tool/android_release_lock.sh (fhirant #172).
#
# Needs Flutter and Java 17 or later on the PATH.
set -eu
ROOT=$(cd "$(dirname "$0")/.." && pwd)
OUT=${1:-$ROOT/.dart_tool/osv/android}
mkdir -p "$OUT"
# Absolute: the steps below run from the app and its android/ folder.
OUT=$(cd "$OUT" && pwd)
APP=$ROOT

cat > "$OUT/lock.init.gradle" <<'EOF'
allprojects {
    dependencyLocking {
        lockAllConfigurations()
    }
}
EOF

# Runs one step with its output in $OUT/<log>; on failure prints the log's
# end, so a CI run shows why.
step() {
  local log=$1
  shift
  if ! "$@" > "$OUT/$log" 2>&1; then
    echo "FAIL: $* (see $OUT/$log); its last lines:"
    tail -40 "$OUT/$log"
    exit 1
  fi
}

cd "$APP"
step pub_get.log flutter pub get
# Writes android/gradlew and android/local.properties (both gitignored).
step config_only.log flutter build apk --config-only
cd android
rm -f app/gradle.lockfile
step gradle.log ./gradlew --init-script "$OUT/lock.init.gradle" \
  :app:dependencies --configuration releaseRuntimeClasspath --write-locks
full=app/gradle.lockfile
{
  grep -E '^#' "$full" || true
  grep -E '(=|,)releaseRuntimeClasspath(,|$)' "$full" |
    sed 's/=.*/=releaseRuntimeClasspath/'
  echo 'empty='
} > "$OUT/gradle.lockfile"
rm -f "$full"
count=$(grep -c '=releaseRuntimeClasspath$' "$OUT/gradle.lockfile" || true)
if [ "$count" -eq 0 ]; then
  echo "FAIL: no releaseRuntimeClasspath entries; see $OUT/gradle.log"
  exit 1
fi
echo "$count Android libraries in the release APK -> $OUT/gradle.lockfile"
