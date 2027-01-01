"""Compile a source file with MWCC 2.4.1 and compare its functions against retail.

    python tools/py/match.py src/<file>.c[pp] [-v] [-q] [--overlay-set _battle]

A function named f_<8 hex digits> is compared against the retail bytes at that address
(main ELF or the overlay image that covers it). Symbols it refers to are resolved from
their names: any symbol of the form <prefix>_<8 hex digits> (f_001d56e0, D_0037fe30) is
taken to live at that address, the object's relocations are applied, and the result must
equal retail byte for byte. That is the result EXACT.

A relocation against a symbol with no address in its name cannot be checked; its
immediate is masked on both sides and the function reports as LOOSE, not as a match.

Exit status is 0 only when every function is EXACT.
"""
import argparse, os, re, shlex, struct, subprocess, sys

sys.path.insert(0, os.path.dirname(__file__))
import rs
from r59dis import dis

# 3.0b38 (7 Mar 2003, from github.com/decompme/compilers, with the patched lmgr326b.dll) pads
# short loops to 7 instructions as retail does; the R3.04 build in 2.4.1 pads to 6 and is
# otherwise identical on everything matched so far. MATCH_MWCC=2.4.1 selects that one.
MWCC = os.path.join(rs.ROOT, 'tools', 'mwcc', os.environ.get('MATCH_MWCC', '3.0b38-switch'), 'mwccps2.exe')
# Loop rotation is off: retail enters a top-tested loop by jumping to the test at its foot,
# where plain -O4,p copies the test in front of the loop. (opt_rotateloops is one of the
# optimiser's undocumented pragmas; the compiler's own strings list the rest.)
DEFAULT_FLAGS = os.environ.get('MATCH_FLAGS', '-O4,p -sdatathreshold 0 -Cpp_exceptions off -RTTI off '
                               '-strings readonly -pragma "opt_rotateloops off"')
ADDR_NAME = re.compile(r'^[A-Za-z]+_([0-9a-fA-F]{8})(?:__.*)?$')
# C++ names the compiler makes up itself. A class named <letters>_<address of its vtable>
# gives its vtable an address; anything else is tied to one by a line in the source:
#     //@ __dt__10K_00156370Fv = f_002c4f50
VTABLE_NAME = re.compile(r'^__vt__\d+[A-Za-z]+_([0-9a-fA-F]{8})$')
ALIAS_LINE = re.compile(r'^//@ (\S+) = [A-Za-z]+_([0-9a-fA-F]{8})\s*$', re.M)
# `//@ <symbol> at <addr>` only says where a symbol lives: calls to it resolve, its own
# body is not compared (thunkgen.py: the function a thunk jumps to).
AT_LINE = re.compile(r'^//@ (\S+) at ([0-9a-fA-F]{8})\s*$', re.M)
KNOWN = {'__dl__FPv': 0x124f90}          # operator delete


def aliases(src):
    return {m.group(1): int(m.group(2), 16) for m in ALIAS_LINE.finditer(open(src, errors='replace').read())}
SHT_SYMTAB, SHT_REL = 2, 9
R_32, R_26, R_HI16, R_LO16 = 2, 4, 5, 6

def compile_source(src, flags=DEFAULT_FLAGS, obj=None):
    """Compile src; returns (object path, '') or (None, compiler output)."""
    obj = obj or os.path.join(rs.ROOT, 'build', os.path.splitext(os.path.basename(src))[0] + '.o')
    os.makedirs(os.path.dirname(obj), exist_ok=True)
    env = dict(os.environ, MWCIncludes=os.path.join(rs.ROOT, 'include'))
    try:
        # (some optimiser settings send the compiler into an endless loop on some functions)
        r = subprocess.run([MWCC, *shlex.split(flags), '-I' + os.path.join(rs.ROOT, 'include'),
                            '-c', src, '-o', obj], env=env, capture_output=True, text=True,
                           timeout=int(os.environ.get('MATCH_TIMEOUT', '1800')))
    except subprocess.TimeoutExpired:
        return None, 'compiler timed out'
    if r.returncode:
        return None, r.stdout + r.stderr
    with open(obj + '.alias', 'w') as f:
        f.write(''.join('%s %08x\n' % kv for kv in aliases(src).items()))
        f.write(''.join('%s %s -\n' % (m.group(1), m.group(2))
                        for m in AT_LINE.finditer(open(src, errors='replace').read())))
    return obj, ''

