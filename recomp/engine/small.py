"""small.py OUT COLUMNS TAG... -- one row per run, COLUMNS pictures spread over it -> run/OUT.png"""
import sys,glob
from PIL import Image
o,n=sys.argv[1],int(sys.argv[2]); T=sys.argv[3:]
W=Image.new('RGB',(320*n,224*len(T)))
for r,t in enumerate(T):
    I=[]
    for f in sorted(glob.glob('run/%s/soft_p*.ppm'%t)):
        try: I.append(Image.open(f).convert('RGB').resize((320,224)))
        except Exception: pass
    I=I[3:]; k=max(1,(len(I)-1)/(n-1))
    for c in range(n):
        j=round(c*k)
        if j<len(I): W.paste(I[j],(320*c,224*r))
W.save('run/%s.png'%o)
