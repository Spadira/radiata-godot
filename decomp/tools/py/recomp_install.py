"""Put the generated code into the engine copy: python tools/py/recomp_install.py

Takes banks\\{base,b3,b4,b6}\\generated (recomp_banks.py, then ps2_recomp) and bank_switch.cpp (recomp_switch.py)
and makes radiata-recomp\\engine\\ps2xRuntime\\src\\runner hold exactly that. Files whose content is
unchanged are left alone, so the next build compiles only what is new.
"""
import os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import rs

def main():
    banks = os.path.join(rs.RECOMP, 'ps2recomp', 'banks'); eng = os.path.join(rs.RECOMP, 'engine', 'ps2xRuntime'); run = os.path.join(eng, 'src', 'runner')
    want = {}
    for b in ('base', 'b3', 'b4', 'b6'):
        g = os.path.join(banks, b, 'generated')
        for n in os.listdir(g):
            if n.startswith(('func_', '_start_')) and (b == 'base' or n.startswith('func_')): want[n] = os.path.join(g, n)
        want['register_functions%s.cpp' % ('' if b == 'base' else '_' + b)] = os.path.join(g, 'register_functions.cpp')
    want['bank_switch.cpp'] = os.path.join(banks, 'bank_switch.cpp')
    want['ps2_recompiled_functions.h'] = os.path.join(banks, 'include', 'ps2_recompiled_functions.h')
    want['ps2_recompiled_stubs.h'] = os.path.join(banks, 'base', 'generated', 'ps2_recompiled_stubs.h')
    put = gone = 0
    for d, names in ((run, want), (os.path.join(eng, 'include'), ('ps2_recompiled_functions.h', 'ps2_recompiled_stubs.h'))):
        for n in names:
            data = open(want[n], 'rb').read(); p = os.path.join(d, n)
            old = open(p, 'rb').read() if os.path.exists(p) else None
            # a header that only loses declarations stays: a new one recompiles everything
            if old == data or old and n.endswith('.h') and set(data.splitlines()) <= set(old.splitlines()): continue
            open(p, 'wb').write(data); put += 1
    for n in os.listdir(run):
        if n.startswith(('func_', 'register_functions')) and n.endswith('.cpp') and n not in want: os.remove(os.path.join(run, n)); gone += 1
    print('%d files wanted, %d written, %d old generated files removed' % (len(want), put, gone))

if __name__ == '__main__':
    main()
