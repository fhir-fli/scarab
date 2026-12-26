"""Energy per event, from one run_hold_power.sh run.

python3 -I hold_power_events.py OUTDIR

A phase mean over 10 minutes cannot see one heartbeat a minute: the
phone's own noise is larger (review 2026-12-24: about 1.75 mW across
three runs against an estimated 0.2-0.3 mW for the heartbeat). This reads
the rails around each event instead.

Events, from server.log (laptop clock), mapped to the rail trace (the
phone's boot clock) by clock.txt:
- waiting, live: each burst of relay chunks sent down to the phone
  (chunks within 1 s of each other are one burst: a heartbeat came as
  26 + 667 bytes in the same millisecond, practice run 2026-12-25);
- beacon: each beacon sent (the known load);
- none: a made-up event every 60 s (nothing happens: the known zero).
For each event inside a phase's start..end: the energy of every rail but
the display in AFTER ms from the event, minus the energy in the same
length of time just before it (BEFORE ms, ending at the event). Events
closer together than the window are dropped, as their windows overlap.
An event is also dropped when the phone's USB link went or came back
within USB_MARGIN ms of its window (usb_events.tsv, from the laptop's
kernel log): each reconnection is work on the phone (2026-12-25: 391 in
one afternoon, as the phone was moved). Without usb_events.tsv the run
is refused: an unknown is not a zero.

Prints per phase: events used, mean excess energy per event (mJ), its
standard error, and that rate as mW at the phase's own event rate
(every event in the phase counts toward the rate, used or not).
Tab-separated rows, flushed as written. No verdict.
"""
import json
import math
import re
import sys
from datetime import datetime
from pathlib import Path

AFTER = 2000
BEFORE = 2000
USB_MARGIN = 5000
out = Path(sys.argv[1])


def say(*cols):
    print("\t".join(str(c) for c in cols), flush=True)


def ms(stamp):
    return int(datetime.fromisoformat(stamp).timestamp() * 1000)


# Laptop ms -> boot ms: the clock reading with the shortest round trip.
offset, best = None, None
for line in (out / "clock.txt").read_text().splitlines():
    f = line.split()
    t1, t2, up = int(f[1]), int(f[2]), float(f[4])
    if best is None or t2 - t1 < best:
        best, offset = t2 - t1, (t1 + t2) // 2 - int(up * 1000)

total = {}  # boot ms -> summed uWs of every rail but the display
per = {}
for line in (out / "rails.tsv").read_text().splitlines():
    f = line.split("\t")
    if len(f) != 4 or f[1].startswith("VSYS_PWR_DISPLAY"):
        continue
    per.setdefault(f[1], []).append((int(f[0]), int(f[3])))
names = sorted(per)


def at(points, t):
    lo, hi = 0, len(points) - 1
    if not points or t < points[0][0] or t > points[-1][0]:
        return None
    while hi - lo > 1:
        mid = (lo + hi) // 2
        if points[mid][0] <= t:
            lo = mid
        else:
            hi = mid
    (t0, e0), (t1, e1) = points[lo], points[hi]
    return e0 if t1 == t0 else e0 + (e1 - e0) * (t - t0) / (t1 - t0)


def energy(b0, b1):
    """uWs of every rail but the display between boot ms b0 and b1."""
    s = 0.0
    for n in names:
        e0, e1 = at(per[n], b0), at(per[n], b1)
        if e0 is None or e1 is None:
            return None
        s += e1 - e0
    return s


usb_file = out / "usb_events.tsv"
if not usb_file.exists():
    sys.exit(f"{usb_file} missing: run usb_events.py for this run first")
usb_text = usb_file.read_text().splitlines()
if not (usb_text and usb_text[0].startswith("#port") and usb_text[-1] == "#end"):
    sys.exit(f"{usb_file} is cut short (no #port first or #end last): unknown")
usb = sorted(int(line.split("\t")[0])
             for line in usb_text if line and not line.startswith("#"))


def near_usb(t):
    lo, hi = t - BEFORE - USB_MARGIN, t + AFTER + USB_MARGIN
    return any(lo <= u <= hi for u in usb)


events = {"chunk": [], "beacon": []}
for line in (out / "server.log").read_text().splitlines():
    f = line.split("\t")
    if len(f) >= 3 and f[1] == "chunk" and f[2] == "down":
        events["chunk"].append(ms(f[0]))
    elif len(f) >= 3 and f[1] == "beacon-sent":
        events["beacon"].append(ms(f[0]))

say("window", f"{BEFORE} ms before against {AFTER} ms after each event",
    f"{len(names)} rails (display left out)")
for p in json.loads((out / "timeline.json").read_text()):
    phase, start, end = p["phase"], p["start"], p["end"]
    kind = re.sub(r"\d+$", "", phase)
    if kind in ("waiting", "live"):
        ts = []
        for t in events["chunk"]:
            if start <= t <= end and (not ts or t - ts[-1] > 1000):
                ts.append(t)
    elif kind == "beacon":
        ts = [t for t in events["beacon"] if start <= t <= end]
    elif kind == "none":
        ts = list(range(start + 30000, end - AFTER, 60000))
    else:
        continue
    gap = BEFORE + AFTER
    kept = [t for i, t in enumerate(ts)
            if (i == 0 or t - ts[i - 1] >= gap)
            and (i == len(ts) - 1 or ts[i + 1] - t >= gap)]
    near = [t for t in kept if near_usb(t)]
    kept = [t for t in kept if not near_usb(t)]
    xs = []
    for t in kept:
        b = t - offset
        a, z = energy(b, b + AFTER), energy(b - BEFORE, b)
        if a is not None and z is not None:
            xs.append((a - z) / 1000)  # mJ
    if len(xs) < 2:
        say(phase, f"{len(xs)} events: too few ({len(near)} left out near USB)")
        continue
    n = len(xs)
    mean = sum(xs) / n
    se = math.sqrt(sum((x - mean) ** 2 for x in xs) / (n - 1) / n)
    rate = len(ts) / ((end - start) / 1000)
    say(phase, f"{n} of {len(ts)} events ({len(near)} left out near USB)",
        f"{mean:.2f} mJ each",
        f"standard error {se:.2f} mJ",
        f"{mean * rate:.3f} mW at {rate * 60:.1f} events a minute")
