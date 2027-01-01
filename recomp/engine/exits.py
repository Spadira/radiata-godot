"""exits.py STATE AREA,AREA[,...] [WINDOW] -- places in main memory where all these area numbers stand close together (as number, number-2000, or disc file number)"""
import sys,os,glob,struct
import numpy as np
from objs import load
R='path/to/extracted/kods/'
d,w,F=load(sys.argv[1]); want=[int(x,16) for x in sys.argv[2].split(',')]; win=int(sys.argv[3]) if len(sys.argv)>3 else 256
file={}
for k in glob.glob(R+'0[2-6]*'):
    s=k+'/0001_slz3_kods/0000_bin.bin'
    if os.path.exists(s):
        b=open(s,'rb').read(); W=np.frombuffer(b[:len(b)&~3],'<u4'); i=np.flatnonzero(W==0xf10)
        if len(i) and i[0]+2<len(W): file.setdefault(int(W[i[0]+2]),int(os.path.basename(k)[:4]))
mem=bytes(d[:0x2000000]) if len(d)>=0x2000000 else bytes(d)
H=np.frombuffer(mem[:len(mem)&~1],'<u2')
for name,vals in (('number',want),('minus 2000',[v-2000 for v in want]),('file',[file.get(v,-1) for v in want])):
    pos=[np.flatnonzero(H==v)*2 for v in vals]
    if any(len(p)==0 for p in pos): print(name,'missing',[len(p) for p in pos]); continue
    n=0; first=min(pos,key=len)
    for p in first:
        if all(np.any(np.abs(q-p)<=win) for q in pos):
            n+=1
            if n<=12: print(name,'%x:'%p,' '.join('%x'%x for x in H[max(0,p//2-10):p//2+22]))
    print(name,vals,'hits',n)
