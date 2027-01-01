"""scripts.py STATE.rss [...] -- the running scripts (slot, kind, id, where), the lock flags 0x37b/0x37c and the words around each read pointer"""
import sys
from objs import load
for f in sys.argv[1:]:
    d,w,F=load(f); s=w(0x37fe68); t=w(0x37f850+0x164); fl=lambda b: w(t,0x10+4*(b>>5))>>(b&31)&1
    print(f,'flags',{hex(b):fl(b) for b in (0x37b,0x37c,0x3e8,0x3e9)},'at save spot var1 %d var73 %d var18 %d'%tuple(w(w(0x37f9b4),0x410+4*i) for i in (1,73,18)))
    for i in range(0x30):
        e=s+i*0xe0; pc=w(e,0xc)
        if pc:
            print('  slot %2d kind %x id %x actor %x/%x script %x +%x time %.2f'%(i,w(e)&15,w(e,4),w(e,0x10)&0xffff,w(e,0x10)>>16,w(e,8),pc-w(e,8),F(e+0x28,1)[0]),'waits',[('%x'%w(e,0x80+12*k),'%x'%w(e,0x84+12*k),'%x'%w(e,0x88+12*k)) for k in range(8) if w(e,0x80+12*k)&0xff])
            print('      before',' '.join('%x'%w(pc-4*k) for k in range(12,0,-1)),'| next',' '.join('%x'%w(pc+4*k) for k in range(8)))
