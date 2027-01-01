import os, re, sys
GEN = os.path.dirname(os.path.abspath(__file__))
LINE = re.compile(r'^\s*//\s*(0x[0-9a-fA-F]+):\s*(0x[0-9a-fA-F]+)\s+(\S+)')

SUS_MN = set(['tge','tgeu','tlt','tltu','teq','tne','tgei','tgeiu','tlti','tltiu','teqi','tnei',
              'syscall','break','sync','cache','pref','mfsa','mtsa','dbreak','ei','di'])

rows=[]
files = sorted(f for f in os.listdir(GEN) if f.endswith('.cpp') and (f.startswith('func_') or f.startswith('FUN_')))
for fn in files:
    total=0; word=0; sus=0; ptr=0; ffff=0; zero=0; lo=None; hi=None
    with open(os.path.join(GEN,fn),'r',errors='replace') as f:
        for line in f:
            if '// 0x' not in line: continue
            m=LINE.match(line)
            if not m: continue
            try:
                a=int(m.group(1),16); e=int(m.group(2),16)
            except ValueError: continue
            mn=m.group(3)
            total+=1
            if lo is None or a<lo: lo=a
            if hi is None or a>hi: hi=a
            if '.word' in line: word+=1
            if mn in SUS_MN: sus+=1
            if 0x100000 <= e <= 0x420000: ptr+=1
            if e==0xffffffff: ffff+=1
            if e==0: zero+=1
    if total<8: continue
    bad = word+sus+ptr+ffff
    rows.append((bad/total, total, word, sus, ptr, ffff, zero, fn, lo, hi))

rows.sort(reverse=True)
print("ratio  total  .word  trap  ptr  ffff  zero   file                              range")
n=0
for r in rows:
    if r[0] < 0.12: break
    n+=1
    print("%.3f  %6d %6d %5d %5d %5d %5d   %-38s %s-%s" % (r[0],r[1],r[2],r[3],r[4],r[5],r[6],r[7],hex(r[8]),hex(r[9])))
print("\nfunctions with >=12%% data-like content:", n, "of", len(rows))

# total bytes covered by those
tot=0
for r in rows:
    if r[0] < 0.12: break
    tot += (r[9]-r[8]+4)
print("bytes in those functions: 0x%x (%d KB)" % (tot, tot//1024))
