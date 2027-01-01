"""wav.py RAW [OUT.wav] -- measures a PS2X_AUDIODUMP recording (48 kHz stereo s16): level each second, clipped samples, gaps, clicks"""
import sys, wave
import numpy as np
a = np.fromfile(sys.argv[1], dtype='<i2'); a = a[:len(a) // 2 * 2].reshape(-1, 2); n = len(a)
if len(sys.argv) > 2:
    with wave.open(sys.argv[2], 'wb') as w: w.setnchannels(2); w.setsampwidth(2); w.setframerate(48000); w.writeframes(a.tobytes())
f = a.astype(np.float32) / 32768; m = f.mean(1); s = n // 48000
rms = np.sqrt((m[:s * 48000].reshape(s, -1) ** 2).mean(1))
print('%.1f s; level per second (dB):' % (n / 48000), ' '.join('%.0f' % (20 * np.log10(max(x, 1e-5))) for x in rms))
print('clipped samples', int((np.abs(a.astype(int)) >= 32767).sum()), '| peak %.2f' % np.abs(f).max())
z = np.flatnonzero(np.diff(np.concatenate([[0], (np.abs(a).max(1) == 0).view(np.int8), [0]]))); runs = z.reshape(-1, 2); loud = [(b / 48000, (e - b) / 48) for b, e in runs if 48 <= e - b < 24000 and b > 480 and e < n - 480 and rms[min(int(b / 48000), s - 1)] > .003]
print('dead gaps of 1-500 ms inside sound:', len(loud), ['%.2fs %.0fms' % x for x in loud[:10]])
d = np.abs(np.diff(f, axis=0)).max(1); env = np.convolve(d, np.ones(480) / 480, 'same'); c = np.flatnonzero((d > .25) & (d > 12 * env)); c = c[np.diff(np.concatenate([[-9999], c])) > 480]
print('clicks:', len(c), ['%.2fs' % (x / 48000) for x in c[:12]])
