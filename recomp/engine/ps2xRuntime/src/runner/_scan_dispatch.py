import os, re, sys

GEN = os.path.dirname(os.path.abspath(__file__))
LINE = re.compile(r'^\s*//\s*(0x[0-9a-fA-F]+):\s*(0x[0-9a-fA-F]+)\s+(\S+)\s*(.*?)\s*(\(Delay Slot\))?\s*$')

def parse(path):
    out = []
    with open(path, 'r', errors='replace') as f:
        for ln, line in enumerate(f, 1):
            if '//' not in line: continue
            m = LINE.match(line)
            if not m: continue
            try:
                out.append((ln, int(m.group(1),16), int(m.group(2),16), m.group(3), m.group(4)))
            except ValueError:
                pass
    return out

LOADSTORE = re.compile(r'^\$(\w+), (-?(?:0x)?[0-9a-fA-F]+)\(\$(\w+)\)$')
JALR = re.compile(r'^(?:\$(\w+), )?\$(\w+)$')

def imm(s):
    neg = s.startswith('-')
    if neg: s = s[1:]
    v = int(s,16) if s.lower().startswith('0x') else int(s)
    return -v if neg else v

files = sorted(f for f in os.listdir(GEN) if f.endswith('.cpp') and (f.startswith('func_') or f.startswith('FUN_')))

results = []
for fn in files:
    ins = parse(os.path.join(GEN, fn))
    if not ins: continue
    for i,(ln,a,e,mn,ops) in enumerate(ins):
        if mn != 'jalr': continue
        m = JALR.match(ops)
        if not m: continue
        tgt = m.group(2)
        # walk backwards up to 20 instrs to find what loaded tgt
        for j in range(i-1, max(-1, i-25), -1):
            ln2,a2,e2,mn2,ops2 = ins[j]
            if mn2 in ('lw','lwu','ld'):
                m2 = LOADSTORE.match(ops2)
                if m2 and m2.group(1) == tgt:
                    results.append((fn, ln2, hex(a2), hex(a), imm(m2.group(2)), m2.group(3), ops2))
                    break
            elif mn2 in ('addiu','addu','daddu','move','or','lui','andi','sll','srl','move','ori') :
                m2 = re.match(r'^\$(\w+)', ops2)
                if m2 and m2.group(1) == tgt:
                    break

# group by offset
from collections import defaultdict
byoff = defaultdict(list)
for r in results:
    byoff[r[4]].append(r)

print("=== jalr targets loaded by lw, grouped by struct offset ===")
for off in sorted(byoff):
    print("\n--- offset 0x%x  (%d sites) ---" % (off & 0xffffffff, len(byoff[off])))
    for r in byoff[off]:
        print("   %s:%d  lw@%s jalr@%s  [%s]" % (r[0], r[1], r[2], r[3], r[6]))
