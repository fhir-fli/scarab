"""Checks and results for one run_hold_power.sh run.

python3 -I hold_power_checks.py OUTDIR UID

Prints one tab-separated row per check (name, pass|FAIL, detail) and per
result (name, info, detail), flushing each. Exit 1 when any check failed.

Checks, per phase (OUTDIR/timeline.json, server.log, the readings):
- the app's report after the phase (not for closed): signed in, and live
  updates / awaiting approval as the phase kind needs;
- the relay, between the main server's exact counts at the phase's start
  and end ("phase" lines): none, ping and closed move no byte and make no
  connection; waiting and live make no new connection (a phone that keeps
  reconnecting fails), keep one open, and get bytes down at least every
  75 s ("relay" lines every 5 s; the main server's heartbeat comes every
  60 s, fhirant LiveUpdates.heartbeatSeconds);
  exactly one socket open throughout, and no byte up (the phone sends
  only bind-with-token, at bind and at renewal: fhirant 88c9777
  live_client.dart lines 305 and 769, nudge_client.dart lines 197 and
  387; no pingInterval is set);
- every relay connection came from the phone (phone_ip.txt);
- the main server's phase lines fell within 2 s of the planned times;
- beacon: the socket opened before start; the laptop sent the beacons
  the phase should hold (one fewer at most) and the app received them
  inside the phase (one fewer at most: a beacon at the edge);
- none and closed: the app's own Wi-Fi bytes (netstats) are zero;
- the phone's USB link neither went nor came back during the phase or
  the 5 s before it (usb_events.tsv, from this laptop's kernel log;
  missing or cut short fails every phase): each reconnection is work on the phone, and on 2026-12-25 the
  phase with the most of them came out highest in each run (run 1 none,
  77: 203.6 mW against 194-199; run 2 live, 46: 200.3 against 192-197);
- the rail trace (rails.tsv): 24 rails, every counter only going up over
  the whole run, and readings within 2 s either side of each phase edge
  and no gap over 2 s between; netstats at both edges with its UID
  section.
The last row is "done": a checks.tsv without it was cut short.
Results: energy and mean power per rail over each phase, from the trace
between the phase's start and end (the phone's boot-time clock tied to
this laptop's by clock.txt), the app's Wi-Fi bytes and packets, and every
other app's Wi-Fi bytes (traffic that is not ours on the same rails).
"""

import json
import re
import sys
from datetime import datetime
from pathlib import Path

out = Path(sys.argv[1])
uid = sys.argv[2]
failed = False
BEACON_SECONDS = 10


def row(kind, verdict, detail):
    global failed
    if verdict == "FAIL":
        failed = True
    print(f"{kind}\t{verdict}\t{detail}", flush=True)


def ms(stamp):
    """The main server's stamps are UTC ('Z'); older logs were local."""
    return int(datetime.fromisoformat(stamp).timestamp() * 1000)


def counts(fields):
    """{"up": n, ...} from 'up n' fields."""
    d = {}
    for f in fields:
        k, _, v = f.partition(" ")
        if v.lstrip("-").isdigit():
            d[k] = int(v)
    return d


def kind_of(phase):
    return re.sub(r"\d+$", "", phase)


timeline = json.loads((out / "timeline.json").read_text())
names = [p["phase"] for p in timeline]
if len(set(names)) != len(names):
    row("timeline", "FAIL", f"a phase name twice: {names}")
log = (out / "server.log").read_text().splitlines()
relay = []  # (ms, counts)
edges = {}  # "phase-start" -> counts
edge_ms = {}  # "phase-start" -> ms logged
reports = {}
conns = []  # remote addresses
beacons = []  # ms of each beacon sent
for line in log:
    f = line.split("\t")
    if len(f) < 3:
        continue
    if f[1] == "relay":
        relay.append((ms(f[0]), counts(f[2:])))
    elif f[1] == "phase":
        edges[f[2]] = counts(f[3:])
        edge_ms[f[2]] = ms(f[0])
    elif f[1] == "conn":
        conns.append(f[2])
    elif f[1] == "beacon-sent":
        beacons.append(ms(f[0]))
    elif f[1] == "report":
        try:
            r = json.loads(f[2])
        except ValueError:
            continue
        reports[r.get("phase")] = r
if "error" in reports:
    row("app", "FAIL", f"the app stopped: {reports['error']}")
phone_ip = (out / "phone_ip.txt").read_text().strip() \
    if (out / "phone_ip.txt").exists() else None
strangers = sorted({a for a in conns if a != phone_ip})
row("relay sources", "FAIL" if strangers or not phone_ip else "pass",
    f"{len(conns)} connections, all from {phone_ip}" if not strangers
    else f"connections from {strangers}, not only {phone_ip}")

