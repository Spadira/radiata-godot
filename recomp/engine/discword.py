"""discword.py FLAG[,FLAG] PART PARTS [START] -- every aligned word FLAG / 0x10000|FLAG (hex) in ALL files of the unpacked disc, with the two words before it; set/clear commands are marked. PART of PARTS splits the work."""
import sys,os,struct,time
R='path/to/extracted'; fl=[int(x,16) for x in sys.argv[1].split(',')]; st=int(sys.argv[4]) if len(sys.argv)>4 else 0; P,N=int(sys.argv[2]),int(sys.argv[3]); t=time.time()
fs=sorted(os.path.join(d,x) for d,_,q in os.walk(R) for x in q)[P::N][st:]; n=b=0; skipped=[]
for p in fs:
    if time.time()-t>80: print('OUT OF TIME after',n,'of',len(fs)); break
    s=os.path.getsize(p)
    if s>300<<20: skipped.append((p[len(R):],s>>20)); n+=1; continue
    D=open(p,'rb').read(); n+=1; b+=s
    for v in [y for f in fl for y in (f,0x10000|f)]:
        q=struct.pack('<I',v); i=D.find(q)
        while i>=0:
            if i%4==0 and i>=8:
                a,c=struct.unpack_from('<II',D,i-8); k=c&0x7fffffff
                tag='SET/CLEAR' if k==0x110 else 'cmd' if k in(0x205,0x105) or (a&0x7fffffff)in(0x302,0x314) or i>=12 and struct.unpack_from('<I',D,i-12)[0]&0x7fffffff==0x314 else ''
                if tag: print(tag,p[len(R):],'@%x'%i,'%x %x %x'%(a,c,v))
            i=D.find(q,i+1)
print('part',P,':',n,'of',len(fs),'files',b>>20,'MB; skipped big:',skipped[:4])
