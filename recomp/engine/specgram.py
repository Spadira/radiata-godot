"""specgram.py OUT.png RAW... -- spectrograms (0-8 kHz, log level) of PS2X_AUDIODUMP recordings, one row each"""
import sys, numpy as np
from PIL import Image
R=[]
for f in sys.argv[2:]:
    a=np.fromfile(f,'<i2'); a=a[:len(a)//2*2].reshape(-1,2).mean(1)/32768; h=960; n=4096
    k=np.arange(0,len(a)-n,h); S=np.abs(np.fft.rfft(a[k[:,None]+np.arange(n)]*np.hanning(n),axis=1))[:,:683]
    d=np.clip((20*np.log10(S+1e-6)+20)/70,0,1)[:, ::-1].T
    im=Image.fromarray((d*255).astype('u1')).resize((1500,230)); R.append(np.asarray(im)); R.append(np.full((6,1500),255,'u1'))
Image.fromarray(np.vstack(R)).save(sys.argv[1])
