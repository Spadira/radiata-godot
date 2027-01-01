import os, re, sys, collections

GEN = os.path.dirname(os.path.abspath(__file__))
LINE = re.compile(r'^\s*//\s*(0x[0-9a-fA-F]+):\s*(0x[0-9a-fA-F]+)\s+(\S+)\s*(.*?)\s*(\(Delay Slot\))?\s*$')

def parse(path):
    out = []
    with open(path, 'r', errors='replace') as f:
        for ln, line in enumerate(f, 1):
            if '//' not in line: continue
            m = LINE.match(line)
            if not m: continue
            a, e, mn, ops = m.group(1), m.group(2), m.group(3), m.group(4)
            try:
                ai = int(a, 16); ei = int(e, 16)
            except ValueError:
                continue
            out.append((ln, ai, ei, mn, ops))
    return out

files = sorted(f for f in os.listdir(GEN) if f.endswith('.cpp') and (f.startswith('func_') or f.startswith('FUN_')))
print("files:", len(files), file=sys.stderr)

LUI = re.compile(r'^\$(\w+), (0x[0-9a-fA-F]+|\d+)$')
ADDIU = re.compile(r'^\$(\w+), \$(\w+), (-?(?:0x)?[0-9a-fA-F]+)$')
LOADSTORE = re.compile(r'^\$(\w+), (-?(?:0x)?[0-9a-fA-F]+)\(\$(\w+)\)$')

def imm(s):
    neg = s.startswith('-')
    if neg: s = s[1:]
    v = int(s, 16) if s.lower().startswith('0x') else int(s)
    return -v if neg else v

LO = 0x340000
HI = 0x360000

mat_hits = []      # address materializations into table range
stride12 = []      # *12 idioms
jalr_files = set()

for fn in files:
    p = os.path.join(GEN, fn)
    ins = parse(p)
    if not ins: continue
    has_jalr = any(i[3] == 'jalr' for i in ins)
    if has_jalr: jalr_files.add(fn)

    # --- address materialization: lui rX,H  ... addiu/ori rY,rX,L within 8 instrs
    for i, (ln, a, e, mn, ops) in enumerate(ins):
        if mn != 'lui': continue
        m = LUI.match(ops)
        if not m: continue
        reg, hs = m.group(1), m.group(2)
        h = imm(hs)
        base = (h << 16) & 0xffffffff
        if not (LO - 0x10000 <= base <= HI): continue
        found = False
        for j in range(i+1, min(i+10, len(ins))):
            ln2, a2, e2, mn2, ops2 = ins[j]
            if mn2 in ('addiu', 'ori', 'daddiu'):
                m2 = ADDIU.match(ops2)
                if m2 and m2.group(2) == reg:
                    val = (base + imm(m2.group(3))) & 0xffffffff
                    if LO <= val < HI:
                        mat_hits.append((fn, ln2, hex(a2), 'CONST', hex(val), mn2, ops2))
                        found = True
            elif mn2 in ('lw','lwu','lq','ld','sw','lh','lbu'):
                m2 = LOADSTORE.match(ops2)
                if m2 and m2.group(3) == reg:
                    val = (base + imm(m2.group(2))) & 0xffffffff
                    if LO <= val < HI:
                        mat_hits.append((fn, ln2, hex(a2), mn2.upper(), hex(val), mn2, ops2))
                        found = True

    # --- *12 stride idioms
    for i in range(len(ins)-2):
        w = ins[i:i+4]
        mns = [x[3] for x in w]
        opss = [x[4] for x in w]
        # pattern A: sll t,x,1 ; addu t,t,x ; sll t,t,2
        # pattern B: sll a,x,3 ; sll b,x,2 ; addu c,a,b
        # pattern C: sll t,x,2 ; addu t,t,x ; sll t,t,1  (=(4x+x)*2=10x, no) skip
        try:
            if mns[0] == 'sll' and mns[1] in ('addu','daddu','add') and mns[2] == 'sll':
                s0 = ADDIU.match(opss[0]); s2 = ADDIU.match(opss[2])
                if s0 and s2:
                    if imm(s0.group(3)) == 1 and imm(s2.group(3)) == 2:
                        stride12.append((fn, w[0][0], hex(w[0][1]), 'x*12 (sll1+addu+sll2)'))
                    elif imm(s0.group(3)) == 2 and imm(s2.group(3)) == 1:
                        stride12.append((fn, w[0][0], hex(w[0][1]), 'x*10?'))
            if mns[0] == 'sll' and mns[1] == 'sll' and mns[2] in ('addu','daddu','add'):
                s0 = ADDIU.match(opss[0]); s1 = ADDIU.match(opss[1])
                if s0 and s1 and {imm(s0.group(3)), imm(s1.group(3))} == {2,3}:
                    stride12.append((fn, w[0][0], hex(w[0][1]), 'x*12 (sll3+sll2+addu)'))
        except Exception:
            pass

print("\n===== ADDRESS MATERIALIZATION into 0x%06x..0x%06x =====" % (LO, HI))
for h in sorted(set(mat_hits), key=lambda t: t[4]):
    print("%s:%d  @%s  %s -> %s   [%s %s]" % (h[0], h[1], h[2], h[3], h[4], h[5], h[6]))

print("\n===== x*12 STRIDE IDIOMS =====")
for s in stride12:
    mark = " <== HAS JALR" if s[0] in jalr_files else ""
    print("%s:%d  @%s  %s%s" % (s[0], s[1], s[2], s[3], mark))
print("\ntotal stride hits:", len(stride12))
