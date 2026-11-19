#!/bin/bash
# wrong_pins.sh N PIN : enters PIN on the scarab pad N times, confirming the
# phone's screen lock (1357) at each prompt; prints the app's message after
# each try. For locking an account out on the emulator.
D="$(dirname "$0")"
A="${ADB:-adb} -s ${SERIAL:-emulator-5554}"
for i in $(seq 1 "$1"); do
  "$D/pin.sh" "$2" >/dev/null
  until "$D/ui.sh" dump _w | grep -q 'Confirm it is you'; do :; done
  $A shell input text 1357
  $A shell input keyevent 66
  until "$D/ui.sh" dump _w | grep -q -i 'left\.\|stopped'; do :; done
  echo "try $i: $("$D/ui.sh" dump _w | grep -i -o 'Wrong PIN[^'"'"']*\|[^'"'"']*stopped working[^'"'"']*' | head -1)"
done
