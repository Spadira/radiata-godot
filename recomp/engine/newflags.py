"""newflags.py OLD NEW -- story flags that changed between two states"""
import sys
from objs import load
def bits(s):
    d,w,F=load(s); b=w(0x37f850+0x164)+0x10
    return [w(b+4*i) for i in range(0x1380>>5)]
A,B=bits(sys.argv[1]),bits(sys.argv[2])
c=[(i*32+k,B[i]>>k&1) for i in range(len(A)) for k in range(32) if (A[i]^B[i])>>k&1]
print('on :',','.join('%x'%n for n,v in c if v)); print('off:',','.join('%x'%n for n,v in c if not v))
