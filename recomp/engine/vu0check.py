"""vu0check.py -- logged calls of the perspective program (address 0) against the arithmetic it should do"""
import numpy as np
np.set_printoptions(precision=6,suppress=True,linewidth=140)
all=0
L=np.frombuffer(open('run/foc/vu0.log','rb').read(),'<f4').reshape(-1,69,4); bad=n=0
for a in L:
    if a[0].view('<u4')[0]!=0 and not all: continue
    I,O=a[1:35],a[35:69]
    if not I[5].any(): continue
    v=I[1]*I[5][0]+I[2]*I[5][1]+I[3]*I[5][2]+I[4]*I[5][3]; q=1/v[3] if v[3] else 0; want=np.array([v[0]*q,v[1]*q,v[2]*q,q]); n+=1
    ok=np.allclose(O[6],want,rtol=1e-4)
    if not ok:
        bad+=1
        if bad<4: print('in vf5',I[5],'w',v[3],'\n  got ',O[6],'Q before %g after %g'%(I[33,0],O[33,0]),'\n  want',want)
print(n,'calls',bad,'wrong')
