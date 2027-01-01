"""played.py STATE [STATE...] -- which story scenes were played: for every scene pack the flags that only this pack sets, and whether they are on in any of the given states; plus the order in the story directory"""
import sys,glob,os
import numpy as np
from objs import load
st=[]
for p in sys.argv[1:]:
    d,w,F=load(p); b=w(0x37f850+0x164)+0x10; st.append([w(b+4*k) for k in range(0x200)])
T=[w(0x682210+4*k)+1113661 for k in range(813)]; first={}
for i,x in enumerate(T): first.setdefault(x,i)
S={}
for p in glob.glob('run/storypack/*.bin'):
    a=int(os.path.basename(p).split('_')[0]); V=np.fromfile(p,'<u4')
    for i in np.flatnonzero((V[:-1]&0x7fffffff)==0x110):
        v=int(V[i+1])
        if v>>16==1: S.setdefault(v&0xffff,set()).add(a)
P={}
for f,a in S.items():
    if len(a)==1 and f<0x4000: P.setdefault(next(iter(a)),[]).append(f)
for a in sorted(first,key=first.get):
    fl=sorted(P.get(a,[])); on=[f for f in fl if any(s[f>>5]>>(f&31)&1 for s in st)]
    print('scene %x pack %d: %d of %d own flags on  %s'%(first[a],a,len(on),len(fl),' '.join('%x'%f for f in on[:8])))
