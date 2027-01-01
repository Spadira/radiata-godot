"""trace.py -- what measure.py puts into a Python of its own as "sitecustomize": every program of a step writes down which files below RADIATA_TRACE it reads, writes, lists and asks for.
One file for each process, a line at once for each thing seen first, because helpers are ended without a goodbye."""
import os, sys

ROOT = os.environ.get('RADIATA_TRACE', '')
if ROOT:
    ROOT = os.path.normcase(os.path.abspath(ROOT)) + os.sep
    os.makedirs(ROOT + 'trace', exist_ok=True)
    OUT = os.open('%strace/%s.%d.txt' % (ROOT, os.environ['RADIATA_STEP'].replace(' ', '~'), os.getpid()), os.O_CREAT | os.O_APPEND | os.O_WRONLY)
    SEEN, QUIET = set(), [False]

    def saw(kind, path):
        """one file; kind: R read, W written, L listed, E asked whether it is there"""
        if QUIET[0] or not isinstance(path, (str, bytes, os.PathLike)):
            return
        path = os.path.normcase(os.path.abspath(os.fsdecode(path)))
        if path.startswith((ROOT + 'data', ROOT + 'disc')) and (kind, path) not in SEEN:
            SEEN.add((kind, path))
            os.write(OUT, (kind + ' ' + path[len(ROOT):].replace('\\', '/') + '\n').encode('utf8'))

    def hook(event, args):
        """what Python itself tells"""
        if event == 'open':
            mode, flags = args[1], args[2] or 0
            saw('W' if (isinstance(mode, str) and set(mode) & set('wax+')) or flags & 0x103 else 'R', args[0])
        elif event in ('os.listdir', 'os.scandir'):
            saw('L', args[0])
        elif event == 'os.rename':
            saw('W', args[1]); saw('R', args[0])
        elif event == 'os.remove':
            saw('W', args[0])

    def asks(f):
        """a function that asks for a file"""
        def g(path, *a, **k):
            saw('E', path)
            return f(path, *a, **k)
        return g

    def still(f):
        """makedirs asks for every folder above: that does not count"""
        def g(*a, **k):
            was, QUIET[0] = QUIET[0], True
            try:
                return f(*a, **k)
            finally:
                QUIET[0] = was
        return g
    for name in ('exists', 'isfile', 'isdir', 'getsize', 'getmtime'):
        setattr(os.path, name, asks(getattr(os.path, name)))
    os.stat, os.makedirs = asks(os.stat), still(os.makedirs)
    sys.addaudithook(hook)
