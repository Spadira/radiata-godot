#!/usr/bin/env python3
"""Run every generator in order and write PROGRESS.md.

    python tools/py/pipeline.py          keep what the last run matched; draft only the rest
    python tools/py/pipeline.py --full   draft everything again (after a change that could
                                         turn a kept reading into a better one, or to check
                                         that nothing depends on stale files)

The steps, each a tool of its own: thunkgen, dtorgen, dtorgen2, ctorgen (classes into
src/gen), autogen (src/auto), permute (src/gen/perm*), progress --write. The output of
each goes to build/_pipeline.log, which ends with the totals, any line that starts with
"!" (a source that no longer compiles or matches) and PIPELINE-DONE.
"""
import os, subprocess, sys, time

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(os.path.join(HERE, '..', '..'))


def main():
    keep = [] if '--full' in sys.argv else ['--keep']
    steps = [('thunkgen.py', []), ('dtorgen.py', []), ('dtorgen2.py', []), ('ctorgen.py', []),
             ('autogen.py', keep), ('permute.py', keep), ('progress.py', ['--write'])]
    with open(os.path.join(ROOT, 'build', '_pipeline.log'), 'w') as log:
        def say(text):
            log.write(text + '\n')
            log.flush()
        start = time.time()
        for name, args in steps:
            t = time.time()
            res = subprocess.run([sys.executable, os.path.join(HERE, name)] + args, cwd=ROOT,
                                 capture_output=True, text=True)
            lines = (res.stdout + res.stderr).strip().split('\n')
            say('%-12s %4d s  %s' % (name[:-3], time.time() - t, ' | '.join(l[:300] for l in lines[-2:])))
            if res.returncode:
                say('! %s failed' % name)
        res = subprocess.run([sys.executable, os.path.join(HERE, 'progress.py')], cwd=ROOT, capture_output=True, text=True)
        for line in res.stdout.split('\n'):
            if line.startswith('!'):
                say(line)
        say('%d s in all' % (time.time() - start))
        say('PIPELINE-DONE')


if __name__ == '__main__':
    main()
