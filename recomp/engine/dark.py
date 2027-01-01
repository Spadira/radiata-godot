"""dark.py TAG... -- presents of a run's pictures that are mostly black (cut-ins, fades)"""
import sys,glob,re
from PIL import Image
import numpy as np
for t in sys.argv[1:]:
    out=[]
    for f in glob.glob('run/%s/soft_p*.ppm'%t):
        p=int(re.findall(r'p0*(\d+)\.ppm',f)[0]); a=np.asarray(Image.open(f)).astype(float)
        if p>300 and (a.max(2)<40).mean()>.4: out.append(p)
    print(t,sorted(out))
