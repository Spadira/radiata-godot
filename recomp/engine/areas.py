"""areas.py -- one saved state per game area (variable 35), newest first: prints AREA STATE"""
import glob,os,struct
seen={}
for f in sorted(glob.glob('run/*/*.rss'),key=os.path.getmtime,reverse=True):
    try:
        with open(f,'rb') as h:
            g=lambda a:(h.seek(0x1c+(a&0x1ffffff)),struct.unpack('<I',h.read(4))[0])[1]
            v=g(g(0x37f9b4)+0x410+4*35)
    except (OSError,struct.error): continue
    seen.setdefault(v,f)
for v,f in sorted(seen.items()): print('%x %s'%(v,f.replace(os.sep,'/')))
