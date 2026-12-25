#!/bin/bash
# PHONE_HOST=<laptop Wi-Fi address> build_hold_apk.sh
#
# Builds tool/device_tests/hold_app.dart as a profile APK that reaches the
# main server's control port at PHONE_HOST, and writes APK.info beside it
# (the address, the commit, and whether the tree had changes), which
# run_hold_power.sh checks before installing. Profile: Flutter's
# performance guide measures in profile, not debug. Needs
# android/key.properties (requireReleaseKey).
set -eu
HOST=${PHONE_HOST:?PHONE_HOST is this laptop\'s Wi-Fi address}
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
cd "$ROOT"
CONTROL=http://$HOST:47132
flutter build apk --profile -t tool/device_tests/hold_app.dart \
  --dart-define=CONTROL=$CONTROL
APK=build/app/outputs/flutter-apk/app-profile.apk
{
  printf 'control\t%s\n' "$CONTROL"
  printf 'commit\t%s\n' "$(git rev-parse HEAD)"
  printf 'changes\t%s\n' "$(git status --porcelain -- lib tool/device_tests pubspec.yaml pubspec.lock | wc -l)"
  printf 'built\t%s\n' "$(date -Is)"
} > "$APK.info"
cat "$APK.info"
