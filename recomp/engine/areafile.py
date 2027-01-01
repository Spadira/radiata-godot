"""areafile.py -- which disc file (extracted/kods/NNNN) holds each visited area's script, from run/areas.txt"""
import glob,os
from concurrent.futures import ProcessPoolExecutor
R='path/to/extracted/kods/'
P=[(os.path.basename(k),open(k+'/0001_slz3_kods/0000_bin.bin','rb').read()) for k in sorted(glob.glob(R+'0[2-5]*')) if os.path.exists(k+'/0001_slz3_kods/0000_bin.bin')]
def one(l):
    v,f=l.split(); d=open(f,'rb').read()[0x1c:0x1c+(32<<20)]
    return v,f,[k for k,b in P if len(b)>64 and b[:4]==b'EVD\1'[:0]+b[:4] and b in d]
if __name__=='__main__':
    with ProcessPoolExecutor(6) as ex:
        for v,f,k in ex.map(one,[l for l in open('run/areas.txt') if len(l.split())==2]): print(v,f,*[x[:4] for x in k])
