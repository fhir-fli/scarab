"""What the held sockets cost, across run_hold_power.sh runs.

python3 -I hold_power_compare.py OUTDIR [OUTDIR ...]

Reads each run's checks.tsv (the "<phase> energy" rows). Within each run,
for each phase kind X (closed, beacon, waiting, live) and each rail, and
for the sum of every rail but the display (its draw depends on what is
shown): X minus the mean of the run's no-connection phases (none and
none2). The two no-connection phases against each other (none - none2)
give the run's own noise: the same condition measured twice.

Across runs, per kind: the mean difference, and its 95% interval from
Student's t with n - 1 degrees of freedom (n = runs). Every number is
printed; the cost of a held socket is stated as the interval's upper
end, in mW and in percent of a Pixel 7's 4355 mAh battery per hour on
screen (at an assumed 3.85 V nominal, which Google's page does not
give). The beacon row is the known load (a message every 10 s), not a
cost. No verdict: whether a bound is small enough is for the reader.
Per-event energy: hold_power_events.py.

A run is left out and named when its checks.tsv is missing, has a FAIL
row, or lacks the final "done" row (cut short).
Tab-separated rows, flushed as written.
"""
import math
import re
import sys
from pathlib import Path

# Two-sided 95% t quantiles, degrees of freedom 1..20 (standard table).
T95 = {1: 12.706, 2: 4.303, 3: 3.182, 4: 2.776, 5: 2.571, 6: 2.447,
       7: 2.365, 8: 2.306, 9: 2.262, 10: 2.228, 11: 2.201, 12: 2.179,
       13: 2.160, 14: 2.145, 15: 2.131, 16: 2.120, 17: 2.110, 18: 2.101,
       19: 2.093, 20: 2.086}
# Battery used by 1 mW held for one hour, in percent: the socket is held
# only while Scarab is on screen (it locks when it leaves the screen,
# lib/app.dart), so cost is per hour on screen, not per day.
PCT_PER_MW_HOUR = 100 / (4355 * 3.85)
ENERGY = re.compile(r"([^;]+?) (-?[0-9.]+) J (-?[0-9.]+) mW")


def say(*cols):
    print("\t".join(str(c) for c in cols), flush=True)


def kind_of(phase):
    return re.sub(r"\d+$", "", phase)


runs = []
for arg in sys.argv[1:]:
    path = Path(arg) / "checks.tsv"
    if not path.exists():
        say("left out", arg, "no checks.tsv")
        continue
    rows = path.read_text().splitlines()
    if any("\tFAIL\t" in r for r in rows):
        say("left out", arg, "a check failed")
        continue
    if not any(r.startswith("done\tpass\t") for r in rows):
        say("left out", arg, "checks.tsv cut short (no done row)")
        continue
    power = {}  # phase -> {rail: mW}
    for r in rows:
        name, verdict, detail = (r.split("\t") + ["", ""])[:3]
        if verdict == "info" and name.endswith(" energy"):
            phase = name[: -len(" energy")]
            power[phase] = {m[1].strip(): float(m[3]) for m in ENERGY.finditer(detail)}
    for p in power.values():
        p["all but display"] = sum(v for k, v in p.items() if not k.startswith("VSYS_PWR_DISPLAY"))
    base = [power[ph] for ph in ("none", "none2") if ph in power]
    if len(base) != 2:
        say("left out", arg, f"{len(base)} no-connection phases, need 2")
        continue
    runs.append((arg, power, base))
say("runs", len(runs))
if not runs:
    sys.exit(1)

rails = sorted(set.intersection(*(set(p) for _, pw, _ in runs for p in pw.values())))
kinds = ["none - none2", "closed", "beacon", "waiting", "live"]
for kind in kinds:
    for rail in rails:
        diffs = []
        for arg, power, base in runs:
            if kind == "none - none2":
                diffs.append(base[0][rail] - base[1][rail])
                continue
            xs = [p for ph, p in power.items() if kind_of(ph) == kind]
            if xs:
                diffs.append(xs[0][rail] - (base[0][rail] + base[1][rail]) / 2)
        if not diffs:
            continue
        n = len(diffs)
        mean = sum(diffs) / n
        if n >= 2 and n - 1 not in T95:
            interval, day = f"{n} runs: past the t table", ""
        elif n >= 2:
            sd = math.sqrt(sum((d - mean) ** 2 for d in diffs) / (n - 1))
            half = T95[n - 1] * sd / math.sqrt(n)
            lo, hi = mean - half, mean + half
            interval = f"{lo:.3f} to {hi:.3f} mW"
            day = ("known load, not a cost" if kind == "beacon" else
                   f"upper end {hi * PCT_PER_MW_HOUR:.3f}% of the battery per hour on screen")
        else:
            interval, day = "one run: no interval", ""
        say(kind, rail, "runs " + " ".join(f"{d:.3f}" for d in diffs),
            f"mean {mean:.3f} mW", interval, day)
