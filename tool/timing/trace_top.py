# Self time of each named event on the UI thread of a scale-test trace
# (integration_test/patient_list_scale_test.dart, SCALE_TRACE=true):
#   python3 tool/timing/trace_top.py build/integration_response_data.json
import json, sys, collections
d = json.load(open(sys.argv[1]))
tl = d['first_open']
ev = tl['traceEvents']
# find UI thread: thread with most 'Build' / 'BUILD' events
cnt = collections.Counter(e.get('tid') for e in ev if e.get('name') in ('BUILD','Build','LAYOUT','Layout','Frame','Animator::BeginFrame'))
print('threads', cnt.most_common(3), flush=True)
tid = cnt.most_common(1)[0][0]
es = sorted([e for e in ev if e.get('tid') == tid and e.get('ph') in ('B','E','X')], key=lambda e: (e['ts'], 0 if e['ph']=='E' else 1))
stack = []; self_t = collections.Counter(); total = collections.Counter(); n = collections.Counter()
for e in es:
    if e['ph'] == 'X':
        total[e['name']] += e.get('dur', 0); n[e['name']] += 1; continue
    if e['ph'] == 'B':
        stack.append([e['name'], e['ts'], 0])
    else:
        if not stack: continue
        name, ts, child = stack.pop()
        dur = e['ts'] - ts
        total[name] += dur; self_t[name] += dur - child; n[name] += 1
        if stack: stack[-1][2] += dur
print('TOP SELF (ms)', flush=True)
for k, v in self_t.most_common(30): print(f'{v/1000:8.1f}  n={n[k]:5d}  total={total[k]/1000:8.1f}  {k}', flush=True)
print('TOP TOTAL (ms)', flush=True)
for k, v in total.most_common(25): print(f'{v/1000:8.1f}  n={n[k]:5d}  {k}', flush=True)
