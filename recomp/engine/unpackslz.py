"""unpackslz.py FILE OUTDIR -- unpacks every SLZ type 3 block inside a file into OUTDIR/NNNN_offset.bin (for the two containers the disc unpacker left packed: slz/0182 and kods/0197/0009, both full of scripts)"""
import sys,os,struct
def unpack(d,p):
    o=[]; bits=0; n=1; h=lambda:struct.unpack_from('<H',d,p)[0]
    while 1:
        n-=1
        if n==0: bits=h(); n=16; p+=2
        else: bits>>=1
        t=h(); p+=2
        if bits&1: o.append(t); continue
        dist=t&0xfff
        if dist==0: return struct.pack('<%dH'%len(o),*o)
        for _ in range((t>>12)+2): o.append(o[len(o)-dist])
if __name__=='__main__':
    D=open(sys.argv[1],'rb').read(); os.makedirs(sys.argv[2],exist_ok=True); i=-1; k=ok=0
    while (i:=D.find(b'SLZ\x03',i+1))>=0:
        n=struct.unpack_from('<I',D,i+8)[0]
        try: r=unpack(D,i+16)
        except Exception as e: print(k,'%x'%i,repr(e)[:80]); k+=1; continue
        ok+=len(r)==n; open('%s/%04d_%x.bin'%(sys.argv[2],k,i),'wb').write(r); k+=1
    print(k,'blocks,',ok,'with the length their header says')
