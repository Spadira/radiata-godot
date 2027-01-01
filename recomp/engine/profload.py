"""Where the time goes while a room loads:  python profload.py TAG SECONDS   (the run needs PS2X_LOADLOG=1)
Like prof.py, but only from "[load] ... room A -> B" in the log to "black from". Samples every thread of the running ps2EntryRunner 200 times a second and names the functions from the linker map."""
import ctypes as C, ctypes.wintypes as W, sys, time, collections, bisect, re, subprocess
k=C.WinDLL('kernel32',use_last_error=True); ps=C.WinDLL('psapi')
for f in('OpenThread','OpenProcess','CreateToolhelp32Snapshot'): getattr(k,f).restype=W.HANDLE
class TE(C.Structure): _fields_=[(n,W.DWORD) for n in('size','usage','tid','pid')]+[('b',W.LONG),('d',W.LONG),('f',W.DWORD)]
class CTX(C.Structure):
    _pack_=16
    _fields_=[('home',C.c_uint64*6),('flags',W.DWORD),('r',C.c_byte*(0xF8-0x34)),('rip',C.c_uint64),('rest',C.c_byte*(1232-0x100))]
tag=sys.argv[1]; secs=float(sys.argv[2]); sys.argv=sys.argv[:1]
pid=int(subprocess.check_output(['powershell','-NoProfile','-c',
    "(Get-Process ps2EntryRunner | ? {$_.Path -like '*radiata-recomp*'} | sort StartTime | select -Last 1).Id"]).split()[0])
hp=k.OpenProcess(0x410,False,pid); mod=(W.HMODULE*1)(); need=W.DWORD()
ps.EnumProcessModules(W.HANDLE(hp),mod,C.sizeof(mod),C.byref(need)); base=mod[0]
snap=k.CreateToolhelp32Snapshot(4,0); te=TE(); te.size=C.sizeof(te); T={}
ok=k.Thread32First(W.HANDLE(snap),C.byref(te))
while ok:
    if te.pid==pid: T[te.tid]=k.OpenThread(0x4A,False,te.tid)
    ok=k.Thread32Next(W.HANDLE(snap),C.byref(te))
def cpu(h):
    a=[W.FILETIME() for _ in range(4)]; k.GetThreadTimes(W.HANDLE(h),*map(C.byref,a)); return sum((x.dwHighDateTime<<32|x.dwLowDateTime) for x in a[2:])/1e7
c0={t:cpu(h) for t,h in T.items()}; buf=C.create_string_buffer(1232+16); off=-C.addressof(buf)%16; ctx=CTX.from_buffer(buf,off)
stack=C.create_string_buffer(4096); S=collections.defaultdict(collections.Counter); t0=time.time(); busy=None
log=open('run/%s/%s.err'%(tag,tag),'rb'); log.seek(0,2); inside=False; spent=0.0; began=0.0; used=collections.Counter(); at={}
while time.time()-t0<secs:
    new=log.read()
    for m in re.finditer(rb'\[load\] (?:tick \d+ room [^\n]*|black from)',new):
        if b'room' in m[0]: inside=True; began=time.time(); at={t:cpu(h) for t,h in T.items()}; print(m[0].decode())
        elif inside:
            inside=False; spent+=time.time()-began
            for t,h in T.items(): used[t]+=cpu(h)-at[t]
    if not inside: time.sleep(0.002); continue
    for t in (T if not busy else busy):
        h=W.HANDLE(T[t]); ctx.flags=0x100001
        if k.SuspendThread(h)==0xFFFFFFFF: continue
        good=k.GetThreadContext(h,C.byref(ctx)); key=ctx.rip
        if good and not base<=ctx.rip<base+0x10000000:                        # outside the program: the nearest return address into it
            rsp=C.c_uint64.from_address(C.addressof(ctx)+0x98).value; got=C.c_size_t()
            if k.ReadProcessMemory(W.HANDLE(hp),C.c_void_p(rsp),stack,4096,C.byref(got)) or got.value:
                key=(ctx.rip,)+tuple(x for x in C.cast(stack,C.POINTER(C.c_uint64*512)).contents if base+0x1000<=x<base+0x7000000)[:3]
        k.ResumeThread(h)
        if good: S[t][key]+=1
    busy=busy or None; time.sleep(0.001)
el=time.time()-t0; sym=[]
try:
    for l in open('build/ps2xRuntime/ps2EntryRunner.map',encoding='latin1'):
        m=re.match(r'\s+0001:[0-9a-f]+\s+(\S+)\s+([0-9a-f]{16}) ',l) or re.match(r'\s+000\d:[0-9a-f]+\s+(\S+)\s+([0-9a-f]{16}) ',l)
        if m: sym.append((int(m[2],16)-0x140000000,m[1]))
except FileNotFoundError: pass
sym.sort(); A=[a for a,_ in sym]
def name(ip):
    if isinstance(ip,tuple): return 'system < '+' < '.join(name(x)[:44] for x in ip[1:])
    r=ip-base
    if not 0<=r<(A[-1]+65536 if A else 1<<28): return 'system'
    return sym[bisect.bisect(A,r)-1][1][:90] if A else hex(r)
print('pid',pid,'seconds loading',round(spent,2))
for t in sorted(S,key=lambda t:-used[t])[:7]:
    n=collections.Counter()
    for ip,c in S[t].items(): n[name(ip)]+=c
    tot=sum(n.values()); print(f'thread {t}: {100*used[t]/max(spent,.01):.0f}% busy, {tot} samples')
    for f,c in n.most_common(int(sys.argv[3]) if len(sys.argv)>3 else 14): print(f'   {100*c/tot:5.1f}%  {f}')