def _s16(v):
    v &= 0xffff
    return v - 0x10000 if v & 0x8000 else v

def object_functions(path):
    """Yield (name, address, code, loose) per f_<addr> function, relocations applied.

    loose is the set of word offsets whose relocation could not be resolved.
    """
    with open(path, 'rb') as object_file:
        d = object_file.read()
    shoff = struct.unpack_from('<I', d, 0x20)[0]
    shnum = struct.unpack_from('<H', d, 0x30)[0]
    sh = [struct.unpack_from('<10I', d, shoff + i * 40) for i in range(shnum)]
    symtab = next(s for s in sh if s[1] == SHT_SYMTAB)
    strt = sh[symtab[6]][4]
    syms = []
    for o in range(symtab[4], symtab[4] + symtab[5], 16):
        nm, val, sz, info, _, shn = struct.unpack_from('<IIIBBH', d, o)
        syms.append((d[strt + nm:d.index(b'\0', strt + nm)].decode().rstrip(), val, sz, info, shn))
    rels = {s[7]: s for s in sh if s[1] == SHT_REL}

    alias = dict(KNOWN)
    placed = set(KNOWN)                   # address known, body not compared
    if os.path.exists(path + '.alias'):
        for l in open(path + '.alias'):
            part = l.split()
            alias[part[0]] = int(part[1], 16)
            if len(part) > 2:
                placed.add(part[0])

    def addr_of(sym):
        if sym[0] in alias:
            return alias[sym[0]]
        m = ADDR_NAME.match(sym[0]) or VTABLE_NAME.match(sym[0])
        return int(m.group(1), 16) if m else None

    for name, val, sz, info, shn in syms:
        m = re.match(r'f_([0-9a-fA-F]{8})', name)
        if not m and name in alias and name not in placed:
            m = re.match(r'f_([0-9a-fA-F]{8})', 'f_%08x' % alias[name])
            name = m.group(0)
        if not (m and info & 15 == 2 and sz):
            continue
        s = sh[shn]
        code = bytearray(d[s[4] + val:s[4] + val + sz])
        loose = set()
        entries = []
        if shn in rels:
            r = rels[shn]
            for o in range(r[4], r[4] + r[5], 8):
                off, ri = struct.unpack_from('<II', d, o)
                if val <= off < val + sz:
                    entries.append((off - val, ri & 0xff, syms[ri >> 8]))
        tables = {}

        def table_at(i, sym):
            """Where retail keeps the jump table sym, if its contents there are the same.

            A switch's table is an unnamed object (`@27`) in a data section. Retail's code
            at the same place says where its table is; that address stands only if every
            entry there is the entry of ours.
            """
            if sym[0] in tables:
                return tables[sym[0]]
            tables[sym[0]] = None
            if not re.fullmatch(r'@\d+', sym[0]) or not sym[2] or sym[2] % 4 or sym[4] not in rels:
                return None
            hi = next((o2 for o2, t2, s2 in entries[i:] if t2 == R_HI16 and s2 is sym), None)
            lo = next((o2 for o2, t2, s2 in entries[i:] if t2 == R_LO16 and s2 is sym), None)
            if hi is None or lo is None:
                return None
            there = rs.read(int(m.group(1), 16), sz)
            if struct.unpack_from('<I', code, hi)[0] & 0xffff or struct.unpack_from('<I', code, lo)[0] & 0xffff:
                return None
            at = ((struct.unpack_from('<I', there, hi)[0] & 0xffff) << 16) + _s16(struct.unpack_from('<I', there, lo)[0])
            r, sec = rels[sym[4]], sh[sym[4]]
            ours = {}
            for o in range(r[4], r[4] + r[5], 8):
                off2, ri = struct.unpack_from('<II', d, o)
                if sym[1] <= off2 < sym[1] + sym[2] and ri & 0xff == R_32:
                    base = addr_of(syms[ri >> 8])
                    if base is None:
                        return None
                    ours[off2 - sym[1]] = (base + struct.unpack_from('<I', d, sec[4] + off2)[0]) & 0xffffffff
            # A swapped-in overlay (0x1.../0x2... addresses) keeps its table in its own image,
            # at the run-time address; its entries are run-time addresses too.
            image = int(m.group(1), 16) & 0xf0000000
            try:
                theirs = struct.unpack('<%dI' % (sym[2] // 4), rs.read(image | at, sym[2]))
            except Exception:
                return None
            if image:
                ours = {k: v & 0x0fffffff for k, v in ours.items()}
            if len(ours) == sym[2] // 4 and all(ours[4 * k] == v for k, v in enumerate(theirs)):
                tables[sym[0]] = at
            return tables[sym[0]]

        for i, (off, typ, sym) in enumerate(entries):
            w = struct.unpack_from('<I', code, off)[0]
            target = addr_of(sym)
            if target is None and typ in (R_HI16, R_LO16):
                target = table_at(i, sym)
            if target is None:
                loose.add(off)
                continue
            if typ == R_26:
                w = (w & 0xfc000000) | (((w & 0x3ffffff) << 2) + target) >> 2 & 0x3ffffff
            elif typ == R_32:
                w = (w + target) & 0xffffffff
            elif typ == R_LO16:
                w = (w & 0xffff0000) | (_s16(w) + target) & 0xffff
            elif typ == R_HI16:
                # MIPS HI16 uses the signed immediate from a later LO16 for the
                # same ELF symbol-table entry. A different symbol's LO16 is not
                # a valid pair, even if its offset or immediate looks plausible.
                lo = next((struct.unpack_from('<I', code, o2)[0] for o2, t2, s2 in entries[i + 1:]
                           if t2 == R_LO16 and s2 is sym), None)
                if lo is None:
                    # No independently resolved low addend: never claim EXACT.
                    loose.add(off)
                    continue
                full = ((w & 0xffff) << 16) + _s16(lo) + target
                w = (w & 0xffff0000) | ((full + 0x8000) >> 16) & 0xffff
            else:
                loose.add(off)
                continue
            struct.pack_into('<I', code, off, w)
        yield name, int(m.group(1), 16), bytes(code), loose

def _mask(code, loose):
    out = bytearray(code)
    for off in loose:
        w = struct.unpack_from('<I', out, off)[0]
        keep = 0xfc000000 if w >> 26 in (2, 3) else 0xffff0000
        struct.pack_into('<I', out, off, w & keep)
    return bytes(out)

def check(obj, overlay_set=''):
    """[(name, addr, status, mine, ref)]; EXACT requires a known, complete reference."""
    known = {f['addr']: f['size'] for f in rs.functions()}
    out = []
    for name, addr, code, loose in sorted(object_functions(obj), key=lambda f: f[1]):
        if addr not in known:
            out.append((name, addr, 'UNMAPPED', code, b''))
            continue
        try:
            ref = rs.read(addr, len(code), overlay_set)
        except KeyError:
            out.append((name, addr, 'NOREF', code, b''))
            continue
        if not code or len(ref) != len(code):
            status = 'SIZE'   # incomplete byte extent; do not mask a short reference
        elif _mask(code, loose) != _mask(ref, loose):
            status = 'DIFF'
        elif known[addr] != len(code):
            status = 'SIZE'
        else:
            status = 'LOOSE' if loose else 'EXACT'
        out.append((name, addr, status, code, ref))
    return out

def show(code, ref, addr):
    a, b = dis(code, addr), dis(ref, addr)
    for x, y in zip(a, b):
        l, r = f'{x[2]} {x[3]}', f'{y[2]} {y[3]}'
        print(f"   {'  ' if x[1] == y[1] else '>>'} {l:38} | {r}")

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('src')
    ap.add_argument('--flags', default=DEFAULT_FLAGS)
    ap.add_argument('--overlay-set', default='', help="'' (field) or '_battle'")
    ap.add_argument('-v', action='store_true', help='show every function side by side')
    ap.add_argument('-q', action='store_true', help='summary line only')
    a = ap.parse_args()
    obj, err = compile_source(a.src, a.flags)
    if obj is None:
        sys.exit(err)
    res = check(obj, a.overlay_set)
    for name, addr, status, code, ref in res:
        if not a.q:
            print(f'{status:5} {name}  {len(code) // 4} ins')
        if ref and (a.v or (status in ('DIFF', 'SIZE') and not a.q)):
            show(code, ref, addr)
    exact = sum(r[2] == 'EXACT' for r in res)
    print(f'{exact}/{len(res)} exact' + ''.join(
        f', {n} {s.lower()}' for s in ('LOOSE', 'DIFF', 'SIZE', 'UNMAPPED', 'NOREF') if (n := sum(r[2] == s for r in res))))
    sys.exit(0 if exact == len(res) else 1)

if __name__ == '__main__':
    main()
