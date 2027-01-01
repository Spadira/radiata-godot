"""make.py FOLDER [--program FOLDER] [--iso IMAGE] -- puts the download for players together (docs/setup.md): FOLDER/Radiata Stories and beside it the zip and its check sum.
--program: what tools/make_program.py has made; without it only the setup part is made, for tests. --iso: writes the fingerprint of the American disc into setup/disc.json, once.
What comes from elsewhere is listed below with its place and check sum; it is loaded once into build/setup/downloads. Needs Visual Studio's C++ for the window."""
import argparse, ast, hashlib, json, math, os, pathlib, re, shutil, subprocess, sys, urllib.request, zipfile
HERE = pathlib.Path(__file__).resolve().parent
ROOT, WORK, NAME = HERE.parent, HERE.parent / 'build/setup', 'Radiata Stories'
sys.path.insert(0, str(HERE))
import batch, work

TIME = ''                                                               # what the READ ME says about how long it takes
# name, version, where from, check sum, source code, licence
PARTS = [
    ('Python', '3.13.15', 'https://www.python.org/ftp/python/3.13.15/python-3.13.15-embed-amd64.zip', 'd1f04d990aee1253d8569e8e5104e30fa9f5fa830899f14843448872d936a2cf',
     'https://www.python.org/downloads/release/python-31315/', 'PSF License'),
    ('numpy', '2.5.1', 'https://files.pythonhosted.org/packages/10/70/800b3fca480af32df9e8ea9f3d4a0c8feb4b32d7f195d174eabbda4829ad/numpy-2.5.1-cp313-cp313-win_amd64.whl',
     '6c3fe51bc6a16453d452997053454f309e8e0ed7b42d6b361ce4ac8c32913d74', 'https://github.com/numpy/numpy/tree/v2.5.1', 'BSD License, with parts under licences of their own'),
    ('Pillow', '12.3.0', 'https://files.pythonhosted.org/packages/a6/9b/7a58e61d62be561da3a356fe2384d4059a6345fc130e23ef1c36a5b81d24/pillow-12.3.0-cp313-cp313-win_amd64.whl',
     '1cca606cd25738df4ed873d5ad46bbdb3d83b5cbca291f6b4ff13a4df6b0bbe8', 'https://github.com/python-pillow/Pillow/tree/12.3.0', 'MIT-CMU License, with parts under licences of their own'),
    ('FFmpeg', 'n9.1-70-g8012bd6348', 'https://github.com/FFmpeg-Builds/FFmpeg-Builds/releases/download/autobuild-2026-12-31-12-43/ffmpeg-n9.1-70-g8012bd6348-win64-lgpl-shared-9.1.zip',
     'c673ee8c24b61fcbbd7dba23e7f18a30dd4087f995c728b647ad2e4f2faab6bb', 'https://github.com/FFmpeg/FFmpeg/tree/8012bd6348, built with https://github.com/FFmpeg-Builds/FFmpeg-Builds/tree/autobuild-2026-12-31-12-43',
     'GNU Lesser General Public License; the parts that stand under the GPL are not in this build'),
]


def loaded(url, sha):
    """a file from elsewhere, checked"""
    path = WORK / 'downloads' / url.split('/')[-1]
    if not path.is_file():
        path.parent.mkdir(parents=True, exist_ok=True)
        with urllib.request.urlopen(url) as r, open(path, 'wb') as f:
            shutil.copyfileobj(r, f)
    if hashlib.sha256(path.read_bytes()).hexdigest() != sha:
        raise SystemExit(f'{path} is not the file it should be')
    return zipfile.ZipFile(path)


def take(z, to, want):
    """unpacks what want(name) gives a place for"""
    for n in z.namelist():
        at = want(n)
        if at and not n.endswith('/'):
            (to / at).parent.mkdir(parents=True, exist_ok=True)
            (to / at).write_bytes(z.read(n))


