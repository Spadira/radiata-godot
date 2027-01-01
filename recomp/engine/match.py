# match.py TAG -- the first damaged VIF code in run/TAG/vif1trace.txt (a freed heap block), and the DMA list and tag it came from (dmatrace.txt)
import sys,re
t=sys.argv[1]; V=open('run/%s/vif1trace.txt'%t).read().split('\n'); D=open('run/%s/dmatrace.txt'%t).read().split('\nstart')
bad=next(i for i,l in enumerate(V) if l[:8]=='015c8c60' or l[:8]=='4d655279')
m=re.search(r'after (\w+) of (\w+)',V[bad]); pos,size=int(m[1],16),int(m[2],16); print('bad line',bad,'pos %x of %x'%(pos,size))
for n,d in enumerate(D):
    T=[(int(x[0]),x) for x in re.findall(r'(\d+) at (\w+) id (\d) qwc (\w+) addr (\w+) up \w+ \w+ asp \d buf (\w+)',d)]
    if not T: continue
    end=int(T[-1][1][5],16)+16*int(T[-1][1][3],16)
    if end==size:
        for k,(i,x) in enumerate(T):
            nx=int(T[k+1][1][5],16) if k+1<len(T) else end
            if int(x[5],16)<=pos<nx or (k and abs(int(x[5],16)-pos)<0x200): print('list',n,x)
