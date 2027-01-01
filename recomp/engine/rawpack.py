"""rawpack.py unpack | FLAG[,FLAG] -- the 478 script blocks that lie uncompressed on the disc (LBA 1113379 on; no unpacker had opened them): 'unpack' writes them once to run/rawpack/LBA_offset.bin; otherwise every command that waits for, tests, sets or clears the flags"""
import sys,os,glob,struct,re,mmap
OUT='run/rawpack'
if sys.argv[1]=='unpack':
    f=open(os.environ['RADIATA_ISO'],'rb'); m=mmap.mmap(f.fileno(),0,access=mmap.ACCESS_READ); os.makedirs(OUT,exist_ok=True)
    P=[k.start() for k in re.finditer(rb'Kods',m) if k.start()%4==0]; n=0
    for i,p in enumerate(P):
        if m[p+16:p+20]!=b'\x45\x56\x44\x01' and m[p+24:p+28]!=b'\x45\x56\x44\x01': continue
        e=min(P[i+1] if i+1<len(P) else p+65536,p+65536); open('%s/%d_%x.bin'%(OUT,p//2048,p%2048),'wb').write(m[p:e]); n+=1
    print(n,'blocks'); sys.exit()
fl=[int(x,16) for x in sys.argv[1].split(',')]
for p in sorted(glob.glob(OUT+'/*.bin')):
    b=open(p,'rb').read(); W=struct.unpack('<%dI'%(len(b)//4),b[:len(b)&~3])
    for i,x in enumerate(W[1:],1):
        if x&0xfff in fl or x&0xffff in fl:
            v=x&0xffff; k=W[i-1]&0x7fffffff; t='SET' if k==0x110 and x>>16==1 else 'clear' if k==0x110 and x>>16==0 else 'number=%d'%(x>>16) if k==0x110 else 'WAIT' if k&0xff==5 else 'test' if i>1 and W[i-2]&0x7fffffff==0x302 else ''
            if t and v in fl: print('%x %s in %s @%x'%(v,t,os.path.basename(p),i*4))
