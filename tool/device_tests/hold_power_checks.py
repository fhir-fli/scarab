"""Checks and results for one run_hold_power.sh run.

python3 -I hold_power_checks.py OUTDIR UID

Prints one tab-separated row per check (check, pass|FAIL, detail) and per
result (result, info, detail), flushing each. Exit 1 when any check failed.

Checks, per phase (from OUTDIR/timeline.json and server.log):
- the app's report at the phase end (none, waiting, live): signed in, and
  live / awaiting approval as the phase needs;
- the relay: waiting and live hold a socket, which the main server's
  heartbeat (every 60 s, fhirant LiveUpdates.heartbeatSeconds) shows as
  bytes down in every 70 s of the phase; none and closed move no byte;
- the counts at its start and end were saved.
Results: energy per power rail over each phase (uJ, the phone's on-device
power monitor), and the app's bytes and packets over Wi-Fi per phase.
"""

import json
import re
import sys
from datetime import datetime
from pathlib import Path

out = Path(sys.argv[1])
uid = sys.argv[2]
failed = False


def row(kind, verdict, detail):
    global failed
    if verdict == "FAIL":
        failed = True
    print(f"{kind}\t{verdict}\t{detail}", flush=True)


def ms(stamp):
    return int(datetime.fromisoformat(stamp).timestamp() * 1000)


timeline = json.loads((out / "timeline.json").read_text())
log = (out / "server.log").read_text().splitlines()
relay = []  # (ms, up, down, open)
reports = {}
for line in log:
    f = line.split("\t")
    if len(f) < 2:
        continue
    if f[1] == "relay" and len(f) >= 5:
        relay.append((ms(f[0]), int(f[2].split()[1]), int(f[3].split()[1]),
                      int(f[4].split()[1])))
    elif f[1] == "report" and len(f) >= 3:
        r = json.loads(f[2])
        reports[r["phase"]] = r

for p in timeline:
    phase, start, end = p["phase"], p["start"], p["end"]
    # The app's own state at the phase end.
    if phase != "closed":
        r = reports.get(phase)
        if r is None:
            row(f"{phase} report", "FAIL", "no report from the app")
        else:
            want = {"signedIn": True}
            if phase == "none":
                want.update(liveSetting=False, live=False)
            elif phase == "waiting":
                want.update(liveSetting=True, awaitingApproval=True)
            elif phase == "live":
                want.update(liveSetting=True, live=True, awaitingApproval=False)
            bad = {k: r.get(k) for k, v in want.items() if r.get(k) != v}
            row(f"{phase} report", "FAIL" if bad else "pass",
                f"wrong {bad} in {r}" if bad else json.dumps(r))
    # The relay over the counted window.
    inside = [x for x in relay if start <= x[0] <= end]
    if len(inside) < 2:
        row(f"{phase} relay", "FAIL", f"{len(inside)} relay lines in the phase")
    elif phase in ("waiting", "live"):
        gaps = []
        steps = 0
        last_t, last_down = inside[0][0], inside[0][2]
        for t, _, down, _ in inside[1:]:
            if down > last_down:
                steps += 1
                gaps.append(t - last_t)
                last_t, last_down = t, down
        gaps.append(inside[-1][0] - last_t)
        worst = max(gaps)
        held = min(x[3] for x in inside)
        ok = worst <= 70000 and held >= 1 and steps >= 1
        row(f"{phase} relay", "pass" if ok else "FAIL",
            f"longest silence {worst / 1000:.0f} s, fewest open {held}")
    else:
        a, b = inside[0], inside[-1]
        moved = (b[1] - a[1], b[2] - a[2])
        row(f"{phase} relay", "pass" if moved == (0, 0) else "FAIL",
            f"bytes up {moved[0]} down {moved[1]}, open {a[3]}..{b[3]}")
    for edge in ("start", "end"):
        for kind in ("power", "netstats"):
            f = out / f"{phase}-{edge}.{kind}.txt"
            ok = f.exists() and f.stat().st_size > 0
            row(f"{phase}-{edge} {kind}", "pass" if ok else "FAIL",
                f"{f.stat().st_size if f.exists() else 0} bytes")

# Energy per rail: rails.py rows (name, subsystem, uWs since boot, ms).
def energy(path):
    vals = {}
    for line in (path.read_text().splitlines() if path.exists() else []):
        f = line.split("\t")
        if len(f) == 4 and f[2].isdigit():
            vals[f"{f[0]}/{f[1]}"] = (int(f[2]), int(f[3]))
    return vals


NET = re.compile(r"rb=(\d+) rp=(\d+) tb=(\d+) tp=(\d+)")


def app_net(path):
    """The app's Wi-Fi bytes and packets since boot: the UID stats section,
    Wi-Fi idents (type=1), tag 0x0, every set and bucket."""
    text = path.read_text() if path.exists() else ""
    rb = rp = tb = tp = 0
    section = mine = False
    for line in text.splitlines():
        if line.startswith("UID stats:"):
            section = True
            continue
        if section and line and not line.startswith(" "):
            break
        s = line.strip()
        if not section:
            continue
        if s.startswith("ident="):
            mine = ("type=1," in s and f" uid={uid} " in s + " "
                    and s.endswith("tag=0x0"))
        elif mine:
            m = NET.search(s)
            if m:
                rb += int(m[1]); rp += int(m[2]); tb += int(m[3]); tp += int(m[4])
    return rb, rp, tb, tp


for p in timeline:
    phase = p["phase"]
    a, b = energy(out / f"{phase}-start.power.txt"), energy(out / f"{phase}-end.power.txt")
    if not a or not b:
        row(f"{phase} energy", "FAIL", "no energy meter lines parsed")
    else:
        parts = []
        for k in sorted(b):
            if k not in a:
                continue
            de = b[k][0] - a[k][0]
            secs = (b[k][1] - a[k][1]) / 1000
            parts.append(f"{k} {de / 1e6:.3f} J over {secs:.0f} s "
                         f"({de / secs / 1000 if secs else 0:.2f} mW)")
        row(f"{phase} energy", "info", "; ".join(parts))
    na = app_net(out / f"{phase}-start.netstats.txt")
    nb = app_net(out / f"{phase}-end.netstats.txt")
    d = [y - x for x, y in zip(na, nb)]
    row(f"{phase} app wifi", "info",
        f"down {d[0]} B / {d[1]} packets, up {d[2]} B / {d[3]} packets")

sys.exit(1 if failed else 0)
