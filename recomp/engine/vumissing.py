"""vumissing.py -- VU1 code images dumped in run/* that vunative/gen/table.inc has no translation for"""
import glob,hashlib,re,sys
sys.path.insert(0,'vunative'); from vutrans import key
t=open('vunative/gen/table.inc').read(); have={int(x,16) for x in re.findall(r'0x([0-9a-f]{12,16})',t)}; new={}
for f in glob.glob('run/*/vu1code_*.bin'):
    d=open(f,'rb').read()
    if len(d)==16384: d=d[:0x3f90]+bytes(112)                       # a routine in the tail is translated on its own (tails.inc)
    if len(d)==16384 and key(d) not in have: new.setdefault(key(d),[]).append(f)
print(len(have),'translated;',len(new),'missing')
for k,v in new.items(): print('%016x'%k,len(v),v[0].replace('\\','/'))
