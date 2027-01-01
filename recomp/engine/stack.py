"""stack.py OUT TAG... -- the picture sheets of several runs under each other, without the start-up row"""
import sys
from PIL import Image
a=[Image.open(f'run/{t}.png').convert('RGB') for t in sys.argv[2:]]; a=[x.crop((0,224,x.width,x.height)) for x in a]
o=Image.new('RGB',(1040,sum(x.height*65//100 for x in a))); y=0
for x in a: s=x.resize((x.width*65//100,x.height*65//100)); o.paste(s,(0,y)); y+=s.height
o.save(f'run/{sys.argv[1]}.png')
