"""Integration check of Play now, stop and resume on the release installer. Uses an isolated game folder and synthetic moves."""
from pathlib import Path
import argparse, json, shutil, subprocess, tempfile, zipfile, time

def check(archive, iso, reference):
    with tempfile.TemporaryDirectory(prefix='Play now & resume ') as scratch:
        with zipfile.ZipFile(archive) as z:
            z.extractall(scratch)
        app = Path(scratch) / 'Radiata Stories'
        setup = app / 'setup'
        place = app / 'game'
        live = place / 'data'
        making = place / 'making'
        making.mkdir(parents=True)
        (live / 'moves').mkdir(parents=True)
        version = json.loads((setup / 'needed.json').read_text())['form']
        (live / 'form.json').write_text(json.dumps({'form':version}))
        sentinel = live / 'moves' / '101.json'
        source = b'{"1":{"length":12,"tracks":[]}}'
        sentinel.write_bytes(source)
        # Model power loss after encoding, before publishing the two complete films.
        films, staging = live / 'films', making / 'endings'
        films.mkdir()
        staging.mkdir()
        (films / 'pending').touch()
        original = json.loads((reference / 'films/long.json').read_text())
        (films / 'long.json').write_text(json.dumps({n:v for n,v in original.items() if int(n) < 8}))
        for name in ['8.ogv', '9.ogv']:
            shutil.copyfile(reference / 'films' / name, staging / name)
        marker = making / 'background.pending'
        marker.write_text('1')
        (making / 'chosen.json').write_text(json.dumps({'iso':str(iso),'japan':None}))
        base = [setup / 'python/python.exe', '-X', 'utf8', setup / 'work.py']
        make = base + ['make', '--place', place, '--iso', iso, '--workers', '2']
        look = base + ['look', '--place', place]
        worker = subprocess.Popen(make + ['--window'], cwd=setup, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, encoding='utf8')
        with sentinel.open('rb') as handle:
            for line in worker.stdout:
                if line.startswith('READY '):
                    worker.stdin.close()
                    break
            else:
                raise AssertionError('Setup never enabled early play')
            log = worker.stdout.read()
            assert worker.wait(30) == 1 and 'Stopped.' in log, log
            assert (films / 'pending').exists()
            assert marker.exists() and handle.read() == source
            assert 'GO on' in subprocess.check_output(look, cwd=setup, encoding='utf8')
            start = time.perf_counter()
            log = subprocess.check_output(make, cwd=setup, encoding='utf8', timeout=240)
            print('Resume completed in %.1fs' % (time.perf_counter() - start))
            assert 'READY ' in log and 'DONE ' in log and 'unpack_disc' not in log, log
            assert 'GO play' in subprocess.check_output(look, cwd=setup, encoding='utf8')
            assert not making.exists()
            assert not (films / 'pending').exists()
            assert json.loads((films / 'long.json').read_text()) == original
            for name in ['8.ogv', '9.ogv']:
                assert (films / name).stat().st_size == (reference / 'films' / name).stat().st_size
            assert (live / 'moves_packed/101.moves').read_bytes().startswith(b'MOV1')
            assert sentinel.read_bytes() == source
            print('PASS: early play, stop, resume, cache, unchanged live files, cleanup and Play')

if __name__ == '__main__':
    p = argparse.ArgumentParser()
    p.add_argument('archive', type=Path)
    p.add_argument('--iso', type=Path, required=True)
    p.add_argument('--reference', type=Path, required=True)
    args = p.parse_args()
    check(args.archive, args.iso.resolve(), args.reference.resolve())
