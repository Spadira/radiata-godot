"""vudis.py -- small VU microcode disassembler: dis(code_bytes, start, count)"""
import struct
D=lambda m:''.join(c for c,b in zip('xyzw',(8,4,2,1)) if m&b)
U1={**{i:'add'+'xyzw'[i] for i in range(4)},**{4+i:'sub'+'xyzw'[i] for i in range(4)},**{8+i:'madd'+'xyzw'[i] for i in range(4)},**{12+i:'msub'+'xyzw'[i] for i in range(4)},**{16+i:'max'+'xyzw'[i] for i in range(4)},**{20+i:'mini'+'xyzw'[i] for i in range(4)},**{24+i:'mul'+'xyzw'[i] for i in range(4)},28:'mulq',29:'maxi',30:'muli',31:'minii',32:'addq',33:'maddq',34:'addi',35:'maddi',36:'subq',37:'msubq',38:'subi',39:'msubi',40:'add',41:'madd',42:'mul',43:'max',44:'sub',45:'msub',46:'opmsub',47:'mini'}
U2={}
for i in range(4):
    x='xyzw'[i]; U2.update({0+i:'adda'+x,4+i:'suba'+x,8+i:'madda'+x,12+i:'msuba'+x,24+i:'mula'+x})
U2.update({16:'itof0',17:'itof4',18:'itof12',19:'itof15',20:'ftoi0',21:'ftoi4',22:'ftoi12',23:'ftoi15',28:'mulaq',29:'abs',30:'mulai',31:'clipw',32:'addaq',33:'maddaq',34:'addai',35:'maddai',36:'subaq',37:'msubaq',38:'subai',39:'msubai',40:'adda',41:'madda',42:'mula',44:'suba',45:'msuba',46:'opmula',47:'nop'})
L2={48:'move',49:'mr32',52:'lqi',53:'sqi',54:'lqd',55:'sqd',56:'div',57:'sqrt',58:'rsqrt',59:'waitq',60:'mtir',61:'mfir',62:'ilwr',63:'iswr',64:'rnext',65:'rget',66:'rinit',67:'rxor',100:'mfp',104:'xtop',105:'xitop',108:'xgkick',112:'esadd',113:'ersadd',114:'eleng',115:'erleng',116:'eatanxy',117:'eatanxz',118:'esum',120:'esqrt',121:'ersqrt',122:'ercpr',123:'waitp',124:'esin',125:'eatan',126:'eexp'}
L1={0:'lq',1:'sq',4:'ilw',5:'isw',8:'iaddiu',9:'isubiu',16:'fceq',17:'fcset',18:'fcand',19:'fcor',20:'fseq',21:'fsset',22:'fsand',23:'fsor',24:'fmeq',26:'fmand',27:'fmor',28:'fcget',32:'b',33:'bal',36:'jr',37:'jalr',40:'ibeq',41:'ibne',44:'ibltz',45:'ibgtz',46:'iblez',47:'ibgez'}
s11=lambda v:(v&0x7ff)-((v&0x400)<<1)
def upper(w):
    d,t,s,f=D(w>>21&15),w>>16&31,w>>11&31,w>>6&31; o=w&63
    if o>=60:
        k=(w>>6&31)<<2|(o&3); n=U2.get(k,'u%d'%k); r='nop' if n=='nop' else '%s.%s %s, vf%d, vf%d'%(n,d,'ACC' if not n[:4] in('itof','ftoi') and n not in('abs','clipw') else 'vf%d'%t,s,t)
    else: r='%s.%s vf%d, vf%d, vf%d'%(U1.get(o,'U%d'%o),d,f,s,t)
    return r+''.join(' [%s]'%c for c,b in(('I',31),('E',30),('M',29),('D',28),('T',27)) if w>>b&1)
def lower(w,pc):
    op=w>>25; d,t,s,f=D(w>>21&15),w>>16&31,w>>11&31,w>>6&31
    if op==64:
        o=w&63
        if o>=60: k=(w>>6&31)<<2|(o&3); n=L2.get(k,'l%d'%k); return 'nop' if w&0x7ffffff==0x33c else '%s.%s t%d, s%d  fsf %d ftf %d'%(n,d,t,s,w>>21&3,w>>23&3)
        return {48:'iadd',49:'isub',50:'iaddi',52:'iand',53:'ior'}.get(o,'L%d'%o)+' vi%d, vi%d, vi%d'%(f,s,t)
    n=L1.get(op,'op%d'%op)
    if n in('b','bal') or n.startswith('ib'): return '%s vi%d, vi%d, 0x%x'%(n,t,s,pc+8+s11(w)*8)
    if n in('iaddiu','isubiu'): return '%s vi%d, vi%d, 0x%x'%(n,t,s,(w>>10&0x7800)|(w&0x7ff))
    if n[0]=='f': return '%s vi%d, vi%d, 0x%x'%(n,t,s,w&0xffffff)
    return '%s.%s t%d, %d(s%d)'%(n,d,t,s11(w),s)
def dis(c,a,n):
    for pc in range(a,a+n*8,8):
        lo,hi=struct.unpack_from('<II',c,pc&(len(c)-1)); print('%04x  %-46s %s'%(pc,upper(hi),'loi %r'%struct.unpack('<f',struct.pack('<I',lo))[0] if hi>>31 else lower(lo,pc)))
        if hi>>30&1 : n=0; lo,hi=struct.unpack_from('<II',c,pc+8); print('%04x  %-46s %s'%(pc+8,upper(hi),lower(lo,pc+8))); break
