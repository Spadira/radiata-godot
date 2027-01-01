"""scr.py STATE ADDR [WORDS] -- a script's commands: command number, argument words (text shown when it reads as letters)"""
import sys
from objs import load
d,w,F=load(sys.argv[1]); a=int(sys.argv[2],16); n=int(sys.argv[3]) if len(sys.argv)>3 else 200; e=a+4*n; s=a
while a<e:
    c=w(a)
    if not c>>31 or c>>8&255>40: print('%5x ?? %08x'%(a-s,c)); a+=4; continue
    k=c>>8&255; v=[w(a+4+4*i) for i in range(k)]; b=b''.join(x.to_bytes(4,'little') for x in v)
    t=''.join(chr(x) if 32<=x<127 else '' for x in b); print('%5x %02x f%02x %s %s'%(a-s,c&255,c>>16&0x7fff,' '.join('%x'%x for x in v),"'"+t+"'" if len(t)>5 else '')); a+=4+4*k
