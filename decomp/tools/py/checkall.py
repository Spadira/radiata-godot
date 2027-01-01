"""Compile many sources in one process and tell what is not exact. The whole of src/ takes well under a minute or two.

    python tools/py/checkall.py [LIST | FILE ...]     LIST = a text file with one path per line; without anything: src/

One line for each function that differs or file that does not compile, a summary at the end. The verdict is that of
match.py; this one only reads the list of all functions once instead of once for every file.
"""
import os, re, subprocess, sys
from concurrent.futures import ThreadPoolExecutor
sys.path.insert(0, os.path.dirname(__file__))
import rs, match

def main():
    a = sys.argv[1:]
    if len(a) == 1 and a[0].endswith('.txt'): srcs = open(a[0]).read().split()
    elif a: srcs = a
    else: srcs = subprocess.run(['git', '-C', rs.ROOT, 'ls-files', 'src'], capture_output=True, stdin=subprocess.DEVNULL).stdout.decode().split('\n')
    srcs = [p for p in srcs if re.search(r'\.(c|cpp)$', p)]
    os.chdir(rs.ROOT); where = os.path.join(rs.ROOT, 'build', 'all'); os.makedirs(where, exist_ok=True)
    def build(p):
        obj = os.path.join(where, p.replace('/', '_').replace(':', '') + '.o')
        if os.path.exists(obj): os.remove(obj)     # never judge an old one
        return p, *match.compile_source(p, obj=obj)
    good = total = files = 0; bad = []
    with ThreadPoolExecutor(int(os.environ.get('CHECK_JOBS', '6'))) as pool:
        for p, obj, err in pool.map(build, srcs):
            files += 1
            if obj is None: bad.append(f'{p} | does not compile: ' + ' '.join(err.split())[:160]); continue
            res = match.check(obj); total += len(res); good += sum(r[2] == 'EXACT' for r in res)
            if not res: bad.append(f'{p} | no function found')
            bad += [f'{p} | {r[2]} {r[0]} {len(r[3]) // 4} ins' for r in res if r[2] != 'EXACT']
    for b in bad: print(b)
    print(f'{good} of {total} functions exact, {files} files, {len(bad)} to look at')
    return 1 if bad else 0

if __name__ == '__main__': sys.exit(main())
