import sys,os; sys.path.insert(0,'tools/py'); import match, rs, difflib
src=sys.argv[1]; addr=int(sys.argv[2],16)
obj,err=match.compile_source(src)
if not obj: print('compile failed', err[-300:]); sys.exit()
f=[x for x in rs.functions() if x['addr']==addr][0]; ref=rs.read(addr,f['size'])
for n,a,code,loose in match.object_functions(obj):
    if '%08x'%addr in n:
        w=lambda b:[b[i:i+4] for i in range(0,len(b),4)]
        sm=difflib.SequenceMatcher(None,w(code),w(ref),autojunk=False)
        print(len(code)//4,'ins vs',len(ref)//4,'; differing',sum(max(i2-i1,j2-j1) for t,i1,i2,j1,j2 in sm.get_opcodes() if t!='equal'))
