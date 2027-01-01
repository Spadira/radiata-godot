"""frames4.py OUT TAG [FROM] [COUNT] -- the pictures of a run from present FROM on, four in a row, readable"""
from PIL import Image
import glob,sys
fr=int(sys.argv[3]) if len(sys.argv)>3 else 0; c=int(sys.argv[4]) if len(sys.argv)>4 else 12
n=lambda x:int(x[-10:-4]); f=[x for x in sorted(glob.glob('run/%s/soft_p*.ppm'%sys.argv[2])) if n(x)>fr][:c]
im=[Image.open(x) for x in f]; W,H=im[0].size; r=(len(im)+3)//4; o=Image.new('RGB',(W*4,H*r))
for i,x in enumerate(im): o.paste(x,(W*(i%4),H*(i//4)))
o.resize((1920,336*r)).save('run/%s.png'%sys.argv[1]); print([n(x) for x in f])
