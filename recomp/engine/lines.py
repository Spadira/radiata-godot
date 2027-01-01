"""lines.py OUT TAG [FROM] -- only the text lines of a run's pictures, each once it stops growing, to read a conversation"""
import sys,glob
from PIL import Image,ImageChops
fs=sorted(glob.glob('run/%s/soft_p*.ppm'%sys.argv[2])); lo=int(sys.argv[3]) if len(sys.argv)>3 else 0; out=[]; last=None
for f in fs:
    if int(f[-10:-4])<lo: continue
    try: im=Image.open(f).convert('RGB')
    except OSError: continue   # cut off when the run ended
    w,h=im.size; c=im.crop((0,int(h*.72),w,int(h*.97))); t=c.convert('L').point(lambda v:255 if v>190 else 0); n=sum(t.histogram()[255:])
    if n<150: last=None; continue
    if last and sum(ImageChops.subtract(last,t).histogram()[255:])<n*.25: out[-1]=c      # same line, more of it
    else: out.append(c)
    last=t
if not out: print('no text in',sys.argv[2]); sys.exit()
w,h=out[0].size; im=Image.new('RGB',(w*3+20,(h+6)*((len(out)+2)//3)))
for i,c in enumerate(out): im.paste(c,(i%3*(w+10),i//3*(h+6)))
im.save('run/%s.png'%sys.argv[1]); print(len(out),'lines',im.size)
