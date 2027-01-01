"""gsrec2gs.py RECORDING.bin [OUT.gs] -- turn a PS2X_GSDUMP recording into a PCSX2 .gs dump.
The dump and state headers come from any real dump of the game (PCSX2, Ctrl+Shift+F8)."""
import glob, os, struct, sys, zstandard
tpl = sorted(glob.glob(os.path.expanduser('~/Documents/PCSX2/snaps/*SLUS-21262*.gs.zst')))[0]
t = zstandard.ZstdDecompressor().stream_reader(open(tpl, 'rb')).read(6 << 20)
hs, = struct.unpack_from('<I', t, 4); at = 8 + hs; full = zstandard.ZstdDecompressor().stream_reader(open(tpl, 'rb')).read(at + 4194813)[at:]
head, tail = full[:425], full[-84:]          # registers | 4 MiB of GS memory | path tags and Q
r = open(sys.argv[1], 'rb').read(); assert r[:4] == b'GSRC'
out = sys.argv[2] if len(sys.argv) > 2 else sys.argv[1][:-4] + '.gs'
open(out, 'wb').write(t[:8 + hs] + head + r[4:4 + (4 << 20)] + tail + r[4 + (4 << 20):]); print(out, len(r))
