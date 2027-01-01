"""storypack.py FLAG[,FLAG] [STATE] | unpack -- the story packs of the disc (LBA 1113661 to 1124480, never opened by the disc unpacker): cutscenes and chapter scripts. 'unpack' writes them once to run/storypack/LBA_offset.bin; otherwise lists every script that sets, clears or tests the flags"""
import sys,os,glob,struct
from unpackslz import unpack
OUT='run/storypack'
if sys.argv[1]=='unpack':
    iso=open(os.environ['RADIATA_ISO'],'rb'); os.makedirs(OUT,exist_ok=True)
    A=1113661; iso.seek(A*2048); D=iso.read((1124481-A)*2048); i=-1; k=ok=0; head=A
    while (i:=D.find(b'SLZ\x03',i+1))>=0:
        j=D.rfind(b'Kods',0,i)
        while j>=0 and j%2048: j=D.rfind(b'Kods',0,j)
        try: r=unpack(D,i+16)
        except Exception: continue
        n=struct.unpack_from('<I',D,i+8)[0]; k+=1; ok+=len(r)==n
        open('%s/%d_%x.bin'%(OUT,A+j//2048,i-j),'wb').write(r)
    print(k,'blocks,',ok,'with the right length'); sys.exit()
fl=[int(x,16) for x in sys.argv[1].split(',')]
for p in sorted(glob.glob(OUT+'/*.bin')):
    D=open(p,'rb').read()
    W=struct.unpack('<%dI'%(len(D)//4),D[:len(D)//4*4])
    for i in range(len(W)-3):
        if W[i]&0x7fffffff==0x314 and W[i+1]>>4&15==0 and W[i+2]>>24==0:
            x=W[i+2]; n=x>>16&255
            for f in fl:
                if n<16 and (x&0xffff)<=f<=(x&0xffff)+n: print('%x %s (group %x) in %s @%x'%(f,['=','+=','-=','*=','/=','%=','&=','|='][W[i+1]&7]+' %x'%W[i+3],x,os.path.basename(p),i*4))
    for f in fl:
        for v in [f]+[f|k<<16 for k in range(1,16)]:
            i=D.find(struct.pack('<I',v))
            while i>=0:
                if i%4==0 and i>=8:
                    a,c=struct.unpack_from('<II',D,i-8); k=c&0x7fffffff; t='SET' if k==0x110 and v>>16 else 'clear' if k==0x110 else 'test' if a&0x7fffffff==0x302 else 'timed/other' if k in(0x205,0x105) else ''
                    if t: print('%x %s in %s @%x  (%x %x)'%(f,t,os.path.basename(p),i,a,c))
                i=D.find(struct.pack('<I',v),i+1)
