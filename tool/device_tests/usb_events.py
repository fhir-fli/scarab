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

The port is found from the kernel's own lines: the "SerialNumber:" line
naming SERIAL gives the port ("usb 1-2"). When the log in the window has
no such line, the port the phone is on now is read from /sys. Flushed as
written.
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

port = None
for line in lines:
    m = re.search(r"\busb (\d+-[\d.]+): SerialNumber: (\S+)", line)
    if m and m.group(2) == serial:
        port = m.group(1)
if port is None:
    for d in Path("/sys/bus/usb/devices").iterdir():
        f = d / "serial"
        if f.exists() and f.read_text().strip() == serial:
            port = d.name
if port is None:
    sys.exit(f"no USB port found for {serial}")

pat = re.compile(rf"^(\d+)\.(\d+) \S+ kernel: usb {re.escape(port)}: (.*)$")
print(f"#port\t{port}", flush=True)
for line in lines:
    m = pat.match(line)
    if not m:
        continue
    t = int(m.group(1)) * 1000 + int(m.group(2)[:3].ljust(3, "0"))
    if since_ms <= t <= until_ms:
        print(f"{t}\t{m.group(3)}", flush=True)
