#!/bin/bash
# read_notifications.sh SERIAL PACKAGE
#
# Prints one line per notification PACKAGE has on the phone now: tab-separated
# package, title, text. The filtering runs on the phone, so no other app's
# notification leaves it (the OnePlus is a person's own phone).
set -u
adb -s "$1" shell "dumpsys notification --noredact | awk -v want='pkg=$2' '
  /NotificationRecord\\(/ { inrec = (index(\$0, want\" \") > 0); title=\"\"; text=\"\"; next }
  inrec && /android.title=/ { sub(/.*android.title=[A-Za-z]* \\(/, \"\"); sub(/\\)\$/, \"\"); title=\$0 }
  inrec && /android.text=/ { sub(/.*android.text=[A-Za-z]* \\(/, \"\"); sub(/\\)\$/, \"\"); text=\$0;
    print \"$2\" \"\\t\" title \"\\t\" text; fflush(); inrec=0 }
'"
