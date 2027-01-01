"""irx.py FROM TO [MODULE] -- prints a range of a disassembled driver module (run/iop/NN.dis), three columns"""
import re, sys
a, b = (int(x, 16) for x in sys.argv[1:3]); on = 0; out = []
for l in open('run/iop/%s.dis' % (sys.argv[3] if len(sys.argv) > 3 else '06')).read().splitlines():
    m = re.match(r'\s*([0-9a-f]+)  ', l)
    if m: on = a <= int(m[1], 16) <= b
    if on and l.strip(): out.append(l.strip()[:46])
for i in range(0, len(out), 4): print(' | '.join('%-40s' % x for x in out[i:i + 4]))
