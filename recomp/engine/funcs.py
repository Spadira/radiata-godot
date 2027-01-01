"""funcs.py STATE LO HI -- functions (by prologue) in a saved state with the calls each one makes"""
import sys
from objs import load
d,w,F=load(sys.argv[1]); lo,hi=int(sys.argv[2],16),int(sys.argv[3],16); cur=None; out={}
for a in range(lo,hi,4):
    v=w(a)
    if v>>16==0x27bd and v&0x8000: cur=a; out[a]=[]
    if v>>26==3 and cur: out[cur].append('%x'%((v&0x3ffffff)<<2))
for a,c in out.items(): print('%x:'%a,' '.join(c)[:230])
