"""Run on Windows with a reference installation: python setup/check_film_cache.py DATA."""
from pathlib import Path
from types import SimpleNamespace
import shutil, sys, tempfile

import work


def check(data):
    with tempfile.TemporaryDirectory() as folder:
        root = Path(folder)
        old = root / 'data' / 'films'
        old.mkdir(parents=True)
        shutil.copyfile(data / 'films/5.ogv', old / '5.ogv')
        (old / '1.ogv').write_bytes(b'bad movie')
        (old / '9.ogv').write_bytes(b'bad ending')
        staging = root / 'making'
        work.reuse_films(SimpleNamespace(place=folder, making=str(staging)))
        films = staging / 'data' / 'films'
        assert sorted(p.name for p in films.iterdir()) == ['5.ogv']
        assert (films / '5.ogv').read_bytes() == (old / '5.ogv').read_bytes()
        assert not list((staging / 'endings').iterdir())
        assert (old / '1.ogv').read_bytes() == b'bad movie'
        print('PASS: verified film reused, bad films left for conversion, originals unchanged')


if __name__ == '__main__':
    check(Path(sys.argv[1]))
