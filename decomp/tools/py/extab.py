"""Print a function's C++ exception table from the retail ELF: python tools/py/extab.py ADDR...  (see docs/hand-match.md 371)"""
import sys,struct
import os; sys.path.insert(0, os.path.dirname(os.path.abspath(__file__))); import rs
base,data,name=rs.images()[0]
def w(a): return struct.unpack_from('<I',data,a-base)[0]
# find index table bounds: scan for entries (addr,size,ptr) around 0x16b99c
def entry(a): return w(a),w(a+4),w(a+8)
a=0x16b99c
while True:
    f,s,p=entry(a-12)
    if 0x100000<=f<0x420000 and s<0x100000 and f%4==0: a-=12
    else: break
start=a; ents=[]
while True:
    f,s,p=entry(a)
    if 0x100000<=f<0x420000 and s<0x100000 and f%4==0: ents.append((f,s,p)); a+=12
    else: break
print('index',hex(start),hex(a),len(ents))
ptrs=sorted(set(p for f,s,p in ents if not s&1))
import bisect
def tab(p):
    i=bisect.bisect_right(ptrs,p); e=ptrs[i] if i<len(ptrs) else p+64
    return data[p-base:min(e,p+256)-base]
if __name__=='__main__':
    for x in sys.argv[1:]:
        t=int(x,16)
        for f,s,p in ents:
            if f==t: print('%08x size %x extab %x: %s'%(f,s,p,'direct' if s&1 else tab(p).hex(' ',4)))
