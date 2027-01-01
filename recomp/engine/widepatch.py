"""21:9 in the recompiled code:  python widepatch.py      (again after every regeneration of ps2xRuntime/src/runner; harmless when done already)
The game knows 4:3 and 16:9. Flat pictures are squeezed by one number in memory (EeScheduler::followWindow writes it); the few places where the
ratio stands in the code itself are changed here: after the instruction that loads it, another value if g_ultraWide."""
import glob, os, re, struct
f32 = lambda x: struct.unpack('<I', struct.pack('<f', x))[0]
WIDE = 16 / 9                                                    # 21:9 (64:27) is this much wider than 4:3, as 16:9 is 4/3 wider
PLACES = [('func_0027A3F0_*', '27a494', 2, f32(2.30), 'angle seen across; chosen so that up and down stay as in 16:9'), ('func_0027A3F0_*', '27a4dc', 3, f32(WIDE), 'shape'),
          ('func_002EE7E0_*', '2ee888', 2, f32(WIDE), 'angle and shape for what may be left out'), ('func_002FE4E0_*', '2ff560', 2, f32(WIDE), 'positions of flat pictures'),
          ('func_0031ECA0_*', '31efc8', 5, 569, 'how far from the middle something counts as visible'), ('func_00390[67]*', '39070[04]|3906fc', 4, (-533) & 0xFFFFFFFF, 'starting place off the screen')]
R = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'ps2xRuntime', 'src', 'runner')
for pat, at, reg, value, why in PLACES:
    for p in glob.glob(os.path.join(R, pat)):
        s = open(p, 'rb').read().decode('utf-8'); nl = '\r\n' if '\r\n' in s else '\n'
        need = r'addiu       \$a0, \$a0, -0x6B' if reg == 4 else ''
        m = re.search(r'    // 0x(%s): 0x\w+  %s[^\n]*\n(    ctx->pc[^\n]*\n)(    SET_GPR[^\n]*\n)' % (at, need or r'[^\n]*'), s)
        if not m: print('no place in', os.path.basename(p)); continue
        if s[m.end():].startswith('    if (g_ultraWide)'): print('done already', os.path.basename(p), m[1]); continue
        s = s[:m.end()] + '    if (g_ultraWide) SET_GPR_S32(ctx, %d, (int32_t)0x%Xu);   // widepatch.py: %s' % (reg, value, why) + nl + s[m.end():]
        if 'extern bool g_ultraWide;' not in s: i = s.index('void func_'); s = s[:i] + 'extern bool g_ultraWide;' + nl + s[i:]
        open(p, 'wb').write(s.encode('utf-8')); print('changed', os.path.basename(p), m[1])
