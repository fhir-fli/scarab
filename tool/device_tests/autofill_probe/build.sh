#!/bin/bash
# build.sh OUTDIR
#
# Builds, with the SDK's own tools (no Gradle), signed with the Android
# debug key:
#   OUTDIR/autofill_probe.apk     a test autofill service that only logs
#                                 what it is handed;
#   OUTDIR/autofill_positive.apk  one screen with one ordinary text box,
#                                 the probe's known positive.
set -eu
mkdir -p "$1"
OUT=$(cd "$1" && pwd)
HERE=$(cd "$(dirname "$0")" && pwd)
SDK=${ANDROID_HOME:-$HOME/Android/Sdk}
BT=$SDK/build-tools/36.0.0
JAR=$SDK/platforms/android-33/android.jar

# one NAME DIR: DIR/AndroidManifest.xml and DIR/src into OUT/NAME.apk.
one() {
  local w=$OUT/$1.work
  rm -rf "$w"; mkdir -p "$w/classes" "$w/dex"
  "$BT/aapt2" link -o "$w/base.apk" --manifest "$2/AndroidManifest.xml" -I "$JAR"
  find "$2/src" -name '*.java' > "$w/sources.txt"
  javac -source 8 -target 8 -nowarn -cp "$JAR" -d "$w/classes" \
    @"$w/sources.txt" 2> "$w/javac.log"
  find "$w/classes" -name '*.class' > "$w/classes.txt"
  "$BT/d8" --lib "$JAR" --output "$w/dex" $(cat "$w/classes.txt")
  cp "$w/base.apk" "$w/unsigned.apk"
  ( cd "$w/dex" && zip -q -j "$w/unsigned.apk" classes.dex )
  "$BT/zipalign" -f 4 "$w/unsigned.apk" "$w/aligned.apk"
  "$BT/apksigner" sign --ks "$HOME/.android/debug.keystore" \
    --ks-pass pass:android --out "$OUT/$1.apk" "$w/aligned.apk"
  echo "$OUT/$1.apk"
}
one autofill_positive "$HERE/positive"
# The probe's own tree, without the positive's folder inside it.
rm -rf "$OUT/probe.src"; mkdir -p "$OUT/probe.src"
cp "$HERE/AndroidManifest.xml" "$OUT/probe.src/"
cp -r "$HERE/src" "$OUT/probe.src/src"
one autofill_probe "$OUT/probe.src"
