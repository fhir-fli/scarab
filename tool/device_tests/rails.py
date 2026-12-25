"""The phone's power-rail energy from a short Perfetto trace.

python3 -I rails.py TRACE.pftrace [--series]

Prints one row per rail: name, subsystem, the last energy reading (uWs,
cumulative since boot) and its timestamp (ms, the phone's boot-time
clock). With --series, every reading instead: timestamp, name, subsystem,
energy, in time order. Reads only what it needs
of the trace's protobuf (perfetto protos: Trace.packet = 1;
TracePacket.power_rails = 40; PowerRails.rail_descriptor = 1 with index 1,
rail_name 2, subsys_name 3; PowerRails.energy_data = 2 with index 1,
timestamp_ms 2, energy 3). Exit 1 when no rail was found.
"""

import sys


def varint(b, i):
    n = s = 0
    while True:
        c = b[i]
        i += 1
        n |= (c & 0x7F) << s
        s += 7
        if c < 0x80:
            return n, i


def fields(b):
    i = 0
    while i < len(b):
        key, i = varint(b, i)
        num, wt = key >> 3, key & 7
        if wt == 0:
            v, i = varint(b, i)
        elif wt == 1:
            v, i = b[i:i + 8], i + 8
        elif wt == 2:
            n, i = varint(b, i)
            v, i = b[i:i + n], i + n
        elif wt == 5:
            v, i = b[i:i + 4], i + 4
        else:
            raise ValueError(f"wire type {wt}")
        yield num, v


data = open(sys.argv[1], "rb").read()
series = "--series" in sys.argv[2:]
names = {}
last = {}
every = []
for num, packet in fields(data):
    if num != 1:
        continue
    for pnum, rails in fields(packet):
        if pnum != 40:
            continue
        for rnum, v in fields(rails):
            if rnum not in (1, 2) or not isinstance(v, bytes):
                continue
            f = dict()
            for k, x in fields(v):
                f[k] = x
            if rnum == 1:
                names[f.get(1, 0)] = (f.get(2, b"").decode(), f.get(3, b"").decode())
            elif rnum == 2:
                idx = f.get(1, 0)
                ts, e = f.get(2, 0), f.get(3, 0)
                every.append((ts, idx, e))
                if idx not in last or ts >= last[idx][0]:
                    last[idx] = (ts, e)
if series:
    for ts, idx, e in sorted(every):
        name, sub = names.get(idx, (str(idx), "?"))
        print(f"{ts}\t{name}\t{sub}\t{e}", flush=True)
    sys.exit(0 if every else 1)
for idx in sorted(last):
    name, sub = names.get(idx, (str(idx), "?"))
    print(f"{name}\t{sub}\t{last[idx][1]}\t{last[idx][0]}", flush=True)
sys.exit(0 if last else 1)
