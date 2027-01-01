"""shiftpics.py OLD NEW FROM TO -- for every picture of NEW: the most similar picture of OLD within 6 numbers (needs PS2X_SOFTSHOT_EVERY=1)"""
import sys,glob,numpy as np
from PIL import Image
a,b=int(sys.argv[3]),int(sys.argv[4])
L=lambda t,x,y:{int(f[-10:-4]):np.asarray(Image.open(f).convert('RGB'))[::2].astype(np.int16) for f in glob.glob('run/%s/soft_p*.ppm'%t) if x<=int(f[-10:-4])<=y}
A,B=L(sys.argv[1],a-6,b+6),L(sys.argv[2],a,b); eq={}; rest=[]
for k,v in sorted(B.items()):
    c=min(((int((np.abs(v-A[j]).max(2)>8).sum()),abs(j-k),j) for j in range(k-6,k+7) if j in A),default=None)
    if c is None: continue
    if (v==A[c[2]]).all(): eq[c[2]-k]=eq.get(c[2]-k,0)+1
    else: rest.append((k,c[2]-k,c[0],int(np.abs(v-A[c[2]]).max())))
print(len(B),'pictures; equal at shift:',eq,'; not equal:',len(rest),'(number, best shift, pixels off by more than 8, most)',rest[:14])