# The phone's boot-time clock against this laptop's: the reading with the
# shortest round trip; boot ms = laptop ms - offset.
offset = None
best = None
for line in (out / "clock.txt").read_text().splitlines() \
        if (out / "clock.txt").exists() else []:
    f = line.split()
    t1, t2, up = int(f[1]), int(f[2]), float(f[4])
    if best is None or t2 - t1 < best:
        best, offset = t2 - t1, (t1 + t2) // 2 - int(up * 1000)
row("clock", "pass" if offset is not None and 0 <= best <= 1000 else "FAIL",
    f"boot clock = laptop - {offset} ms (round trip {best} ms)")

# Every rail reading: boot ms, name, subsystem, uWs since boot.
series = {}
for line in (out / "rails.tsv").read_text().splitlines() \
        if (out / "rails.tsv").exists() else []:
    f = line.split("\t")
    if len(f) == 4:
        series.setdefault(f"{f[1]}/{f[2]}", []).append((int(f[0]), int(f[3])))
falls = {k: sum(1 for (_, x), (_, y) in zip(v, v[1:]) if y < x)
         for k, v in series.items()}
falls = {k: n for k, n in falls.items() if n}
row("rail counters", "FAIL" if falls or not series else "pass",
    f"counters going down: {falls}" if falls else f"{len(series)} rails, never down")


def at(points, t):
    """Cumulative energy at boot ms t, between the readings either side."""
    for (t0, e0), (t1, e1) in zip(points, points[1:]):
        if t0 <= t <= t1:
            return e0 + (e1 - e0) * (t - t0) / (t1 - t0) if t1 > t0 else e0
    return None


NET = re.compile(r"rb=(\d+) rp=(\d+) tb=(\d+) tp=(\d+)")


def wifi_by_uid(path):
    """Wi-Fi bytes and packets since boot per uid: the UID stats section,
    Wi-Fi idents (type=1), tag 0x0, every set and bucket."""
    text = path.read_text() if path.exists() else ""
    totals = {}
    section = False
    who = None
    for line in text.splitlines():
        if line.startswith("UID stats:"):
            section = True
            continue
        if section and line and not line.startswith(" "):
            break
        if not section:
            continue
        s = line.strip()
        if s.startswith("ident="):
            m = re.search(r" uid=(-?\d+) .*tag=0x0$", s)
            who = m[1] if m and "type=1," in s else None
        elif who is not None:
            m = NET.search(s)
            if m:
                t = totals.setdefault(who, [0, 0, 0, 0])
                for i in range(4):
                    t[i] += int(m[i + 1])
    return totals


usb_file = out / "usb_events.tsv"
usb = None
USB_BEFORE = 5000  # a reconnection just before the start counts, as in the events
if usb_file.exists():
    text = usb_file.read_text().splitlines()
    # Whole only with its first and last lines (usb_events.py): a cut file
    # is unknown, not "no drops".
    if text and text[0].startswith("#port") and text[-1] == "#end":
        usb = [(int(f[0]), f[1]) for f in
               (line.split("\t", 1) for line in text if line and not line.startswith("#"))]

