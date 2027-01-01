"""statepic.py OUT.png RUN|FILE ... -- the pictures that saved states show, side by side, taken from the video memory inside them (nothing is started)."""
import sys,os,struct,numpy as np
from PIL import Image,ImageDraw
B=[0,1,4,5,16,17,20,21,2,3,6,7,18,19,22,23,8,9,12,13,24,25,28,29,10,11,14,15,26,27,30,31]                       # blocks in a page, 32 bits
C=[0,1,4,5,8,9,12,13,2,3,6,7,10,11,14,15]                                                                       # pixels in a column
def frame(v,page,width,h):
    y,x=np.mgrid[0:h,0:width]; p=page+(y//32)*(width//64)+x//64
    b=np.array(B)[((y%32)//8)*8+(x%64)//8]; c=np.array(C)[(y%2)*8+x%8]+((y%8)//2)*16
    return v[(p*2048+b*64+c)%len(v)]
def read(f):
    d=open(f,'rb').read(); i=d.rindex(b'renderer\0'); j=d.index(struct.pack('<Q',4<<20),i)+8
    return np.frombuffer(d,'<u4',1<<20,j)
if __name__=='__main__':
    L=sys.argv[2:]; o=Image.new('RGB',(1600,300*((len(L)+3)//4)))
    for i,t in enumerate(L):
        f=t if os.path.exists(t) else 'run/%s/last.rss'%t; v=read(f)
        a=frame(v,117,640,224); k=np.stack([a&255,a>>8&255,a>>16&255],2).astype('u1')
        im=Image.fromarray(k).resize((400,300)); ImageDraw.Draw(im).text((5,5),t,fill=(255,255,0)); o.paste(im,(400*(i%4),300*(i//4)))
    o.save(sys.argv[1])
