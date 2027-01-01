"""vars.py STATE STATE... -- game variables ([0x37f9b4]+0x410) and flags ([0x37f850+0x164]+0x10) that differ between states"""
import sys
from objs import load
V=[];G=[]
for f in sys.argv[1:]:
    d,w,F=load(f); a=w(0x37f9b4)+0x410; t=w(0x37f850+0x164)+0x10
    V.append([w(a+4*i) for i in range(256)]); G.append([w(t+4*(b>>5))>>(b&31)&1 for b in range(4096)])
for i in range(256):
    r=[v[i] for v in V]
    if len(set(r))>1: print('var %3d'%i,' '.join('%x'%x for x in r))
for b in range(4096):
    r=[g[b] for g in G]
    if len(set(r))>1: print('flag %4x'%b,*r)
