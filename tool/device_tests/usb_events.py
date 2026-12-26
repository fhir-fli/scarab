"""The phone's USB link going and coming back, from this laptop's kernel log.

python3 -I usb_events.py SERIAL SINCE_MS UNTIL_MS > usb_events.tsv

Rows: laptop ms, then the kernel line ("USB disconnect", "new high-speed
USB device", ...), one for every kernel line about the USB port the phone
with SERIAL is on, between SINCE_MS and UNTIL_MS (laptop clock).

Why: on 2026-12-25 the Pixel 7's link dropped and came back 391 times in
under seven hours, every time the phone was moved, and nothing in a run
saw it. Each reconnection is work on the phone: the phase with the most
of them came out highest in each run (run 1 none: 77, 203.6 mW against
194-199; run 2 live: 46, 200.3 mW against 192-197). A run records them so
its checks can fail a phase that has any, and the per-event figures can
leave out an event near one.

The phone's connections are found from the kernel's own lines (see
below). The file starts with "#port" and ends with "#end"; a reader
refuses one without both. Flushed as written.
"""
import re
import subprocess
import sys
from pathlib import Path

serial, since_ms, until_ms = sys.argv[1], int(sys.argv[2]), int(sys.argv[3])
# A margin before the window, so a port found by its last enumeration
# before the run is still found.
lines = subprocess.run(
    ["journalctl", "-k", "-o", "short-unix", "--no-pager",
     "--since", f"@{since_ms // 1000 - 86400}",
     "--until", f"@{until_ms // 1000 + 1}"],
    capture_output=True, text=True, check=True).stdout.splitlines()

# Every connection of a device on a port runs from "new ... USB device
# number N" to "USB disconnect, device number N"; its "SerialNumber:" line
# says whose it is. Each connection of the phone is kept, on whatever port
# (a cable moved to another socket mid-run is followed; another device on
# a port the phone used is not taken for it). A connection begun before
# the log's reach, owner unknown, is kept when its port ever held the
# phone: a drop counted too many fails a phase, never passes one.
line_re = re.compile(r"^(\d+)\.(\d+) \S+ kernel: usb (\d+-[\d.]+): (.*)$")
open_ = {}   # port -> {"owner": serial or None, "lines": [(ms, text)]}
closed = []  # (port, segment), decided once every port of the phone is known
ports_of_phone = set()


def close(port):
    seg = open_.pop(port, None)
    if seg is not None:
        closed.append((port, seg))


for line in lines:
    m = line_re.match(line)
    if not m:
        continue
    t = int(m.group(1)) * 1000 + int(m.group(2)[:3].ljust(3, "0"))
    port, text = m.group(3), m.group(4)
    if re.match(r"new .*USB device number \d+", text):
        close(port)
        open_[port] = {"owner": None, "lines": []}
    seg = open_.setdefault(port, {"owner": None, "lines": []})
    sn = re.match(r"SerialNumber: (\S+)", text)
    if sn:
        seg["owner"] = sn.group(1)
        if sn.group(1) == serial:
            ports_of_phone.add(port)
    seg["lines"].append((t, text))
    if text.startswith("USB disconnect"):
        close(port)
for port in list(open_):
    close(port)
# The port the phone is on now counts too, before deciding: a phone
# connected longer ago than the look-back has no "SerialNumber:" line in it
# (review of 13e9b69: a lone "reset" line was dropped).
for d in Path("/sys/bus/usb/devices").iterdir():
    f = d / "serial"
    if f.exists() and f.read_text().strip() == serial:
        ports_of_phone.add(d.name)
kept = [x for port, seg in closed
        if seg["owner"] == serial
        or (seg["owner"] is None and port in ports_of_phone)
        for x in seg["lines"]]

if not ports_of_phone:
    sys.exit(f"no USB port found for {serial}")

print(f"#port\t{' '.join(sorted(ports_of_phone))}", flush=True)
for t, text in sorted(kept):
    if since_ms <= t <= until_ms:
        print(f"{t}\t{text}", flush=True)
# Readers refuse a file without this last line: a cut file is not "no drops".
print("#end", flush=True)
