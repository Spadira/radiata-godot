"""cutins.py TAG SECONDS [MAX] -- while a run with PS2X_GSDUMP=ask and PS2X_SOFTSHOT_EVERY=20 plays: asks for a GS recording when a picture is dark with a bright middle (a special attack)"""
import sys,glob,os,re,time
from PIL import Image
import numpy as np
d='run/%s/'%sys.argv[1]; end=time.time()+float(sys.argv[2]); left=int(sys.argv[3]) if len(sys.argv)>3 else 5; seen=set(); t0=time.time()
while time.time()<end and left:
    for f in sorted(glob.glob(d+'soft_p*.ppm')):
        if f in seen or os.path.getmtime(f)<t0-2: continue
        try: a=np.asarray(Image.open(f)).astype(float).max(2)
        except Exception: continue
        seen.add(f); p=int(re.findall(r'p0*(\d+)\.ppm',f)[0])
        if p>300 and (a<45).mean()>.35 and (a>170).mean()>.03: open(d+'gsdump.req','w').close(); print('asked at',p,flush=True); left-=1
    time.sleep(.1)