def parts(to):
    """Python with numpy and Pillow, ffmpeg, and their licences"""
    python, numpy, pillow, ffmpeg = [loaded(p[2], p[3]) for p in PARTS]
    site = to / 'python/packages'
    take(python, to, lambda n: 'python/' + n)
    spare = re.compile(r'(^|/)(tests?|f2py|_pyinstaller|doc)/|\.(pyi|lib|a|h|c|pxd|pyx)$|py\.typed$')      # only for those who build or check numpy
    take(numpy, site, lambda n: None if spare.search(n) and 'licenses' not in n else n)
    take(pillow, site, lambda n: None if spare.search(n) and 'licenses' not in n else n)
    take(ffmpeg, to, lambda n: 'ffmpeg/' + n.split('/')[-1] if '/bin/' in n and 'ffplay' not in n else None)
    (to / 'licenses').mkdir(parents=True, exist_ok=True)
    note = next((to / 'python').glob('*._pth'))
    note.write_text(note.read_text().split('#')[0].strip() + '\npackages\n', newline='\r\n')
    shutil.copyfile(HERE / 'gpl-3.0.txt', to / 'licenses/GPL-3.txt')            # the LGPL is an addition to it and has to be read with it
    told = ['What lies in the folder "setup" beside our own programs. All of it is unchanged; parts of numpy that only builders need were left out.', '']
    for (name, version, url, sha, source, licence), text in zip(PARTS, (python.read('LICENSE.txt'), None, None, ffmpeg.read(next(n for n in ffmpeg.namelist() if n.endswith('/LICENSE.txt'))))):
        if text:
            (to / 'licenses' / (name + '.txt')).write_bytes(text)
        where = f'licenses/{name}.txt' if text else f'python/packages/{name.lower()}-{version}.dist-info/licenses'
        told += [f'{name} {version}', f'  licence  {licence}: {where}', f'  from     {url}', f'  sha256   {sha}', f'  source   {source}', '']
    (to / 'licenses/PARTS.txt').write_text('\n'.join(told), encoding='utf8', newline='\r\n')


def needed(names):
    """the tools and everything of ours they import"""
    found, left = set(), list(names)
    while left:
        n = left.pop()
        for path in (ROOT / 'tools' / n, ROOT / 'tools/game_files' / n):           # both folders have a disc.py, and some tools use both
            if not path.is_file() or path in found:
                continue
            found.add(path)
            for x in ast.walk(ast.parse(path.read_text(encoding='utf8'))):
                left += [a.name.split('.')[0] + '.py' for a in x.names] if isinstance(x, ast.Import) else [x.module.split('.')[0] + '.py'] if isinstance(x, ast.ImportFrom) and x.module else []
    return sorted(found)


def ours(to):
    """our tools, as they are in the project"""
    steps, _ = batch.steps((ROOT / 'SETUP.cmd').read_text(encoding='utf8'), {'ROOMS': '', 'RADIATA_ISO': 'x', 'RADIATA_DISC': 'x', 'RADIATA_ISO_JAPAN': 'x'}, 'x')
    for path in needed([s.tool.split('/')[-1] for s in steps if s.tool != 'make_example_mod.py']) + [ROOT / 'godot/port/program.gd', ROOT / 'SETUP.cmd', *(HERE / n for n in ('batch.py', 'step.py', 'order.json'))]:
        if path.is_file():
            at = to / (path.name if path.parent in (ROOT, HERE) else path.relative_to(ROOT))
            at.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(path, at)
    (to / 'work.py').write_text((HERE / 'work.py').read_text(encoding='utf8').replace('@SHA@', json.loads((HERE / 'disc.json').read_text())['sha256']), encoding='utf8', newline='\n')
    form = int(re.search(r'const DATA_FORM := (\d+)', (ROOT / 'godot/port/program.gd').read_text(encoding='utf8'))[1])
    (to / 'needed.json').write_text(json.dumps({'form': form, 'needed': json.loads((ROOT / 'godot/port/needed.json').read_text())['needed']}, indent=0), newline='\n')
    unknown = [s.key for s in steps if s.tool != 'make_example_mod.py' and s.key.split('#')[0] not in json.loads((to / 'order.json').read_text())] if (to / 'order.json').is_file() else ['all']
    if unknown:
        print('not measured yet, so these wait for all before them (setup/measure.py):', ', '.join(unknown))


def window(to):
    """Radiata Stories Setup.exe"""
    made = WORK / 'window'; made.mkdir(parents=True, exist_ok=True)
    version = re.search(r'const VERSION := "([\d.]+)"', (ROOT / 'godot/port/program.gd').read_text(encoding='utf8'))[1]
    vs = r'C:\Program Files\Microsoft Visual Studio\2022\Community\VC\Auxiliary\Build\vcvars64.bat'
    for n in ('window.cpp', 'window.rc', 'window.manifest'):
        (made / n).write_text((HERE / n).read_text(encoding='utf8').replace('@VERSION@', version).replace('@COMMAS@', version.replace('.', ',')), encoding='utf8')
    shutil.copyfile(ROOT / 'godot/port/pictures/program.ico', made / 'program.ico')
    (made / 'make.cmd').write_text(f'@call "{vs}" >nul\n@cd /d "%~dp0"\n@rc /nologo window.rc && cl /nologo /utf-8 /std:c++20 /EHsc /O2 /MT /W3 /Brepro window.cpp window.res /Fe:setup.exe /link /SUBSYSTEM:WINDOWS /MANIFEST:EMBED /MANIFESTUAC:NO /MANIFESTINPUT:window.manifest /Brepro\n')
    r = subprocess.run(['cmd', '/c', str(made / 'make.cmd')], capture_output=True, stdin=subprocess.DEVNULL)
    if r.returncode:
        raise SystemExit(r.stdout.decode('cp1252', 'replace')[:3000])
    shutil.copyfile(made / 'setup.exe', to / 'Radiata Stories Setup.exe')


