# cover.py TAG ADDRESS -- the DMA lists in run/TAG/dmatrace.txt that read or lie at this address (hex), with the lines around them
import sys,re
X=int(sys.argv[2],16); n=0; L=open('run/%s/dmatrace.txt'%sys.argv[1]).read().split('\n')
for i,l in enumerate(L):
    m=re.match(r'(\d+) at (\w+) id (\d) qwc (\w+) addr (\w+)',l)
    if not m: continue
    if m[1]=='1': n+=1
    at,id,q,ad=int(m[2],16)&0x1ffffff,int(m[3]),int(m[4],16),int(m[5],16)&0x1ffffff
    s=ad if id in(0,3,4) else at+16
    if s<=X<s+q*16 or X-0x40<=at<X+0x40:
        print('list',n,'line',i,l[:120]); 
        for k in range(max(0,i-8),min(len(L),i+4)): print('      ',L[k][:120])
