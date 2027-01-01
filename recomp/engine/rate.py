"""rate.py STATE.rss [...] [SECONDS=8] -- real speed at saved states, one after the other: ms per present by the wall clock (16.67 = full speed)"""
import os, subprocess, sys, time
secs = next((float(a[8:]) for a in sys.argv[1:] if a.startswith('SECONDS=')), 8)
def now():
    for _ in range(50):
        try: return int(open('run/rate/pos.txt').read().split()[0])
        except (OSError, ValueError, IndexError): time.sleep(.01)
    return 0
for s in [a for a in sys.argv[1:] if a.endswith('.rss')]:
    p = subprocess.Popen([sys.executable, 'walk.py', s, 'rate', 'wait %d' % (secs + 9), str(int(secs + 9))], stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    time.sleep(5); out = []; n = now()
    while now() == n: time.sleep(.002)                       # pos.txt is written every few presents: start and stop on a fresh one
    n0 = now(); t0 = time.perf_counter(); last, tl = n0, t0
    while tl - t0 < secs:
        n = now(); t = time.perf_counter()
        if n != last:
            out.append(((t - tl) * 1000 / (n - last), last, n)); last, tl = n, t
        elif t - tl > 3: break
        time.sleep(.002)
    print('%-22s %.2f ms per present over %d presents, slowest stretch %.1f%s' % (s, (tl - t0) * 1000 / max(last - n0, 1), last - n0, max(out or [(0, 0, 0)])[0], ''.join('; %.0f ms at %d-%d' % (m * (b - a), a, b) for m, a, b in out if m > 30)), flush=True)
    p.wait()