def sums(home):
    """check sums of every file"""
    rows = [f'{hashlib.sha256(p.read_bytes()).hexdigest()} *{p.relative_to(home).as_posix()}' for p in sorted(home.rglob('*')) if p.is_file()]
    (home / 'setup/SHA256SUMS.txt').write_text('\n'.join(rows) + '\n', newline='\n')
    return len(rows) + 1


if __name__ == '__main__':
    p = argparse.ArgumentParser(); p.add_argument('folder'); p.add_argument('--program'); p.add_argument('--iso'); p.add_argument('--no-window', action='store_true'); a = p.parse_args()
    if a.iso:
        h, left = hashlib.sha256(), work.USED
        with open(a.iso, 'rb') as f:
            while left:
                b = f.read(min(8 << 20, left)); h.update(b); left -= len(b)
        (HERE / 'disc.json').write_text(json.dumps({'disc': 'SLUS-21262', 'bytes': work.USED, 'sha256': h.hexdigest()}) + '\n', newline='\n')
    out = pathlib.Path(a.folder).resolve(); home = out / NAME
    if home.exists():
        raise SystemExit(f'{home} is there already: choose another folder, nothing is overwritten')
    setup = home / 'setup'; setup.mkdir(parents=True)
    parts(setup); ours(setup)
    if not a.no_window:
        window(home)
    if a.program:
        for n in ('RadiataStories-Godot.exe', 'RadiataStories-Godot.pck', 'LICENSES.txt', 'version.txt'):
            shutil.copyfile(pathlib.Path(a.program) / n, home / n)
        shutil.copyfile(ROOT / 'LICENSE', home / 'LICENSE.txt')
        version = (home / 'version.txt').read_text(encoding='utf8').split()[0]
        (home / 'README.txt').write_text((HERE / 'README.txt').read_text(encoding='utf8').replace('@VERSION@', version).replace('@SPACE@', '%.0f' % (work.SPACE / work.GB)).replace('@STAY@', '%.0f' % math.ceil(work.STAY / work.GB)).replace('@TIME@', TIME), encoding='utf-8-sig', newline='\r\n')
        shutil.copyfile(ROOT / 'SCENE-MAP.cmd', home / 'SCENE-MAP.cmd')
        for example in ('off-example-content', 'off-example-gameplay'):
            dest = home / 'mods' / example
            dest.mkdir(parents=True)
            shutil.copyfile(ROOT / 'mods' / example / 'content.json', dest / 'content.json')
        guide = (ROOT / 'docs/modding.md').read_text(encoding='utf8')
        guide = guide[guide.index('## Godot content mods'):guide.index('## Texts (recomp only)')]
        guide = re.sub(r'\[([^\]]+)\]\(\.\./godot/[^)]+\)', r'\1 in the source repository', guide)
        guide = guide.replace('../mods/', 'mods/').replace('../SCENE-MAP.cmd', 'SCENE-MAP.cmd').replace('Try `PLAY.cmd a3`.', '').replace('start `PLAY.cmd a3`', 'restart the game')
        (home / 'MODDING.md').write_text(guide, encoding='utf-8-sig', newline='\r\n')
        (home / 'mods/README.txt').write_text('One folder for each mod goes here. A name that begins with "off-" switches it off.\n', newline='\r\n')
    many = sums(home)
    if a.program:
        zipped = out / f'Radiata-Stories-Port-{version}.zip'
        with zipfile.ZipFile(zipped, 'w', zipfile.ZIP_DEFLATED, compresslevel=9) as z:
            for f in sorted(home.rglob('*')):
                if f.is_file():
                    z.write(f, f.relative_to(out).as_posix())
        (out / (zipped.name + '.sha256')).write_text(f'{hashlib.sha256(zipped.read_bytes()).hexdigest()} *{zipped.name}\n', newline='\n')
        print(f'{zipped}: {zipped.stat().st_size / 1e6:.0f} MB, {many} files')
    print(f'{home}: {sum(f.stat().st_size for f in home.rglob("*") if f.is_file()) / 1e6:.0f} MB')
