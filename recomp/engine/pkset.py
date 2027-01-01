"""pkset.py FLAG [STATE...] -- command 14 (set/add/subtract) on a flag or packed flag number that contains FLAG, in all scripts on the disc and in saved memory"""
import glob,os,sys
import numpy as np
from concurrent.futures import ThreadPoolExecutor
F=int(sys.argv[1],16); OPS=['=','+=','-=','*=','/=','%=','&=','|=']
def hits(b):
    r=[]; c=np.flatnonzero((b[:-3]&0xffff)==0x314)
    for i in c:
        k=int(b[i+1]); x=int(b[i+2]); n=(x>>16&255)+1
        if (k>>4&15)==0 and x>>24==0 and n<=16 and (x&0xffff)<=F<(x&0xffff)+n: r.append((int(i)*4,'%x*%d %s %x (kind %x)'%(x&0xffff,n,OPS[k&7],int(b[i+3]),k>>8&15)))
    return r
fs=[f for f in glob.glob('path/to/extracted/**/*',recursive=True) if f.endswith('.bin') and '_raw' not in f and 16<os.path.getsize(f)<8<<20]
def one(f): return f,hits(np.fromfile(f,'<u4'))
with ThreadPoolExecutor(8) as p:
    for f,r in p.map(one,fs):
        for a,t in r: print(f.replace('\\','/')[33:],'%x'%a,t)
print(len(fs),'files')
from objs import load
for s in sys.argv[2:]:
    d,w,_=load(s)
    for a,t in hits(np.frombuffer(d[:len(d)&~3],'<u4')): print(s[4:],'%x'%a,t)
