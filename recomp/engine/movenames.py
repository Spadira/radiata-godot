"""movenames.py -- names and descriptions of everybody's attacks (0..9, 10 = Volty, 11 = the big spell) and of the abilities, from the disc's text (kods/0197, files 0009 and 0003), into
ps2xRuntime/src/lib/player_names.inc. A piece "0FDC" holds for one person: number, key of the weapon or the story, combo, then packed text "RMF1" with name and description in turn."""
import struct,re,glob
from unpackslz import unpack
R='path/to/extracted/kods/0197_lba1135752/'
def letter(c):
    if c in (1,10): return ' '
    if c==0x12: return ','
    if c==0x13: return '.'
    if c==0x21: return "'"
    if c==0x23: return '"'
    if c==0x37: return '-'
    if 0x59<=c<=0x62: return chr(c-0x59+48)
    c-=28; c-=6 if 71<=c<=96 else 0
    return chr(c) if 65<=c<=90 or 97<=c<=122 else ''
def text(d,o):
    r=''; o+=8
    while o+2<=len(d) and (c:=struct.unpack_from('<H',d,o)[0]): r+=letter(c); o+=2
    return ' '.join(r.split())
def offsets(d): return struct.unpack_from('<%dI'%(struct.unpack_from('<I',d,0x18)[0]//4-6 if struct.unpack_from('<I',d,0x18)[0]>0x78 else 24),d,0x18)
q=lambda t:'"'+t.replace('\\','').replace('"','\\"')+'"'
if __name__=='__main__':
    D=open(R+'0009_bin.bin','rb').read(); o=['// made by movenames.py: person, key, {name, what it is} for the attacks 0..9, Volty, the big spell\n']; i=-1; n=0
    while (i:=D.find(b'0FDC',i+1))>=0:
        p=i+16
        for _ in range(struct.unpack_from('<I',D,i+8)[0]):
            who=struct.unpack_from('<H',D,p)[0]; d=unpack(D,p+0x28); a=struct.unpack_from('<24I',d,0x18); t=[text(d,x) for x in a]
            t=[re.sub(r'^CP\d','',x).strip() for x in t]
            o.append('{0x%x, {%d, %d, %d}, {%s}},\n'%(who,*D[p+2:p+5],', '.join('{%s, %s}'%(q(t[2*k]),q(t[2*k+1])) for k in range(12)))); p+=struct.unpack_from('<H',D,p+0x16)[0]; n+=1
    d=open(R+'0003_RMF1.bin','rb').read(); a=struct.unpack_from('<%dI'%(struct.unpack_from('<I',d,0x10)[0]),d,0x18) if struct.unpack_from('<I',d,0x10)[0]<200 else (); names=[text(d,x) for x in a if x+8<len(d)][:39]
    what=[]
    for f in sorted(glob.glob(R+'*RMF1.bin'))+[R+'0009_bin.bin']:
        e=open(f,'rb').read(); k=-1
        while (k:=e.find(b'RMF1',k+1))>=0:
            c=struct.unpack_from('<I',e,k+0x10)[0]
            if not 39<=c<200: continue
            t=[text(e[k:],x) for x in struct.unpack_from('<%dI'%c,e,k+0x18) if k+x+8<len(e)]
            if any(x.startswith('Increases luck') for x in t): what=t; print(f[-14:],hex(k),c)
        if what: break
    print(n,'sets of moves;',len(names),'abilities',names[:5],what[:5],len(what)); at=next((k for k,x in enumerate(what) if x.startswith('Increases luck')),3)-3
    open('ps2xRuntime/src/lib/player_names.inc','w',newline='\n').write(''.join(o))
    open('ps2xRuntime/src/lib/player_abilities.inc','w',newline='\n').write('// made by movenames.py: the abilities 1..39, name and what it does\n'+''.join('{%s, %s},\n'%(q(x),q(what[at+k] if what else '')) for k,x in enumerate(names)))
