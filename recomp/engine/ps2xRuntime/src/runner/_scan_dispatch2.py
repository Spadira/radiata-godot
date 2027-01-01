import os, re, sys
GEN = os.path.dirname(os.path.abspath(__file__))
LINE = re.compile(r'^\s*//\s*(0x[0-9a-fA-F]+):\s*(0x[0-9a-fA-F]+)\s+(\S+)\s*(.*?)\s*(\(Delay Slot\))?\s*$')
def parse(path):
    out=[]
    with open(path,'r',errors='replace') as f:
        for ln,line in enumerate(f,1):
            if '//' not in line: continue
            m=LINE.match(line)
            if not m: continue
            try: out.append((ln,int(m.group(1),16),int(m.group(2),16),m.group(3),m.group(4)))
            except ValueError: pass
    return out
LS=re.compile(r'^\$(\w+), (-?(?:0x)?[0-9a-fA-F]+)\(\$(\w+)\)$')
JALR=re.compile(r'^(?:\$(\w+), )?\$(\w+)$')
AD=re.compile(r'^\$(\w+), \$(\w+), (-?(?:0x)?[0-9a-fA-F]+)$')
def imm(s):
    n=s.startswith('-')
    if n: s=s[1:]
    v=int(s,16) if s.lower().startswith('0x') else int(s)
    return -v if n else v

files=sorted(f for f in os.listdir(GEN) if f.endswith('.cpp') and (f.startswith('func_') or f.startswith('FUN_')))
hits=[]
for fn in files:
    ins=parse(os.path.join(GEN,fn))
    if not ins: continue
    for i,(ln,a,e,mn,ops) in enumerate(ins):
        if mn!='jalr': continue
        m=JALR.match(ops)
        if not m: continue
        tgt=m.group(2)
        base=None; loadln=None; loada=None
        for j in range(i-1,max(-1,i-25),-1):
            ln2,a2,e2,mn2,ops2=ins[j]
            if mn2 in ('lw','lwu','ld'):
                m2=LS.match(ops2)
                if m2 and m2.group(1)==tgt and imm(m2.group(2))==8:
                    base=m2.group(3); loadln=ln2; loada=a2
                break_outer=False
            if mn2 not in ('lw','lwu','ld'):
                m3=re.match(r'^\$(\w+)',ops2)
                if m3 and m3.group(1)==tgt: break
            if base: break
        if not base: continue
        # scan a window +-60 instrs for corroborating record-shape evidence off the SAME base reg
        lo=max(0,i-60); hi=min(len(ins),i+15)
        off0=off4=stride12=inc12=False
        ev=[]
        for k in range(lo,hi):
            ln3,a3,e3,mn3,ops3=ins[k]
            if mn3 in ('lw','lwu','ld','lhu','lh','lbu','lb'):
                m4=LS.match(ops3)
                if m4 and m4.group(3)==base:
                    o=imm(m4.group(2))
                    if o==0: off0=True; ev.append('%s@%s'%(ops3,hex(a3)))
                    if o==4: off4=True; ev.append('%s@%s'%(ops3,hex(a3)))
            if mn3 in ('addiu','daddiu'):
                m4=AD.match(ops3)
                if m4 and imm(m4.group(3))==12: inc12=True; ev.append('INC12 %s@%s'%(ops3,hex(a3)))
            if mn3=='sll':
                m4=AD.match(ops3)
                if m4 and imm(m4.group(3)) in (1,2,3):
                    # look for the *12 combo nearby
                    pass
        score=off0+off4+inc12
        if score>=1:
            hits.append((fn,loadln,hex(loada),hex(a),base,off0,off4,inc12,ev[:8]))

print("=== jalr on [base+8] with record-shape corroboration ===")
for h in sorted(hits,key=lambda t:-(t[5]+t[6]+t[7])):
    print("%s:%d  lw@%s jalr@%s base=$%s  off0=%s off4=%s inc12=%s" % (h[0],h[1],h[2],h[3],h[4],h[5],h[6],h[7]))
    for e in h[8]: print("      ", e)
print("total:",len(hits))
