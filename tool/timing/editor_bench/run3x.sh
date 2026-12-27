#!/bin/bash
# Three bench runs at 350 lines on the Pixel 7; after each, checks the
# phone's Scarab install (Grey's account) is untouched, and stops if not.
S=/home/grey/.cache/claude-tmp/claude-1000/s/365596587312/scratchpad
D=$S/richtext/edbench
want=$(adb -s 29081FDH2000E6 shell dumpsys package dev.fhirfli.scarab | grep -m1 firstInstallTime)
for r in se350a se350b se350c; do
  $D/run-pixel.sh $r "--dart-define=LINES=350"
  now=$(adb -s 29081FDH2000E6 shell dumpsys package dev.fhirfli.scarab | grep -m1 firstInstallTime)
  echo "$r scarab: $now" >> $D/out/run3x.log
  [ "$now" = "$want" ] || { echo "STOP: Scarab changed" >> $D/out/run3x.log; exit 1; }
done
echo done >> $D/out/run3x.log
