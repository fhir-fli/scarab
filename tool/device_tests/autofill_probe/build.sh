#!/bin/bash
# build.sh OUTDIR
#
# Builds the autofill probe (a test autofill service that only logs what
# it is handed) into OUTDIR/autofill_probe.apk, signed with the Android
# debug key, with the SDK's own tools (no Gradle).
set -eu
OUT=$1; mkdir -p "$OUT/classes" "$OUT/dex"
HERE=$(cd "$(dirname "$0")" && pwd)
SDK=${ANDROID_HOME:-$HOME/Android/Sdk}
BT=$SDK/build-tools/36.0.0
JAR=$SDK/platforms/android-33/android.jar
"$BT/aapt2" link -o "$OUT/base.apk" --manifest "$HERE/AndroidManifest.xml" -I "$JAR"
javac -source 8 -target 8 -nowarn -cp "$JAR" -d "$OUT/classes" \
  "$HERE/src/dev/fhirfli/autofillprobe/ProbeService.java" 2> "$OUT/javac.log"
"$BT/d8" --lib "$JAR" --output "$OUT/dex" $(find "$OUT/classes" -name '*.class')
cp "$OUT/base.apk" "$OUT/unsigned.apk"
( cd "$OUT/dex" && zip -q -j "$OUT/unsigned.apk" classes.dex )
"$BT/zipalign" -f 4 "$OUT/unsigned.apk" "$OUT/aligned.apk"
"$BT/apksigner" sign --ks "$HOME/.android/debug.keystore" --ks-pass pass:android \
  --out "$OUT/autofill_probe.apk" "$OUT/aligned.apk"
echo "$OUT/autofill_probe.apk"
