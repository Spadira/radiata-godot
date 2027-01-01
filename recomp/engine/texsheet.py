"""texsheet.py RECORDING.bin OUT.png TBP/TBW/PSM/W/H/CBP ... (hex; psm 13 or 14) -- decodes textures out of the video memory the recording starts with"""
import re,sys,struct,numpy as np
from PIL import Image,ImageDraw
src=open('ps2xRuntime/src/lib/gs/gs_gl_backend.cpp',encoding='utf-8',errors='replace').read()
def tab(n): m=re.search(r'const uint %s\[(\d+)\] = uint\[\d+\]\((.*?)\);'%n,src,re.S); a=[int(x) for x in re.findall(r'\d+',re.sub(r'//.*','',m.group(2)))]; assert len(a)==int(m.group(1)),n; return np.array(a)
T={n:tab(n) for n in re.findall(r'const uint (\w+)\[\d+\] = uint\[',src)}
r=open(sys.argv[1],'rb').read(); V=np.frombuffer(r[4:4+(4<<20)],'u1')
def names(k): return [n for n in T if k in n]
B8,C8=T['blockTable8'],T['columnTable8']; B4,C4=T.get('blockTable4'),T.get('columnTable4'); B32=T['blockTable32']
def t8(b,bw,w,h):
    y,x=np.mgrid[0:h,0:w]; pg=(y>>6)*max(bw>>1,1)+(x>>7); bl=b+pg*32+B8[((y>>4)&3)*8+((x>>4)&7)]; return V[(bl*256+C8[(y&15)*16+(x&15)])&0x3fffff]
def t4(b,bw,w,h):
    y,x=np.mgrid[0:h,0:w]; pg=(y>>7)*max(bw>>1,1)+(x>>7); bl=b+pg*32+B4[((y>>4)&7)*4+((x>>5)&3)]; n=C4[(y&15)*32+(x&31)]; v=V[(bl*256+(n>>1))&0x3fffff]; return np.where(n&1,v>>4,v&15)
def c32(b,w,h):
    y,x=np.mgrid[0:h,0:w]; bl=b+B32[((y>>3)&3)*8+((x>>3)&7)]; o=(bl*256+(((y&7)>>1)*16+np.array([0,1,4,5,8,9,12,13])[x&7]+(y&1)*2)*4)&0x3fffff; return np.stack([V[(o+i)&0x3fffff] for i in range(3)],-1).reshape(-1,3)
cells=[]
for a in sys.argv[3:]:
    tb,bw,ps,w,h,cb=[int(v,16) for v in a.split('/')]
    if ps==0x13: p=c32(cb,16,16); i=np.arange(256); i=(i&~0x18)|((i&8)<<1)|((i&16)>>1); im=p[i][t8(tb,bw,w,h)]
    else: im=c32(cb,8,2)[t4(tb,bw,w,h)]
    cells.append((a,Image.fromarray(im.astype('u1')).resize((190,190))))
S=Image.new('RGB',(200*7,215*((len(cells)+6)//7))); D=ImageDraw.Draw(S)
for k,(a,c) in enumerate(cells): S.paste(c,(k%7*200,k//7*215+14)); D.text((k%7*200,k//7*215),a,fill='yellow')
S.save(sys.argv[2])
