"""whosets.py FLAG[,FLAG...] -- every room script on the disc that sets, clears or tests a flag (hex); also groups of flags that contain it"""
import sys,glob,os,struct
from rooms import room_of
want=[int(x,16) for x in sys.argv[1].split(',')]
for f in sorted(glob.glob('path/to/extracted/kods/[01]*/0001_slz3_kods/00*_bin.bin')):
    b=open(f,'rb').read(); W=struct.unpack('<%dI'%(len(b)//4),b[:len(b)&~3]); i=3
    p=f.replace('\\','/').split('/'); name='room %x (file %s.%d) word %%d: '%(room_of(int(p[-3][:4])),p[-3][:4],int(p[-1][:4]))
    while i<len(W):
        h=W[i]; n=h>>8&255; op=h&255; a=W[i+1:i+1+n]
        for x in want:
            if op==0x10 and n==1 and a[0]&0xffff==x: print(name%i+('SET %x' if a[0]>>16&1 else 'clear %x')%x)
            if op==2 and n==3 and a[0]>>24&0x7f==1 and 0<=x-(a[1]&0xffff)<=(a[1]>>16&15): print(name%i+'test %x kind %02x against %x'%(a[1],a[0]>>24,a[2]))
            if op==0x14 and n==3 and a[0]&0xfff in(0x100,0xf01) and a[1]&0xffff==x: print(name%i+'arith %x %x %x'%a)
        i+=1+n
