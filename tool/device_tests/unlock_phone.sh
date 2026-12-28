#!/bin/bash
# Sourced by device test scripts. unlock_phone ADB_PREFIX OUTDIR: wakes an
# emulator and gets it past its lock screen with the test PIN 1357 (set by
# run_vault_test.sh and needed set by the vault's keys), telling a stalled
# System UI to wait, until an app can have the focus. Returns 1 if the lock
# screen is still up after a minute.
unlock_phone() {
  local adb=$1 out=$2 here root focus
  here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
  root=$(cd "$here/../.." && pwd)
  $adb shell svc power stayon true
  for _ in $(seq 1 12); do
    focus=$($adb shell dumpsys window 2> /dev/null | grep -m1 mCurrentFocus)
    case "$focus" in
      # Not read (adb failed, or the phone is still starting): try again.
      "") ;;
      *"Not Responding"*)
        SERIAL=${adb##* } SCARAB_UI_DIR=$out/ui "$root/tool/emulator/ui.sh" tap Wait > /dev/null ;;
      *NotificationShade*|*"=null"*|*Keyguard*|*StatusBar*)
        $adb shell input keyevent 224; $adb shell wm dismiss-keyguard
        sleep 2; $adb shell input text 1357; $adb shell input keyevent 66; sleep 2 ;;
      *) return 0 ;;
    esac
    sleep 5
  done
  return 1
}
