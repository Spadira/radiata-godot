# vifodd.py TAG... -- VIF codes in run/TAG/vif1trace.txt that don't exist (a damaged list), and how often each code comes
import sys,re
ok={0,1,2,3,4,5,6,7,0x10,0x11,0x13,0x14,0x15,0x17,0x20,0x30,0x31,0x4a,0x50,0x51}
for t in sys.argv[1:]:
    L=open('run/%s/vif1trace.txt'%t,errors='replace').read().split('\n'); from collections import Counter
    C=Counter(); odd=[]
    for i,l in enumerate(L):
        m=re.match(r'([0-9a-f]{8}) cycle (\w+)',l)
        if not m: continue
        op=int(m[1],16)>>24&0x7f; C[op]+=1
        if op not in ok and op<0x60: odd.append(i)
    print('==',t,len(L),'odd',len(odd),'first',odd[:5]); print({'%02x'%k:v for k,v in sorted(C.items())})
    if odd:
        for l in L[max(0,odd[0]-14):odd[0]+3]: print(' ',l[:215])
