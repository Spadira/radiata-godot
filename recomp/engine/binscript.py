"""binscript.py STATE FILE [WORDS] -- decodes one script file of the unpacked disc, flags with their value in STATE"""
import sys,struct
from objs import load
d,w,F=load(sys.argv[1]); D=open(sys.argv[2],'rb').read(); N=int(sys.argv[3]) if len(sys.argv)>3 else 120
W=struct.unpack('<%dI'%(len(D)//4),D[:len(D)//4*4]); b=w(0x37f850+0x164)+0x10; fl=lambda n:w(b+4*(n>>5))>>(n&31)&1
print(len(W),'words; head',' '.join('%x'%x for x in W[:4])); k=next((j for j in range(8) if W[j]==0x1445645),-3); i=k+3
while i<min(N,len(W)):
    h=W[i]; n=h>>8&255; op=h&255; a=W[i+1:i+1+n]; s=' '.join('%x'%x for x in a)
    if op==2 and n==3 and a[0]>>24&127==1: s='flag %x %s %x -> skip %x  {now %d}'%(a[1]&0xffff,'NOT' if a[0]>>31 else 'is',a[2],a[0]&0xffff,fl(a[1]&0x1fff))
    elif op==0x10 and n==1: s='%s flag %x'%('SET' if a[0]>>16&1 else 'clear',a[0]&0xffff)
    print('%4d %s%02x.%d %s'%(i,'*' if h>>31 else ' ',op,n,s[:110])); i+=1+n
