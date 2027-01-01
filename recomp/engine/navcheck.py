"""navcheck.py ROOM... -- is there a way between every two doors of these rooms (hex)? prints the missing ones"""
import sys,struct,glob,nav,doors
from rooms import file_of
import re
def spots(room):
    b=open(glob.glob(nav.R+'%04d_*/000*_RLF2.bin'%file_of(room))[0],'rb').read(); T=nav.floor(room); o={}
    for t in T:
        if t[2] and 0<(t[2]&0xff)<100: o.setdefault(t[2]&0xff,tuple(sum(v[i] for v in t[0])/3 for i in range(3)))
    return o
for r in sys.argv[1:]:
    r=int(r,16); s=spots(r); bad=[(a,b) for a in s for b in s if a<b and not nav.way(r,s[a],s[b])[0]]; print('%x: %d doors, no way: %s'%(r,len(s),bad))
