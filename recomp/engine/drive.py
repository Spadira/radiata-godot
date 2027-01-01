"""Boot the recompiled game and walk it to the field: python drive.py [SECONDS] [TAG] [NAME=VALUE ...]

Buttons go through the runtime's pad file, never through the PC's keyboard. Nothing in the game is forced.
PS2X_SAVESTATE=3000,3300 writes run/TAG/state_p003000.rss and so on; PS2X_LOADSTATE=run/TAG/state_p003300.rss jumps straight
there (the window has F5 = save, F8 = load). RUNNER=FOLDER uses another build.
With 'cross', a loaded run presses CROSS through dialogue.
Prints the scene ladder, the bank switches and any missing functions.
"""
import ctypes, glob, os, re, shutil, subprocess, sys, time
HERE = os.path.dirname(os.path.abspath(__file__)); RUN = os.path.join(HERE, 'run', sys.argv[2] if len(sys.argv) > 2 else 'run'); os.makedirs(RUN, exist_ok=True)   # each run has its own memory cards
for _old in glob.glob(os.path.join(RUN, 'soft_*.ppm')): os.remove(_old)      # pictures an earlier run with this name left; saved states stay
ELF = os.path.join(HERE, '..', 'ps2recomp', 'banks', 'base', 'radiata_combined.elf')
ISO = os.environ.get('RADIATA_ISO', '')
cap = float(sys.argv[1]) if len(sys.argv) > 1 else 300; tag = sys.argv[2] if len(sys.argv) > 2 else 'run'

class LII(ctypes.Structure): _fields_ = [('n', ctypes.c_uint), ('t', ctypes.c_uint)]
li = LII(8, 0); ctypes.windll.user32.GetLastInputInfo(ctypes.byref(li)); idle = (ctypes.windll.kernel32.GetTickCount() - li.t) / 1000
print('PC idle for %d s' % idle)
if idle < 120 and 'force' not in sys.argv: sys.exit('someone is at the PC, not starting')
elf = os.path.join(RUN, 'radiata_combined.elf'); shutil.copyfile(ELF, elf)
pad = os.path.join(RUN, tag + '_pad.txt'); open(pad, 'w').write('0\n'); err = os.path.join(RUN, tag + '.err')
env = dict(os.environ, PS2X_PAD_INJECT='6', PS2X_PAD_FILE=pad, PS2X_SKIPFMV='0', PS2X_NORASTER='1', PS2X_LATE_RASTER='1', PS2X_GSQUEUE='1',
           PS2X_QUEUECAP='4096', PS2X_REPLAYSYNC='1', PS2X_SPRALIAS='1', PS2X_TRISTQ='1', PS2X_TRICLUT='1', PS2X_GSBACKEND='soft', PS2X_VKGS='1',
           PS2X_GLREPLAY='1', PS2X_VKPRESENT='1', PS2X_MUTE='1', PS2X_PSM4H='1', PS2X_TRIMAX='1000000',
           PS2X_NOFPSCAP='1', PS2X_PACESPIN='1', PS2X_PAD_ANYPORT='1', PS2X_PRESRC='600')
for k in ('PS2X_BANKSWAP', 'PS2X_FORCE_MENU30', 'PS2X_FORCE_BANK3', 'PS2X_FORCE_ENTRY'): env.pop(k, None)
env.update(a.split('=', 1) for a in sys.argv[3:] if '=' in a)
loading = 'PS2X_LOADSTATE' in env                       # a state is loaded early: no walk through the menu
if loading and not os.path.isabs(env['PS2X_LOADSTATE']): env['PS2X_LOADSTATE'] = os.path.join(HERE, env['PS2X_LOADSTATE'])
si = subprocess.STARTUPINFO(); si.dwFlags = 1; si.wShowWindow = 7                 # minimised, not activated
p = subprocess.Popen([os.path.join(HERE, env.get('RUNNER', r'build\ps2xRuntime'), 'ps2EntryRunner.exe'), elf, ISO], cwd=RUN, env=env, startupinfo=si,
                     stdout=open(os.path.join(RUN, tag + '.out'), 'wb'), stderr=open(err, 'wb'))
t0 = time.time(); text = ''; pos = 0; scenes = []; presses = 0; up = False
def more():
    global text, pos
    with open(err, 'rb') as f: f.seek(pos); d = f.read(); pos += len(d); text += d.decode('utf-8', 'replace')
    for m in re.finditer(r'\[arg\+0x14\]=0x([0-9A-Fa-f]+)', d.decode('utf-8', 'replace')):
        if not scenes or scenes[-1][1] != m.group(1): scenes.append((int(time.time() - t0), m.group(1))); print('  %4d s  scene 0x%s' % scenes[-1], flush=True)
def write(m): open(pad, 'w').write(m + '\n')
def send(mask, limit=60):
    """press until the game itself has read it, then release the same way"""
    for m in (mask, '0'):
        pat = '[padinj] mask=0x%s ' % (m.lstrip('0') or '0'); n = text.count(pat); write(m); t = time.time()
        while text.count(pat) == n:
            if time.time() - t > limit or p.poll() is not None: write('0'); return False
            time.sleep(.2); more()
    return True
while time.time() - t0 < cap and p.poll() is None:
    time.sleep(.02 if 'h0' in globals() else 1); more(); s = {x for _, x in scenes}
    if '[state] FAILED loading' in text: p.kill(); sys.exit('STOPPED, the save state did not load: ' + re.search(r'FAILED loading [^\r\n]*', text).group(0))   # otherwise the game just boots and looks like progress
    if '62' in s:                                        # in the field code: with 'skip', press through the intro
        if 'skip' in sys.argv: send('4000', 8); time.sleep(.6)      # not START: that pauses a cutscene
        continue
    if loading:
        h = next((x[5:] for x in sys.argv if x.startswith('hold=')), None)      # "hold=0000 80 00,0000 FF 80": buttons and left stick, a second and a half each, in turn
        if h and '[state] loaded' in text:                # a fourth number is another length in seconds; 'once' plays the list one time
            steps = [(x.split() + ['1.5'])[:4] for x in h.split(',')]; g = globals(); g.setdefault('h0', time.time()); at = time.time() - h0
            total = sum(float(x[3]) for x in steps); at = min(at, total - .01) if 'once' in sys.argv else at % total
            for x in steps:
                if at < float(x[3]): break
                at -= float(x[3])
            now = ' '.join(x[:3])
            if now != g.get('last'): write(now); g['last'] = now
            time.sleep(.03); continue
        if 'cross' in sys.argv and '[state] loaded' in text: send('4000', 8); time.sleep(.6)      # with 'cross': answer the dialogue
        continue
    if '71' in s:
        if not up: up = '[padinj] mask=0x10 ' in text or send('0010')
        else: send('4000')
        print('  %4d s  menu: up=%s' % (time.time() - t0, up), flush=True); time.sleep(2)
    elif '32' in s and presses < 30: presses += 1; write('4000' if presses % 2 else '0008'); time.sleep(.6); write('0'); time.sleep(3)
print('ended after %d s, exit code %s' % (time.time() - t0, p.poll()))
if p.poll() is None: p.kill()
more()
print('scenes:', ' -> '.join(x for _, x in scenes))
for l in text.splitlines():
    if l.startswith('[bank]'): print(l)
miss = re.findall(r'[^\n]*(?:issing function|no function|MISSING|nimplemented)[^\n]*', text)
print('missing-function lines:', len(miss)); [print('  ', l[:200]) for l in miss[:12]]
print('log', len(text) // 1024, 'KB'); print('\n'.join(x[:200] for x in text.splitlines()[-8:]))
