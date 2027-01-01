"""whocalls.py SCENE[,SCENE] [STATE] -- every script on the disc (rooms, story packs, raw blocks) that starts a scene, with the entry number and all flag conditions around it (* = holds/on in STATE)"""
import sys,glob,struct,os
from rooms import room_of
T=[int(x,16) for x in sys.argv[1].split(',')]; on=lambda n:0
if len(sys.argv)>2:
    from objs import load
    d,w,F=load(sys.argv[2]); b0=w(0x37f850+0x164)+0x10; on=lambda n:w(b0+4*(n>>5))>>(n&31)&1
fs=[('room',f) for f in sorted(glob.glob('path/to/extracted/kods/[01]*/0001_slz3_kods/00*_bin.bin'))]+[('pack',f) for f in sorted(glob.glob('run/storypack/*.bin'))]+[('raw',f) for f in sorted(glob.glob('run/rawpack/*.bin'))]
for kind,f in fs:
    b=open(f,'rb').read(); W=struct.unpack('<%dI'%(len(b)//4),b[:len(b)&~3])
    for k,x in enumerate(W):
        if x in T and k>3 and W[k-1]&0x7fff00ff in(0x106,0x6) or x in T and k>3 and W[k-1]&0xff==6 and 0<(W[k-1]>>8&255)<8:
            a=k
            while a>0 and W[a]!=0x1445645: a-=1
            c=[]; i=a+3
            while i<k:
                h=W[i]; n=h>>8&255
                if h in(0xf,0x8000000f) or n>70 or h&255>0x90: i+=1; continue
                if h&255==2 and n==3 and i+4+(W[i+1]&0xffff)>k and W[i+1]>>24&127==1: v=W[i+2]; c.append('%x%s%x%s'%(v,'=' if W[i+1]>>31 else '!=',W[i+3],'*' if v<0x1800 and on(v)==(W[i+3]==1)==(W[i+1]>>31) else ''))
                i+=1+n
            e=W[k+2] if W[k+1]&0x7fffffff==0x104 else '-'
            g=os.path.basename(f)
            if kind=='room': n=int(f.replace('\\','/').split('/')[-3][:4]); g='%x file %d.%d'%(room_of(n),n,int(g[:4]))
            print('scene %x entry %s: %s %s  if %s'%(x,e,kind,g,' '.join(c)))
