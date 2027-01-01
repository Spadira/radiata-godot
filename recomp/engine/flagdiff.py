"""flagdiff.py STATE STATE -- words that differ in the two heap blocks holding the story flags and the variables, with the changed bits as flag numbers"""
import sys
from objs import load
A=load(sys.argv[1]); B=load(sys.argv[2])
for name,p in (('flags',lambda w:w(0x37f850+0x164)),('vars',lambda w:w(0x37f9b4))):
    a,b=p(A[1]),p(B[1]); h=a
    while A[1](h,0x1c)!=0x4d655279 and h>a-0x40000: h-=4
    n=A[1](h); print(name,'at %x / %x, block %x size %x'%(a,b,h,n))
    for o in range(0,max(0,h+n-a),4):
        x,y=A[1](a,o),B[1](b,o)
        if x!=y: print('  +%x: %08x -> %08x'%(o,x,y),' '.join('%x%s'%((o-0x10)*8+k,'+' if y>>k&1 else '-') for k in range(32) if (x^y)>>k&1) if name=='flags' else '')
