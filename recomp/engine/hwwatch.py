"""hwwatch.py TAG: names the writers in run/TAG/TAG.err (PS2X_HWWATCH)"""
import re,sys,bisect,collections
t=sys.argv[1]; sym=sorted((int(m[2],16)-0x140000000,m[1]) for l in open('build/ps2xRuntime/ps2EntryRunner.map',encoding='latin1') for m in [re.match(r'\s+0001:[0-9a-f]+\s+(\S+)\s+([0-9a-f]{16}) ',l)] if m)
A=[a for a,_ in sym]; W=collections.OrderedDict()
def name(r): k=bisect.bisect(A,r)-1; return re.sub(r'^\?|@.*','',sym[k][1])[:40]+'+%x'%(r-A[k])
for l in open(f'run/{t}/{t}.err',encoding='latin1'):
    m=re.search(r'\[hwwatch\] value (\w+) (\S+) by (.*)',l)
    if m: W.setdefault(tuple(name(int(x,16)) for x in m[3].split()),[]).append(m[2])
    elif '[hwwatch]' in l: print(l.strip())
for r,v in W.items(): print(len(v),' < '.join(r)); print('    ',' '.join(v[:60]))
