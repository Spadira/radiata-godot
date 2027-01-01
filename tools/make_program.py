"""make_program.py FOLDER [--data FOLDER] [--godot GODOT.EXE]: makes the finished program (docs/package.md) and puts it into FOLDER, or renews the one that is there.
Replaced are only the program, its pack and the three texts; the program and pack of before go to FOLDER/before. data, data.txt, mods and saved games are never touched.
--data: writes data.txt with this place, if FOLDER has neither data nor data.txt.
Needs the templates in build/templates and Godot of the same version (GODOT of local.cmd)."""
import argparse, json, os, pathlib, re, shutil, subprocess
HERE = pathlib.Path(__file__).resolve().parent.parent; PORT = HERE / 'godot/port'; MADE = HERE / 'build/program'; NAME = 'RadiataStories-Godot'
TEXTS = ['README.txt', 'LICENSES.txt', 'version.txt']
p = argparse.ArgumentParser(); p.add_argument('folder'); p.add_argument('--data'); p.add_argument('--godot'); a = p.parse_args()
out = pathlib.Path(a.folder).resolve()
godot = a.godot or os.environ.get('GODOT') or re.search(r'(?mi)^set GODOT=(.+?)\s*$', (HERE / 'local.cmd').read_text(encoding='utf8'))[1]
template = HERE / 'build/templates/windows_release_x86_64.exe'
if not template.is_file(): raise SystemExit(f'{template} is missing (docs/package.md, 1385)')


def run(*args):
    """Godot without a window and with folders of its own, so that nobody's settings are touched; what it says."""
    own = HERE / 'build/godot'; own.mkdir(parents=True, exist_ok=True)
    r = subprocess.run([godot, '--headless', '--path', str(HERE / 'godot'), *args], stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=600,
                       env=dict(os.environ, APPDATA=str(own), LOCALAPPDATA=str(own)), creationflags=0x4000)
    said = r.stdout.decode('utf8', 'replace')
    bad = [l for l in said.splitlines() if re.search(r'SCRIPT ERROR|Parse Error|Export.*(fail|error)|cannot|not found', l, re.I)]
    if r.returncode or bad: raise SystemExit('\n'.join(bad or said.splitlines()[-15:]) + f'\nGodot did not finish: {args}')


version = re.search(r'const VERSION := "([\d.]+)"', (PORT / 'program.gd').read_text(encoding='utf8'))[1]
preset = (HERE / 'godot/export_presets.cfg').read_text(encoding='utf8')
if preset.count(f'_version="{version}.0"') != 2: raise SystemExit(f'export_presets.cfg does not say {version}.0 twice, as program.gd does')
# tables of data/ that the scripts name: what is there today must be there for the player
data = HERE / 'data'; needed = {'form.json'}  # written by Setup even when the developer uses an older data folder
# tables the game runs without: the reason why, and what the log says is missing then. Only those whose absence the scripts ask for, and that change nothing but the look
SPARED = {
    'battle/miracle_names.json': 'the names of miracles across the picture',             # miracle.gd _tell: without a name there is no title, the miracle works
    'battle/parts_story.json': 'movements of effects that scenes bring as somebody',     # parts.gd: asked for by file_exists; those parts stay as they are in the file
    'battle/parts_story_turn.json': 'how parts of such effects turn to the camera',        # parts.gd: asked for by file_exists; without it they stay as their movement has them
    'battle/looks.json': 'colours that attacks give the figures they send off or show',    # missiles.gd open: {} = every figure as its own file has it, hits and noises are the same
    'room_shapes.json': 'things of rooms that change their shape: doors of leaves, flowers, stems of lifts',      # room_shapes.gd of: {} = they stay as the file has them
    'surface_more.json': 'the glint of jewels, pictures that have slid at first, triangles of one colour',      # surface_more.gd of: {} = these stand still, begin at 0 and are shaded softly
    'shadow_rises.json': 'how far above a figure the light of its shadow begins',       # shadows.gd open, by a name put together there: {} = it begins at the mesh itself
    'figure_order.json': 'the drawing order of see-through parts of figures',            # figure_order.gd of: {} = Godot sorts them, as before there was a list
}
for f in [*HERE.glob('godot/*.gd'), *PORT.glob('*.gd')]:
    said = f.read_text(encoding='utf8')
    if f.name.endswith('_check.gd') or 'extends SceneTree' in said or f.name == 'catalog.gd': continue      # only for makers
    for name in re.findall(r'"([\w./-]+\.(?:json|png|bin|txt))"', said):
        for at in ('', 'battle/', 'sound/'):                # some scripts name a table without its folder (fight_data.gd, sound.gd)
            if (data / at / name).is_file(): needed.add(at + name)
needed -= SPARED.keys() | {'sound/japanese.json'}            # the Japanese voices: only who has that disc too has them, and nothing is said without them
if len(needed) < 50: raise SystemExit(f'only {len(needed)} tables found: is {data} there?')
(PORT / 'needed.json').write_text(json.dumps({'needed': sorted(needed), 'spared': SPARED}, indent=0) + '\n', encoding='utf8', newline='\n')
MADE.mkdir(parents=True, exist_ok=True)
for e in ['.exe', '.pck']: (MADE / (NAME + e)).unlink(missing_ok=True)
run('--import'); run('--export-release', 'Windows', str(MADE / (NAME + '.exe')))
run('-s', str(HERE / 'tools/engine_licenses.gd'), '--', str(MADE / 'LICENSES.txt'))
for e, least in [('.exe', 50e6), ('.pck', 1e6)]:
    if not (MADE / (NAME + e)).is_file() or (MADE / (NAME + e)).stat().st_size < least: raise SystemExit(f'{NAME}{e} was not made')
commit = subprocess.run(['git', '-C', str(HERE), 'describe', '--always', '--dirty'], capture_output=True, text=True).stdout.strip()
(MADE / 'version.txt').write_text(f'{version} ({commit})\n', encoding='utf8')
(MADE / 'README.txt').write_text((HERE / 'program/README.txt').read_text(encoding='utf8').replace('@VERSION@', version), encoding='utf8', newline='\r\n')
# into the folder: first everything beside the old, then in its place
out.mkdir(parents=True, exist_ok=True); names = [NAME + '.exe', NAME + '.pck', *TEXTS]
old = out / names[0]
if old.exists():
    try: old.open('r+b').close()                       # Windows refuses it while the program runs
    except OSError: raise SystemExit('The game is running: close it first. Nothing was changed.')
for n in names: shutil.copyfile(MADE / n, out / (n + '.new'))
if old.exists():
    (out / 'before').mkdir(exist_ok=True)
    for n in names[:2]: shutil.copyfile(out / n, out / 'before' / n)
for n in names: os.replace(out / (n + '.new'), out / n)
(out / 'mods').mkdir(exist_ok=True)
if a.data and not (out / 'data').exists() and not (out / 'data.txt').exists(): (out / 'data.txt').write_text(str(pathlib.Path(a.data)) + '\n', encoding='utf8')
print(f'{out}: {version} ({commit}), {len(needed)} tables needed, {sum((out / n).stat().st_size for n in names) / 1e6:.0f} MB')
