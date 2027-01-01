"""steps.py STATE... -- story variables of each state: 1 (event waiting), 17, 35, 37 (day), 73, 18 and the clock-like 36/38"""
import sys
from objs import load
for f in sys.argv[1:]:
    d,w,F=load(f); a=w(0x37f9b4)+0x410
    print('%-24s'%f[4:],' '.join('v%d=%x'%(i,w(a+4*i)) for i in (1,17,18,35,36,37,38,73,74)))
