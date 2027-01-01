"""names.py STATE [ID|NAME] -- the game's people (hex number = object number): name and the room they are in now (the game moves everybody by the clock); records of 0x370 bytes, name in 16-bit letters (code - 28 = ASCII)"""
import sys
from objs import load
def base(D):                                         # 'Thanos' is person 20: this fixes the start of the table
    q=b''.join(bytes((ord(c)+28,0)) for c in 'hanos'); i=D.find(q)
    return i-2-0x20*0x370
def name(D,b,n):
    r=''; a=b+n*0x370
    for k in range(20):                              # capitals are another 6 further
        c=int.from_bytes(D[a+2*k:a+2*k+2],'little')-28
        if not 32<=c<127: break
        r+=chr(c-6 if 71<=c<=96 else c)
    return r
if __name__=='__main__':
    d,w,F=load(sys.argv[1]); D=bytes(d); b=base(D); want=sys.argv[2].lower() if len(sys.argv)>2 else None
    for n in range(1,0x110):
        s=name(D,b,n)
        if want is None or s.lower().startswith(want) or '%x'%n==want: print('%x %s %x'%(n,s,int.from_bytes(D[b+n*0x370+0x4c:b+n*0x370+0x4e],'little')&0x3ff),end='  ' if want is None else '\n')
    print()