for p in timeline:
    phase, start, end = p["phase"], p["start"], p["end"]
    kind = kind_of(phase)
    span = (end - start) / 1000
    if usb is None:
        row(f"{phase} usb", "FAIL", "usb_events.tsv missing or cut short: unknown")
    else:
        inside = [u for u in usb if start - USB_BEFORE <= u[0] <= end]
        drops = sum(1 for _, text in inside if text.startswith("USB disconnect"))
        row(f"{phase} usb", "FAIL" if inside else "pass",
            f"{drops} disconnects, {len(inside)} kernel lines in the phase or the {USB_BEFORE // 1000} s before")
    # The app's own state after the phase.
    if kind != "closed":
        r = reports.get(phase)
        if r is None:
            row(f"{phase} report", "FAIL", "no report from the app")
        else:
            want = {"signedIn": True}
            if kind in ("none", "beacon"):
                want.update(liveSetting=False, live=False)
            elif kind == "waiting":
                want.update(liveSetting=True, awaitingApproval=True)
            elif kind == "live":
                want.update(liveSetting=True, live=True, awaitingApproval=False)
            bad = {k: r.get(k) for k, v in want.items() if r.get(k) != v}
            row(f"{phase} report", "FAIL" if bad else "pass",
                f"wrong {bad} in {r}" if bad else json.dumps(r))
    # The relay, exactly between the phase's start and end.
    a, b = edges.get(f"{phase}-start"), edges.get(f"{phase}-end")
    if not a or not b:
        row(f"{phase} relay", "FAIL", "no phase lines from the main server")
    else:
        up, down = b["up"] - a["up"], b["down"] - a["down"]
        made = b["connections"] - a["connections"]
        if kind in ("none", "beacon", "closed"):
            ok = up == 0 and down == 0 and made == 0
            row(f"{phase} relay", "pass" if ok else "FAIL",
                f"bytes up {up} down {down}, connections made {made}")
        else:
            inside = [(t, c) for t, c in relay if start <= t <= end]
            fewest = min([c["open"] for _, c in inside] + [a["open"], b["open"]])
            gaps, last_t, last_down, steps = [], start, a["down"], 0
            for t, c in inside + [(end, b)]:
                if c["down"] > last_down:
                    steps += 1
                    gaps.append(t - last_t)
                    last_t, last_down = t, c["down"]
            gaps.append(end - last_t)
            worst = max(gaps) / 1000
            most = max([c["open"] for _, c in inside] + [a["open"], b["open"]])
            ok = (made == 0 and fewest == 1 and most == 1 and worst <= 75
                  and steps >= 1 and up == 0)
            row(f"{phase} relay", "pass" if ok else "FAIL",
                f"connections made {made}, open {fewest} to {most}, "
                f"bytes down {down} in {steps} steps, longest silence "
                f"{worst:.0f} s, bytes up {up}")
    # The planned times kept.
    for edge, planned in (("start", start), ("end", end)):
        got = edge_ms.get(f"{phase}-{edge}")
        late = None if got is None else (got - planned) / 1000
        row(f"{phase} {edge} time", "pass" if late is not None and abs(late) <= 2
            else "FAIL", f"phase line {late} s from plan")
    # Energy, from the trace between start and end.
    if offset is None or len(series) != 24:
        row(f"{phase} energy", "FAIL", f"{len(series)} rails in the trace, not 24")
    else:
        b0, b1 = start - offset, end - offset
        parts, worst_gap, missing = [], 0, []
        for k in sorted(series):
            pts = series[k]
            # From the last reading at or before start to the first at or
            # after end: an edge gap spreads energy across the boundary.
            ts = [t for t, _ in pts]
            before = [t for t in ts if t <= b0]
            after = [t for t in ts if t >= b1]
            if not before or not after:
                missing.append(k)
                continue
            inside = [t for t in ts if before[-1] <= t <= after[0]]
            gaps = [y - x for x, y in zip(inside, inside[1:])]
            worst_gap = max([worst_gap] + gaps)
            e0, e1 = at(pts, b0), at(pts, b1)
            if e0 is None or e1 is None:
                missing.append(k)
                continue
            parts.append(f"{k} {(e1 - e0) / 1e6:.3f} J {(e1 - e0) / (b1 - b0):.3f} mW")
        ok = not missing and worst_gap <= 2000
        row(f"{phase} trace", "pass" if ok else "FAIL",
            f"rails not covering the phase: {missing}; longest gap {worst_gap} ms")
        if parts:
            row(f"{phase} energy", "info", "; ".join(parts))
    na = wifi_by_uid(out / f"{phase}-start.netstats.txt")
    nb = wifi_by_uid(out / f"{phase}-end.netstats.txt")
    if not na or not nb:
        row(f"{phase} netstats", "FAIL", "no UID stats parsed")
        continue
    zero = [0, 0, 0, 0]
    mine = [y - x for x, y in zip(na.get(uid, zero), nb.get(uid, zero))]
    # none and closed: the app sends and gets nothing at all, on any port
    # or host (from 10 s before start to just after end).
    quiet = kind in ("none", "closed")
    row(f"{phase} app wifi",
        ("pass" if mine[0] + mine[2] == 0 else "FAIL") if quiet else "info",
        f"down {mine[0]} B / {mine[1]} packets, up {mine[2]} B / {mine[3]} packets")
    others = sum(nb[u][0] + nb[u][2] - na.get(u, zero)[0] - na.get(u, zero)[2]
                 for u in nb if u != uid)
    row(f"{phase} other wifi", "info", f"{others} B by every other uid")
    if kind == "beacon":
        r = reports.get(phase) or {}
        every = r.get("beaconSeconds") or BEACON_SECONDS
        want = int(span // every) - 1
        sent = sum(1 for t in beacons if start <= t <= end)
        got = r.get("beaconsInPhase", 0)
        opened = r.get("beaconOpened")
        ok = (sent >= want and got >= sent - 1 and opened is not None
              and opened < start)
        row(f"{phase} beacons", "pass" if ok else "FAIL",
            f"{sent} sent in the phase (want {want}), {got} received in it, "
            f"opened {None if opened is None else (opened - start) / 1000} s from start")

row("done", "FAIL" if failed else "pass", f"{len(timeline)} phases checked")
sys.exit(1 if failed else 0)
