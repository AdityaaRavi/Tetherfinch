"""Summarize the two timing logs, without storing camera images."""
import math
from pathlib import Path
from statistics import median, mean
from collections import defaultdict

def stats(name, a):
    print(f'{name:20s} n={len(a):3d}  mean={mean(a):5.2f}  median={median(a):5.2f}  p95={sorted(a)[math.ceil(.95*len(a))-1]:5.2f} ms')

def rows(path, prefix):
    lines = Path(path).read_text().splitlines()
    assert lines[-1].startswith('Done '), 'Incomplete run'
    return [list(map(float,line.split()[1:])) for line in lines if line.startswith(prefix+' ')]

pairs = rows('build/paired.log','pair')
assert len(pairs) == 360
for i, name in enumerate(['interval','decode','neutral','daylight','evening'],1):
    stats(name,[row[i] for row in pairs])
for i in [4,5]:
    stats('paired extra '+str(i-3),[row[i]-row[3] for row in pairs])
print('Stream fps',1000/mean(row[1] for row in pairs))
print('Over budget',sum(row[2]+row[5]>1000/30 for row in pairs))

groups = defaultdict(list)
for step,mode,t,raw,rendered,cost in rows('build/optical.log','step'):
    if step < 36: groups[step].append((mode,t,rendered))
assert len(groups) == 36
result = defaultdict(list)
for step, samples in groups.items():
    # First midpoint crossing to the new peak before autoexposure settles.
    sign = 1 if step%2 == 0 else -1
    base = samples[0][2]
    peak = max((x-base)*sign for _,t,x in samples if t < 350)
    if peak < 35:
        print('Rejected low-contrast step',step)
        continue
    mode,t,_ = next(r for r in samples if (r[2]-base)*sign >= peak/2)
    result[mode].append(t)
for mode, times in result.items():
    stats('optical '+('neutral' if not mode else 'evening'),times)
