"""vifchain.py STATE.rss ADDRESS [WORD=VALUE...] -- a VIF1 DMA chain in main memory: tags and VIF codes"""
import sys
from objs import load
d,w0,F=load(sys.argv[1]); P=dict((int(x,16) for x in p.split('=')) for p in sys.argv[3:]); w=lambda x:P.get(x,w0(x)); a=int(sys.argv[2],16); data=[]; n=0; ret=[]
while n<200:
    t=w(a); adr=w(a+4)&0x7fffffff; q=t&0xffff; k=t>>28&7; name=['refe','cnt','next','ref','refs','call','ret','end'][k]
    src=a+16 if k in(1,2,5,6,7) else adr
    print('%x %-4s qwc %x addr %x'%(a,name,q,adr)); data.append((src,q)); n+=1
    if k in(0,7): break
    if k==1: a=a+16+q*16
    elif k==2: a=adr
    elif k in(3,4): a+=16
    elif k==5: ret.append(a+16+q*16); a=adr
    elif k==6: a=ret.pop() if ret else 0
W=[(s+4*i) for s,q in data for i in range(q*4)]; i=0
while i<len(W):
    v=w(W[i]); c=v>>24&0x7f; num=v>>16&0xff; imm=v&0xffff; at=W[i]; i+=1
    if c==0: continue
    if c>=0x60:
        vn=c>>2&3; vl=c&3; cl=cycle if 'cycle' in globals() else (1,1); nn=num or 256; bits=(32>>vl)*(vn+1) if vl<3 else 16
        i+=(nn*bits+31)//32; print('  %x UNPACK V%d-%d num %d to %x%s%s'%(at,vn+1,32>>vl if vl<3 else 5,nn,imm&0x3ff,' +TOPS' if imm&0x8000 else '',' unsigned' if imm&0x4000 else ''))
    elif c==0x4a: print('  %x MPG num %d to %x'%(at,num or 256,imm)); i+=2*(num or 256)
    elif c in(0x50,0x51): print('  %x DIRECT %x'%(at,imm)); i+=4*(imm or 65536)
    elif c==0x30 or c==0x31: print('  %x %s'%(at,'STROW' if c==0x30 else 'STCOL')); i+=4
    elif c==0x20: print('  %x STMASK %08x'%(at,w(W[i]))); i+=1
    else:
        nm={1:'STCYCL',2:'OFFSET',3:'BASE',4:'ITOP',5:'STMOD',6:'MSKPATH3',7:'MARK',0x10:'FLUSHE',0x11:'FLUSH',0x13:'FLUSHA',0x14:'MSCAL',0x15:'MSCALF',0x17:'MSCNT'}.get(c,'?%02x'%c)
        if c==1: cycle=(imm&255,imm>>8)
        print('  %x %s %x'%(at,nm,imm)); 
        if nm[0]=='?': print('stop'); break
