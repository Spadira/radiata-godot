#!/usr/bin/env python3
"""Why the functions the generator cannot draft are refused, counted by reason.

    python tools/py/undrafted.py [--gen MODULE]

One line per reason: functions, bytes, the reason, three example addresses. A function
the plain draft refuses is drafted again in the final mode, whose reason is the one
shown. --gen names a side copy of autogen.py being worked on (tools/py/MODULE.py).
"""
import collections, concurrent.futures, importlib, os, sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import rs

autogen = importlib.import_module(sys.argv[sys.argv.index('--gen') + 1] if '--gen' in sys.argv else 'autogen')


def reason(f):
    code = rs.read(f['addr'], f['size'])
    try:
        autogen.draft(f['addr'], code, plain=True)
        return f, None
    except autogen.Skip:
        pass
    except Exception as e:
        return f, 'CRASH ' + type(e).__name__
    try:
        d = autogen.Draft(f['addr'], code, True)
        d.run()
        return f, 'only other modes fail'
    except autogen.Skip as e:
        return f, str(e).split(':')[0]
    except Exception as e:
        return f, 'CRASH ' + type(e).__name__


def main():
    mine = autogen.hand_written()
    todo = [f for f in rs.functions() if rs.is_game(f['addr']) and f['addr'] not in mine]
    why, size, examples = collections.Counter(), collections.Counter(), {}
    with concurrent.futures.ProcessPoolExecutor(8) as pool:
        for f, k in pool.map(reason, todo, chunksize=16):
            if k:
                why[k] += 1
                size[k] += f['size']
                examples.setdefault(k, []).append('%08x' % f['addr'])
    print(len(todo), 'functions outside src/gen;', sum(why.values()), 'undrafted,', sum(size.values()), 'bytes')
    for k, v in why.most_common(40):
        print('%5d %7d  %-48s %s' % (v, size[k], k[:48], ' '.join(examples[k][:3])))


if __name__ == '__main__':
    main()
