"""slz3.py STATE.rss ADDR -- unpack an "SLZ" type 3 block (16-bit units, func_0012A440) from a save state and print its start"""
import sys,struct; from objs import load
d,w,F=load(sys.argv[1]); a=int(sys.argv[2],16)
def unpack(p):
    o=[]; bits=0; n=1; h=lambda: struct.unpack_from('<H',d,p)[0]
    while 1:
        n-=1
        if n==0: bits=h(); n=16; p+=2
        else: bits>>=1
        t=h()
        if bits&1: o.append(t); p+=2; continue
        dist=t&0xfff
        if dist==0: return b''.join(struct.pack('<H',x) for x in o)
        k=(t>>12)+2
        if dist<0x12: 
            for i in range(k): o.append(o[len(o)-dist])
        else: s=len(o)-dist; o+=o[s:s+k]
        p+=2
if __name__=='__main__':
    b=unpack(a+16); print('size %x, header says %x'%(len(b),w(a+8)),' '.join('%08x'%x for x in struct.unpack('<16I',b[:64])))
