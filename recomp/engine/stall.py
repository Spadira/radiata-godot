"""stall.py TAG... -- presents at which the lower part of the picture (the text) changed, from the soft shots"""
import sys,glob,os,re
import numpy as np
from PIL import Image
for t in sys.argv[1:]:
    fs=sorted(f for f in glob.glob('run/%s/*'%t) if re.search(r'\d+\.(png|bmp|ppm)$',f)); fs.sort(key=lambda f:int(re.findall(r'\d+',os.path.basename(f))[-1])); p=None; o=[]
    for f in fs:
        a=np.asarray(Image.open(f).convert('L')).astype(int); h=a.shape[0]; a=a[int(h*.74):int(h*.93)]>170
        if p is not None and p.shape==a.shape and (a!=p).mean()>.004: o.append(int(re.findall(r'\d+',os.path.basename(f))[-1]))
        p=a
    print(t,len(fs),'pictures; text changed at',o)
