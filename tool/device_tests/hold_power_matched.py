"""Energy per socket event, against the same second of the minute with no socket.

python3 -I hold_power_matched.py HOLD_DIR RUN [RUN ...]

For each run_hold_power.sh run (HOLD_DIR/RUN, holding rails.tsv,
clock.txt, timeline.json and server.log): the energy of every rail but
the display in a window after each heartbeat sent down (waiting, live)
or beacon, less the rate just before it. Then the same measure at the
same laptop second of the minute inside the none and none2 phases, as
the control. The phone runs a job of its own once a minute (a 50-80 mW
spike 11-12 s past the laptop minute, measured on the Pixel 7
2026-12-26). A control at made-up times, as hold_power_events.py takes
it, falls on that job or misses it, so its "none" reads 21-34 mJ where
it should read 0. The same second of the minute holds the job equally
in event and control. Windows are 2 s before, and 2 s or 5 s after.

Rows: run, kind, window, event mean, control mean, net +/- standard
error in mJ, and net times events per second as mW. Flushed as written.
Written by the fresh review of the 2026-12-26 runs.
"""
import json, sys, bisect, math
from datetime import datetime
from pathlib import Path
H = Path(sys.argv[1]); runs = sys.argv[2:]
def ms(s): return int(datetime.fromisoformat(s).timestamp() * 1000)
for run in runs:
    best = None
    for line in (H/run/"clock.txt").read_text().splitlines():
        f = line.split(); t1, t2, up = int(f[1]), int(f[2]), float(f[4])
        if best is None or t2 - t1 < best[0]: best = (t2 - t1, (t1 + t2) / 2 - up * 1000)
    off = best[1]
    s = {}
    for line in open(H/run/"rails.tsv"):
        f = line.rstrip("\n").split("\t")
        if f[1].startswith("VSYS_PWR_DISPLAY"): continue
        v = s.setdefault(f[1], [])
        t = int(f[0])
        if v and t <= v[-1][0]: continue
        v.append((t, int(f[3])))
    tsx = {k: [t for t, _ in v] for k, v in s.items()}
    def E(lap):
        b = lap - off; tot = 0.0
        for k, v in s.items():
            j = bisect.bisect_right(tsx[k], b) - 1
            (t0, e0), (t1, e1) = v[j], v[j + 1]
            tot += e0 + (e1 - e0) * (b - t0) / (t1 - t0)
        return tot
    tl = {p["phase"]: p for p in json.loads((H/run/"timeline.json").read_text())}
    chunks, beacons = [], []
    for line in open(H/run/"server.log"):
        f = line.rstrip("\n").split("\t")
        if len(f) >= 3 and f[1] == "chunk" and f[2] == "down": chunks.append(ms(f[0]))
        if len(f) >= 3 and f[1] == "beacon-sent": beacons.append(ms(f[0]))
    def ev(kind):
        p = tl[kind]
        if kind == "beacon": return [t for t in beacons if p["start"] <= t <= p["end"]]
        ts = []
        for t in chunks:
            if p["start"] <= t <= p["end"] and (not ts or t - ts[-1] > 1000): ts.append(t)
        return ts
    def ctrl(t):
        """Same laptop second-of-minute (to the ms) inside none and none2."""
        out = []
        for ph in ("none", "none2"):
            p = tl[ph]; x = p["start"] + ((t - p["start"]) % 60000)
            while x <= p["end"] - 6000:
                if x >= p["start"] + 6000: out.append(x)
                x += 60000
        return out
    for after in (2000, 5000):
        before = 2000
        d = lambda t: (E(t + after) - E(t) - (E(t) - E(t - before)) * after / before) / 1000  # mJ
        for kind in ("waiting", "live", "beacon"):
            ts = ev(kind)
            if kind == "beacon":
                ts = [t for i, t in enumerate(ts) if i % 1 == 0]
            xs = [d(t) for t in ts]
            cs = [d(c) for t in ts for c in ctrl(t)]
            mx = sum(xs) / len(xs); mc = sum(cs) / len(cs)
            sx = math.sqrt(sum((x - mx) ** 2 for x in xs) / (len(xs) - 1) / len(xs))
            sc = math.sqrt(sum((x - mc) ** 2 for x in cs) / (len(cs) - 1) / len(cs))
            rate = len(ts) / ((tl[kind]["end"] - tl[kind]["start"]) / 1000)
            net = mx - mc; se = math.hypot(sx, sc)
            print(f"{run}\t{kind}\tafter {after} ms\tevent {mx:.1f} mJ (n {len(xs)})\tsame-second control {mc:.1f} mJ (n {len(cs)})\tnet {net:.1f} +/- {se:.1f} mJ\t= {net*rate:.3f} mW (+/- {se*rate:.3f})", flush=True)
