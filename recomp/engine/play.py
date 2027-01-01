"""Play the recompiled game: PLAY.bat [continue] [full] [logos] [plain] [saves] [STATE.rss | FILE.sav | room] [muted] [hidden]

Without arguments the title menu is there after a few seconds. 'continue' goes on from the newest save, 'logos' shows logos and poem first.
SAVE ANYWHERE: Save on the pages behind "Settings" or "Load" in the game's own menu (Triangle), or F5; every save is one file in run/play/saves.
  F5 = quick save, F8 = quick load. The beds and flags of the game work as well; their saves are ordinary files in run/play/mc0.
TURBO: F6, or the right stick pressed in, switches it on and off; F6 held = only as long as it is held.
WIDESCREEN: the game's own 16:9 mode is switched on or off to fit the shape of the window. F11 = borderless and back (or start with 'full');
windowed, borderless, full screen and the screen resolution are in Settings, page Picture. The picture is drawn as sharp as the window can show, without the trembling of a television signal, and doors open faster;
'plain' gives the console's own picture, pauses and start. 'saves' first copies the Radiata saves of the PCSX2 memory card (which is only read),
unless a save with that number is already there; then choose Continue. 'room' starts where Jack is first free to walk (Trainee's Room).
All keys and buttons can be changed: menu, Settings, page Buttons. At first: arrows = D-pad, WASD = stick, X = cross, C = circle, Z = square, V = triangle, Q/E = L1/R1, left/right Shift = L2/R2, Enter = start, Tab = select.
F1 = debugger, hold Esc = quit. A controller works too, as long as the game window is in front; it may be switched on later.
"""
import os, re, shutil, subprocess, sys
HERE = os.path.dirname(os.path.abspath(__file__)); RUN = os.path.join(HERE, 'run', 'play'); os.makedirs(RUN, exist_ok=True)
ISO = os.environ.get('RADIATA_ISO', '')
print(__doc__, flush=True)
if not os.path.exists(ISO): sys.exit('The disc image is not there: ' + ISO)
elf = os.path.join(RUN, 'radiata_combined.elf'); shutil.copyfile(os.path.join(HERE, '..', 'ps2recomp', 'banks', 'base', 'radiata_combined.elf'), elf)
drive = open(os.path.join(HERE, 'drive.py'), encoding='utf-8').read()                              # the settings of the test runs, so there is one list
env = dict(os.environ); env.update(re.findall(r"(PS2X_\w+)='([^']*)'", drive.split('env = dict(', 1)[1].split('for k in', 1)[0]))
for k in ('PS2X_PAD_INJECT', 'PS2X_PAD_FILE', 'PS2X_MUTE', 'PS2X_BANKSWAP', 'PS2X_FORCE_MENU30', 'PS2X_FORCE_BANK3', 'PS2X_FORCE_ENTRY'): env.pop(k, None)
env['PS2X_SKIPFMV'] = '0'            # the game plays its opening film itself, with sound; '1' lays a silent copy over the window (old makeshift)
env['PS2X_TITLE'] = 'Radiata Stories'
args = sys.argv[1:]
env.update(PS2X_SAVES=os.path.join(RUN, 'saves'), PS2X_SETTINGS=os.path.join(RUN, 'settings.ini'), PS2X_TEXTURES=os.path.join(HERE, 'textures'))
env['PS2X_MODS'] = os.path.join(HERE, '..', '..', 'mods')     # changed rooms; switched on in the menu (menu, Settings, Play)
if 'plain' in args: env.update(PS2X_SCALE='1', PS2X_FASTLOAD='0')
else: env.update(PS2X_SCALE='0', PS2X_WIDE='auto', PS2X_WINDOW='1600x900', PS2X_OWNMENUS='1')
if 'plain' not in args and 'logos' not in args: env['PS2X_QUICKSTART'] = '440'     # ticks until the title menu stands
if 'muted' in args: env['PS2X_MUTE'] = '1'
if 'full' in args: env['PS2X_FULLSCREEN'] = '1'
if 'saves' in args:
    new = os.path.join(RUN, 'pcsx2_saves'); subprocess.run([sys.executable, os.path.join(HERE, 'mcread.py'), os.path.expanduser(r'~\Documents\PCSX2\memcards\Mcd001.ps2'), 'BASLUS-21262', new], check=True)
    for n in os.listdir(new):
        if not os.path.exists(os.path.join(RUN, 'mc0', n)): shutil.copytree(os.path.join(new, n), os.path.join(RUN, 'mc0', n))
state = os.path.join(HERE, 'run', 'm2', 'state_p004000.rss') if 'room' in args else next((os.path.abspath(a) for a in args if a.endswith(('.rss', '.sav'))), None)
if 'continue' in args:
    new = sorted((f.path for f in os.scandir(env['PS2X_SAVES']) if f.name.endswith('.sav')), key=os.path.getmtime) if os.path.isdir(env['PS2X_SAVES']) else []
    if new: state = new[-1]
    else: print('There is no save yet; starting normally.')
if state: env['PS2X_LOADSTATE'] = state
tool = os.path.join(env['PS2X_MODS'], '..', 'tools', 'engine_convert.py')                          # changed models of mods, those that are new
if os.path.exists(tool):
    try: subprocess.run([sys.executable, tool, 'stale', env['PS2X_MODS']], timeout=120, env=dict(os.environ, PYTHONUTF8='1', RADIATA_ISO=ISO, RADIATA_DISC=os.environ.get('RADIATA_DISC', r'path/to/extracted')))
    except (OSError, subprocess.SubprocessError) as e: print('Models of mods are not taken over:', e)
si = subprocess.STARTUPINFO()
if 'hidden' in args: si.dwFlags = 1; si.wShowWindow = 7
p = subprocess.Popen([os.path.join(HERE, 'build', 'ps2xRuntime', 'ps2EntryRunner.exe'), elf, ISO], cwd=RUN, env=env, startupinfo=si, stdout=subprocess.DEVNULL, stderr=subprocess.PIPE)
print('process', p.pid, flush=True)
keep = re.compile(rb'run\] |gssoft|state\]|bank|native|rror|xception|issing|rash|FAILED')          # always; of any other kind of line the first 100
seen = {}
def wanted(line):
    if keep.search(line): return True
    kind = re.sub(rb'[0-9A-F]+', b'', line)[:18]; seen[kind] = seen.get(kind, 0) + 1
    return seen[kind] <= 100
left = 40 << 20
with open(os.path.join(RUN, 'play.log'), 'wb') as log:
    for line in p.stderr:
        if left > 0 and line.strip() and wanted(line): log.write(line[:400].rstrip() + b'\n'); log.flush(); left -= len(line)
print('ended, exit code', p.wait(), '- log in', os.path.join(RUN, 'play.log'))
