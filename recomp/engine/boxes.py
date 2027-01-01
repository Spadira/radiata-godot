"""boxes.py [LOW HIGH] -- areas on the disc with file, script number and bounding box (x, height, z) from the RLF2 table"""
import glob,os,struct,sys
R='path/to/extracted/kods/'; lo,hi=(int(a,16) for a in (sys.argv[1:3] if len(sys.argv)>2 else ('7d0','860')))
out=[]
for k in sorted(glob.glob(R+'0[2-6]*')):
    s=k+'/0001_slz3_kods/0000_bin.bin'; r=glob.glob(k+'/000*_RLF2.bin')
    if not os.path.exists(s) or not r: continue
    b=open(s,'rb').read(); W=struct.unpack('<%dI'%(len(b)//4),b[:len(b)//4*4]); a=[W[i+2] for i in range(len(W)-2) if W[i]==0xf10]
    f=struct.unpack('<8f',open(r[0],'rb').read()[24:56]) if os.path.getsize(r[0])>56 else None
    if a and f and lo<=a[0]<hi: c,h=f[0:3],f[4:7]; o=struct.unpack('<11f',open(r[0],'rb').read()[24:68]); out.append((a[0],os.path.basename(k)[:4],o))
for a,k,o in sorted(out): c=(o[0],o[1],o[2]); p=o[8:11]; q=o[4:7]; print('%x %s x %6.0f..%-6.0f h %5.0f..%-5.0f z %6.0f..%-6.0f'%(a,k,q[0],p[0],q[1],p[1],q[2],p[2]),'centre %.0f %.0f %.0f'%c)
