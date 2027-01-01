"""mapid.py -- static memory cells that identify the loaded area: value differs per area and follows the disc file number"""
import re,glob,os,numpy as np
from concurrent.futures import ThreadPoolExecutor
R='path/to/extracted/kods/'
file={}
for k in glob.glob(R+'0[2-6]*'):
    s=k+'/0001_slz3_kods/0000_bin.bin'
    if os.path.exists(s):
        b=open(s,'rb').read(); W=np.frombuffer(b[:len(b)&~3],'<u4'); i=np.flatnonzero(W==0xf10)
        if len(i) and i[0]+2<len(W): file.setdefault(int(W[i[0]+2]),[]).append(int(os.path.basename(k)[:4]))
rows=[l.split() for l in open('run/areas.txt').read().replace('\r','').splitlines() if l.strip()]
rows=[(int(a,16),f) for a,f in rows if int(a,16)>=0x7d0 and len(file.get(int(a,16),[]))==1]
LO,HI=0x1a0000,0x760000
def rd(r):
    with open(r[1],'rb') as h: h.seek(0x1c+LO); return np.frombuffer(h.read(HI-LO),'<u2').astype(np.int32)
with ThreadPoolExecutor(6) as p: M=np.stack(list(p.map(rd,rows)))
fn=np.array([file[a][0] for a,_ in rows]); ar=np.array([a for a,_ in rows]); print(len(rows),'areas')
S=np.sort(M,0); distinct=(np.diff(S,axis=0)!=0).sum(0)+1
def report(t,ok):
    for i in np.flatnonzero(ok)[:15]: print(t,'%x'%(LO+2*i),[('%x'%a,'%x'%v) for a,v in zip(ar,M[:,i])][:9])
    print(t,int(ok.sum()))
for t,b in (('value-file',fn),('value-area',ar)):
    D=M-b[:,None]; med=np.median(D,0); report(t,((D==med).mean(0)>0.8))
r=np.argsort(np.argsort(fn)); C=M-M.mean(0); f=fn-fn.mean(); cor=(C*f[:,None]).sum(0)/np.sqrt((C**2).sum(0)*(f**2).sum()+1e-9)
report('follows file',(abs(cor)>0.97)&(distinct>len(rows)*0.8))
report('all distinct, small',(distinct>=len(rows)-1)&(M.max(0)<0x1000)&(M.min(0)>0))
