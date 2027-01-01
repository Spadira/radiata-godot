"""glow.py FILE.gs [all] -- per vsync the blended draws: texture, blend, vertex count, screen box, colour range"""
import sys,struct
d=open(sys.argv[1],'rb').read(); hs,=struct.unpack_from('<I',d,4); ss,=struct.unpack_from('<I',d,12); p=8+hs+ss+8192; R={}; v=0; D={}; left=0; order=[]
def vert(xy):
    pr=R.get(0,0)
    if not pr&64: return
    c=pr>>9&1; a=R.get(0x42+c,0); t=R.get(6+c,0); o=R.get(0x18+c,0); fr=R.get(0x4c+c,0)
    k=('%04x'%((fr&511)*32),'%d%d%d%d/%02x'%(a&3,a>>2&3,a>>4&3,a>>6&3,a>>32&255),'%04x/%02x/%04x'%(t&0x3fff,t>>20&63,t>>37&0x3fff) if pr&16 else '-',pr&7,1<<(t>>26&15),1<<(t>>30&15),R.get('n',0) if pr&7!=4 else 0)
    x=((xy&0xffff)-(o&0xffff))/16; y=((xy>>16&0xffff)-(o>>32&0xffff))/16; col=R.get(1,0)
    if len(sys.argv)>3 and sys.argv[2]=='verts' and '%04x'%(t&0x3fff)==sys.argv[3]: print('   path%d v%d %.0f,%.0f col %08x'%(R['path'],v,x,y,col),end='')
    b=D.setdefault(k,[0,1e9,-1e9,1e9,-1e9,0,0]); b[0]+=1; b[1]=min(b[1],x); b[2]=max(b[2],x); b[3]=min(b[3],y); b[4]=max(b[4],y); b[5]=max(b[5],col&255); b[6]=max(b[6],col>>24&255)
def reg(r,x):
    if r in(4,5,0xc,0xd): vert(x)
    else: R[r]=x
while p<len(d):
    t=d[p]; p+=1
    if t==1:
        p+=1
        print('\n== vsync',v)
        for k,b in D.items():
            if 'all' in sys.argv or (b[2]-b[1]>40 and 'verts' not in sys.argv): print('  F %s A %s T %s prim %d tex %dx%d n %d box x %.0f..%.0f y %.0f..%.0f r%d a%d'%(k[0],k[1],k[2],k[3],k[4],k[5],b[0],*b[1:5],b[5],b[6]))
        D={}; v+=1
    elif t==3: p+=8192
    elif t==2: p+=4
    elif t==0:
        R['path']=d[p]; s,=struct.unpack_from('<I',d,p+1); q=p+5; e=q+s; p=e
        while q+16<=e:
            if left: m=min(left,(e-q)//16); q+=m*16; left-=m; continue
            lo,hi=struct.unpack_from('<QQ',d,q); q+=16; n=lo&0x7fff; fl=lo>>58&3; nr=lo>>60&15 or 16
            if lo>>46&1 and fl==0: R[0]=lo>>47&0x7ff
            if fl==0:
                for _ in range(n):
                    for i in range(nr):
                        if q+16>e: break
                        r=hi>>(4*i)&15; a,b=struct.unpack_from('<QQ',d,q); q+=16
                        if r==14: reg(b&255,a)
                        elif r==1: R[1]=(a&255)|(a>>32&255)<<8|(b&255)<<16|(b>>32&255)<<24
                        elif r in(4,5): 
                            if r==4 or 1: vert((a&0xffff)|(a>>32&0xffff)<<16)
                        elif r==0: R[0]=a&0x7ff
                        elif r in(6,7,8,9,0xa): R[r]=a
            elif fl==1:
                c=n*nr
                for i in range(c):
                    r=hi>>(4*(i%nr))&15; a,=struct.unpack_from('<Q',d,q+8*i)
                    if r not in(14,15): reg(r,a)
                q+=(c+1)//2*16
            else: left=n
