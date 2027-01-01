import sys,re,glob,os,collections,struct
from concurrent.futures import ThreadPoolExecutor
sys.path.insert(0,'tools/py'); import rs,autogen,match
from r59dis import dis
drafts,why=autogen.draft_all(400)
kept=set()
for p in glob.glob('src/auto/*'):
    kept|={int(x,16) for x in re.findall(r'^\w+ f_([0-9a-f]{8})\(.*\{',open(p).read(),re.M)}
fail=[(f,d) for f,d in drafts if f['addr'] not in kept]
os.makedirs('build/cls',exist_ok=True)
def one(fd):
    f,d=fd
    path='build/cls/%08x%s'%(f['addr'],'.cpp' if d.cpp else '.c')
    with open(path,'w') as o:
        o.write('#include "auto.h"\n#pragma tailcall off\n')
        for a,t in sorted(d.externs.items()): o.write('extern %s D_%08x;\n'%(t,a))
        for a in sorted(d.callees-{f['addr']}): o.write('int f_%08x(%s);\n'%(a,'...' if d.cpp else ''))
        for nm in sorted(d.protos): o.write(d.protos[nm]+';\n')
        o.write(d.text+'\n')
    obj,err=match.compile_source(path,obj=path+'.o')
    if obj is None: return f,d,'compile-error',None
    for name,a,status,code,ref in match.check(obj):
        ref=rs.read(a,f['size'])
        if status=='EXACT': return f,d,'exact-alone',None
        m=[x[2] for x in dis(code,a)]; r=[x[2] for x in dis(ref,a)]
        strip=lambda l:[x for x in l if x!='nop']
        if len(code)==len(ref):
            if m==r: return f,d,'same-ops-diff-operands',(code,ref)
            if sorted(m)==sorted(r): return f,d,'same-ops-reordered',None
            return f,d,'same-length-diff-ops',None
        if sorted(strip(m))==sorted(strip(r)): return f,d,'nop-count-only',None
        return f,d,'longer' if len(code)>len(ref) else 'shorter',None
    return f,d,'no-symbol',None
with ThreadPoolExecutor(8) as ex: res=list(ex.map(one,fail))
c=collections.Counter(r[2] for r in res)
print(len(fail),c.most_common())
with open('build/_cls.txt','w') as o:
    for f,d,k,_ in res: o.write('%08x %s %d %s\n'%(f['addr'],k,f['size'],d.text[:150]))
