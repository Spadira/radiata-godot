"""roomcheck.py -- which disc file each room really is: compares the door list in memory (every run/*/last.rss) with the door lists on the disc"""
import glob,os,re,subprocess,sys,struct
from concurrent.futures import ThreadPoolExecutor
R='path/to/extracted/kods/'; F={}
for k in glob.glob(R+'[01]*'):
    f=k+'/0000_slz3_RBAD.bin'
    if not os.path.exists(f): continue
    b=open(f,'rb').read(); c=struct.unpack_from('<I',b,8)[0] if len(b)>12 else 0
    if 0<c<100 and 0x80+c*0x28<=len(b): F[int(os.path.basename(k)[:4])]=tuple(sorted(struct.unpack_from('<H',b,0x80+i*0x28+0x24)[0]&0x3ff for i in range(c)))
S=sorted(glob.glob('run/*/last.rss'),key=os.path.getmtime)
B=[S[i:i+12] for i in range(0,len(S),12)]
def one(b): return subprocess.run([sys.executable,'doors.py',*b],capture_output=True,text=True).stdout
T={}
with ThreadPoolExecutor(6) as p:
    for out in p.map(one,B):
        for part in re.split(r'(?m)^(?=run\S* room )',out):
            m=re.match(r'run\S* room\s+(\w+)',part)
            if m: T[int(m.group(1),16)]=tuple(sorted(int(x,16) for x in re.findall(r'-> room\s+(\w+)',part)))
for r in sorted(T):
    if len(set(T[r]))<2: continue
    h=[n-r for n,v in F.items() if v==T[r] and 185<n-r<205]
    print('%x:%s'%(r,','.join(map(str,h)) or '-'),end='  ')
print()
