"""squeeze.py [MINUTES] -- compresses finished run files in run/ in place (Windows' own LZX, to a third for .rss); they stay readable as before, nothing is moved or deleted.
Only files not written for 40 minutes; largest kinds first; each 25th file is read before and after and compared."""
import os,sys,time,subprocess,ctypes,hashlib
k=ctypes.windll.kernel32; k.GetCompressedFileSizeW.restype=ctypes.c_ulong; k.SetPriorityClass(k.GetCurrentProcess(),0x4000)      # below normal; compact inherits it
def disk(p): h=ctypes.c_ulong(0); return k.GetCompressedFileSizeW(p,ctypes.byref(h))+(h.value<<32)
md=lambda p:hashlib.md5(open(p,'rb').read()).digest()
end=time.time()+60*float(sys.argv[1] if len(sys.argv)>1 else 9); os.chdir(os.path.dirname(os.path.abspath(__file__))); L=[]
for r,_,fs in os.walk('run'):
    for f in fs:
        e=os.path.splitext(f)[1].lower()
        if e not in('.rss','.err','.ppm','.raw','.log'): continue
        p=os.path.join(r,f); s=os.stat(p)
        if s.st_size<65536 or time.time()-s.st_mtime<2400: continue
        L.append((('.rss','.err','.log','.ppm','.raw').index(e),bool(s.st_file_attributes&0x800),p,s.st_size))
L.sort(); done=saved=bad=skip=n=0
quiet=dict(stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL,stdin=subprocess.DEVNULL)
for _,ntfs,p,size in L:
    if time.time()>end: print('time is up'); break
    try:
        a=disk(p)
        if not ntfs and a<size*.8: skip+=1; continue                  # done already
        n+=1; h=md(p) if n%25==0 else None; t=os.stat(p)
        if ntfs: subprocess.run(['compact','/u','/i','/q',p],**quiet)
        subprocess.run(['compact','/c','/i','/q','/exe:LZX',p],**quiet); os.utime(p,ns=(t.st_atime_ns,t.st_mtime_ns))
        if h and md(p)!=h: bad+=1; print('DIFFERENT',p); break
        done+=1; saved+=a-disk(p)
    except OSError as x: print('left out',p,x)
print('%d files done, %d done before, %d to look at, %.1f GB freed, %d checked, %d different'%(done,skip,len(L),saved/2**30,n//25,bad))
