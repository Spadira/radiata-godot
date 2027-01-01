"""Texts (RMF1), scripts of the story (EVD), scripts of the fighters (1bcb). Chapter: docs/formats/scripts.md"""
from common import S, mark, need, u16, u32, zeros

# ---------------------------------------------------------------------------------------------------- texts: RMF1

def line(d, p, end):
    """One line of text from p on -> (place behind it, letters, own letters used, has an end). Behind a choice in boxes (15.4) follow as many texts, each with its own end."""
    letters, own, texts = 0, set(), 1
    while p + 2 <= end:
        a, b = d[p], d[p + 1]
        if a >= 16:                                             # a letter
            letters += 1
            if b >> 6 == 2:
                own.add(a - 16 + (b & 63) * 240)
            p += 2
            continue
        if a == 15 and b == 0x24:
            texts = S('<H', d, p + 4)[0] & 127
        p += 2 + (b >> 4) * 2                                   # a command and its words
        if a == 0:
            texts -= 1
            if not texts:
                return p, letters, own, True
    return p, letters, own, False


def rmf1(d):
    """Text file: head, places of the lines, lines, pictures and widths of the file's own letters."""
    need(d[:4] == b'RMF1', 'mark')
    version, own_bytes, own_at, count, widths = S('<5I', d, 4)
    old = widths != own_at + own_bytes                          # versions 201 to 205 and two files of 206 have no word for the widths; the table begins one word earlier
    need(not old or version < 206 or widths == 0x14 + 4 * count, 'place of the widths')
    table = 0x14 if old else 0x18
    out = [(0, 4, 'mark'), (4, table - 4, 'head'), (table, 4 * count, 'places of the lines')]
    places = S('<%dI' % count, d, table)
    end_of_lines = own_at
    starts = sorted({x for x in places if x not in (0, 0xffffffff)})
    need(not starts or starts[0] >= table + 4 * count, 'line inside the table')
    used, p = set(), table + 4 * count
    for k, at in enumerate(starts):
        end = starts[k + 1] if k + 1 < len(starts) else end_of_lines
        out += zeros(d, p, at)
        need(at + 8 <= end, 'line behind the end')
        letters, speakers = S('<2I', d, at)
        need(speakers <= 16, '%d speakers' % speakers)
        text = at + 8 + 4 * speakers
        p, n, own, closed = line(d, text, end)
        need(p <= end, 'command over the end of a line')
        used |= own
        out += [(at, 8, 'line: letters, speakers'), (at + 8, 4 * speakers, 'line: persons and copies'), (text, p - text, 'line: letters and commands')]
    while any(d[p:own_at]):                                     # text behind the end of the last line: no line begins there
        q = p
        p, _, _, _ = line(d, p, own_at)
        out.append((q, p - q, 'unused: text behind the end'))
    out += zeros(d, p, own_at)
    if own_bytes:
        need(own_bytes % 512 == 0, 'size of the own letters')
        n = own_bytes // 512
        need(not used or max(used) < n, 'own letter %d of %d' % (max(used or {0}), n))
        out.append((own_at, own_bytes, 'own letters: 32 x 32 points of 4 bits'))
        if not old:
            out.append((widths, n, 'own letters: widths'))
            out += zeros(d, widths + n, len(d))
        else:
            out += zeros(d, own_at + own_bytes, len(d))
    else:
        need(not used, 'own letters without pictures')
        out += zeros(d, own_at, len(d))
    return out


# ---------------------------------------------------------------- story scripts (EVD)

def on(x): return bin(x).count('1')
def part(x): return 4 if x & 3 == 1 else 0                      # 1 = sixteen letters follow, 2 = the script's own part, 0 = the whole actor

def words_wanted(op, b, a):
    """how many argument words the function of a command reads. op: number, b: third byte of the command word, a: the words behind it"""
    b0 = b & 1; w = a[0] if a else 0; own = a[b0] if len(a) > b0 else 0
    if op in (0x00, 0x0a, 0x0f, 0x13, 0x41, 0x42, 0x43, 0x44, 0x53, 0x58, 0x5a, 0x69, 0x71, 0x78, 0x7a, 0x7d, 0x82, 0x8a, 0xf0): return 0
    if op in (0x06, 0x10, 0x12, 0x18, 0x1d, 0x40, 0x48, 0x50, 0x60, 0x61, 0x65, 0x66, 0x72, 0x73, 0x74, 0x83, 0xc5, 0xe1, 0xe2): return 1
    if op in (0x05, 0x70): return 2
    if op in (0x14, 0x7c, 0x8e): return 3
    if op in (0x22, 0x25, 0x27, 0x29, 0xc3, 0xd3): return b0
    if op in (0x1a, 0x21, 0x2b, 0x3b, 0x89, 0xc0, 0xd2, 0xe0): return b0 + 1
    if op in (0x2f, 0x34, 0xc4): return b0 + 2
    if op in (0x01, 0x04, 0x0b): return 1 + (2 if w >> 24 else 0) + (b >> 4 & 1)
    if op == 0x02: return 3 if w >> 24 else 1
    if op == 0x03:
        k, m = w & 0xffff, w >> 16
        return 1 + (1 if k in (1, 6, 7, 12) or k == 11 and m == 2 else part(b) if k == 10 else 0)
    if op == 0x0d: return 0 if b & 7 == 3 else 1
    if op == 0x11: return 1 if b0 else 2
    if op == 0x15: return b0 + (4 if b & 2 else 0)
    if op == 0x16: return 6 + sum(1 for i in (0, 8, 16) if len(a) > 2 and a[2] >> i & 255)
    if op == 0x17: return b0 + 3
    if op == 0x19: return b0 + (0 if b >> 1 & 3 == 3 else 1) + (b >> 5 & 1)
    if op == 0x1b:
        if not b0 or w >> 16 != 7: return 1
        k, v = w & 0xffff, a[1] if len(a) > 1 else 0
        return 1 + {5: 3 + (v & 1), 6: 3 + (v & 1), 7: 1 + on(v & 3), 9: 8, 0xa: 2, 0xe: 1 + (v & 1), 0x12: 1, 4: 1, 0x14: 1, 0x17: 1, 0x18: 1, 0x1b: 1}.get(k, 0)
    if op == 0x1c: return (1 if b & 3 else 0) + (3 if b & 4 else 0) + (3 if b & 8 else 0)
    if op == 0x1e: return 0 if b0 else 1
    if op == 0x20: return b0 + 1 + on(own & 0x7ff)
    if op == 0x23: return b0 + 2 + on(b >> 1 & 31)
    if op == 0x24: return b0 + 1 + (1 if own & 3 in (1, 2) else 0) + (own >> 2 & 1)
    if op == 0x26: return b0 + (b >> 1 & 1) + part(b >> 2)
    if op == 0x28: return b0 + 3 * max(1, (len(a) - b0) // 3)
    if op == 0x2a:
        k = b >> 4
        if k == 4:
            if not own & 255: return b0 + 1
            return b0 + 1 + (1 if own & 255 != 255 and own >> 16 & 3 == 1 else 0) + part(own >> 18) + (3 if own >> 20 & 1 else 0) + on(own >> 21 & 7) + on(own >> 24 & 13) + (3 if own >> 25 & 1 else 0)
        if k == 5: return b0 + 4 + 3 * on(own & 7) + (own >> 3 & 1)
        return b0 + {0: 1, 2: 8, 3: 4, 6: 7, 7: 4, 8: 4}.get(k, 0)
    if op == 0x2d:
        n, k = b0 + 1, own & 15; head = own >> 9 & 1
        if not own >> 16: return n
        n += on(own >> 6 & 7) + (2 if own >> 12 & 1 else 0); off = 3 if own >> 10 & 1 else 0
        if k == 0: return n + 3
        if k in (1, 2) or k in (9, 10) and not head: return n + part(b >> 2) + off + (b >> 1 & 1 if k in (1, 9) else 0)
        if k in (3, 11) and not head: return n + 1 + off
        if k == 8: return n + on(own >> 6 & 7)
        return n
    if op == 0x30: return b0 + 1 + {0: 0, 1: 1, 2: 0, 3: 1, 4: 3}[b >> 5] + part(b >> 1) + (3 if b >> 3 & 3 else 0)
    if op == 0x31: return b0 + 1 + (1 + (a[b0 + 1] & 7) if own & 1 else 0) + on(own & 0x1fe) + (3 if own & 0x200 else 0) + (2 if own & 0x1000 else 0)
    if op in (0x32, 0x4d):
        s = b0 if op == 0x32 else 0; w = a[s]; n = s + 2 + part(b >> 1)
        if not b & 16 and a[s + 1] >> 31: return n
        for has, first, size, more in ((1, 0, 3, 0), (6, 5, 1, 0), (11, 10, 3, 0), (14, 13, 1, 1), (17, 16, 1, 0)):
            if w >> has & 1: n += size * (1 + (w >> first & 1)) + more
        return n
    if op == 0x33: return b0 + 1 + (1 if b & 4 and own >> 8 & 255 == 3 else 0)
    if op == 0x35: return b0 + 1 + on(own & 31)
    if op == 0x36: return b0 + 1 + part(b >> 1)
    if op == 0x37:
        k, order = own >> 16 & 255, own >> 24
        if k == 1: return b0 + 1 + (part(b >> 1) + part(b >> 3) + 2 + (2 if b & 0x20 else 0) if order == 1 else 1)
        return b0 + 1 + ((part(b >> 1) if order == 1 else 0) + 2 if k == 2 else 0)
    if op == 0x39: return b & 31
    if op == 0x3a: return 1 + b0 + part(b >> 1) + (b >> 3 & 1) + part(b >> 4) + (3 if w >> 19 & 1 else 0) + (3 if w >> 21 & 1 else 0)
    if op == 0x45: return 1 + part(b >> 3) + b0 + (b >> 1 & 1) + ((b >> 5 & 1 if w & 0x8000 else 1) if b & 4 else 0)
    if op == 0x46: return part(b)
    if op == 0x47: return part(b >> 6)
    if op == 0x4a: return 8 if w else 1
    if op == 0x4b: return 1 + part(b)
    if op == 0x4c: return 1 + (2 if w & 2 else 0) + (w >> 2 & 1) + (w >> 3 & 1)
    if op == 0x4e: return 1 + part(b >> 3)
    if op == 0x4f: return 0 if b >> 5 > 1 else b0 + 3 + (3 if b & 2 else 0)
    if op == 0x51: return 1 if b & 15 == 3 else 0
    if op == 0x52: return {0: 0, 1: 3, 2: 1 + on(w & 0x1d), 3: 0}[b & 3] + (3 if b & 4 else 0) + (b >> 3 & 1) + (3 if b & 16 else 0)
    if op == 0x54:
        s = 1 + (3 if b >> 2 & 3 else 0); k = b >> 5; v = a[s] if len(a) > s else 0
        return s + {0: 1, 1: 1, 2: 3, 3: 1 + (v & 1) + part(v >> 1), 4: 1 + part(v), 5: 1}[k]
    if op == 0x55: return 1 + (0 if w & 1 else 1 + (b0 + part(b >> 1) if a[1] << 1 & 0xffffffff else 0)) + (3 if w & 2 else 0) + (3 if w & 8 else 0) + (w >> 4 & 1) + (2 if w & 32 else 0)
    if op == 0x56: return max(2, len(a) & ~1)
    if op == 0x57: return 8
    if op == 0x59: return 2 + (b >> 3 & 1)
    if op == 0x62: return 1 + on(w & 0xff) + (2 if w & 0x100 else 0) + (w >> 9 & 1) + (1 if w & 0xc00 else 0)
    if op == 0x63: return 0 if b & 128 else 1
    if op == 0x64: return 1 + (b >> 7)
    if op == 0x67: return 1 + (w >> 18 & 1 if b >> 4 == 0 else w >> 16 & 1 if b >> 4 == 1 else 0)
    if op == 0x68:
        s = 2 if b0 else 0; v = a[s] if len(a) > s else 0
        return s + (1 + on(v >> 8 & 15) + (4 if v >> 12 & 1 else 0) + 3 * (v >> 28) if b & 2 else 0)
    if op == 0x6a: return 4
    if op == 0x75: return 3 + (b0 + part(b >> 1) if b >> 6 else 1)
    if op == 0x76: return 1 + (1 if b >> 4 in (1, 3) and w >> 24 & 3 == 1 else 0)
    if op == 0x79: return (1 if b & 7 == 2 else 0) + part(b >> 3) + (3 if b & 7 == 5 else 0) + (2 if b & 0x20 else 0)
    if op == 0x8b: return b0 + (b >> 2 & 1)
    if op == 0x8f: return {0: len(a), 1: 1, 7: 0}[b >> 5]
    if op == 0xa0: return {1: 5, 3: 1, 5: 1, 0xb: 1 + (w >> 24 & 1) + (w >> 25 & 1)}.get(b & 63, 0)
    if op == 0xc1: return b0 + (b >> 1 & 1)
    if op == 0xc7: return b0 + (2 if b & 2 else 0)
    if op == 0xd0: return b0 + (b >> 1 & 1) + 2 + (b >> 3 & 1) + (b >> 4 & 1)
    if op == 0xd1: return b0 + part(b >> 1) + (b >> 3 & 1)
    if op == 0xd4: return b0 + (b >> 1 & 1) + 1
    if op == 0xd5: return 1 + b0 + (b >> 1 & 1) + (0 if b & 128 else 1)
    if op == 0xd6: return b0 + (4 if own & 0xffff == 4 else 2)
    raise ValueError('command %02x has no function or is never used' % op)

def story_script(d):
    """EVD: word 0 "EVD" and version, word 1 how it starts, word 2 place of the table of labels in words (0 = none), then commands. docs/story-scripts.md"""
    need(d[:4] == b'EVD\1', 'no script'); n = len(d) // 4; w = S('<%dI' % n, d); table = w[2]
    need(w[1] < 16 and table < n, 'head'); L = [(0, 4, 'letters and version'), (4, 4, 'how it starts'), (8, 4, 'place of the labels')]
    stop = table or n; i = 3; starts = set(); goals = []; marks = []; over = 0
    while i < stop:
        h = w[i]; op = h & 255; c = h >> 8 & 255 if op < 0xf0 else 0; b = h >> 16 & 255; a = w[i + 1:i + 1 + c]
        if over and not any(w[i:]): break
        starts.add(i); need(i + 1 + c <= stop, 'command %02x at %x too long' % (op, i))
        k = words_wanted(op, b, a); used = min(c, k); L.append((4 * i, 4, 'label' if op == 0xf0 else 'unused: command behind the end, nothing jumps there' if over else 'command')); q = 4 * i + 4
        if op == 0x8f and b >> 5 == 0: L.append((q, 4 * c, 'text, Shift-JIS, ended by 0'))
        elif used: L.append((q, 4 * used, 'argument words'))
        if c > used: L.append((q + 4 * used, 4 * (c - used), 'unused: argument words behind those the function of the command reads'))
        if op == 2: goals.append(i + 2 + (2 if a[0] >> 24 else 0) + (a[0] & 0xffffff) - ((a[0] & 0x800000) << 1))
        if op == 0xf0: marks.append(i)
        i += 1 + c
        if op == 0 and not table and i > max(goals, default=0): over = 1
    if not table: stop = i
    need(i == stop, 'commands run into the labels'); starts.add(stop); need(all(g in starts for g in goals), 'jump into a command')
    if table:
        c = w[table] & 0xffff; places = w[table + 1:table + 1 + c]; need(len(places) == c and set(places) <= set(marks), 'a label that is none')
        L += [(4 * table, 4, 'number of labels'), (4 * table + 4, 4 * c, 'places of the labels, in words')]
    return L

# ---------------------------------------------------------------- battle scripts (1bcb)

ARGS = {0: 0, 1: 0, 2: 0, 3: 1, 4: 1, 5: 3, 6: 2, 0xa: 0, 0x12: 1, 0x13: 1, 0x14: 1, 0x15: 0, 0x16: 0, 0x1000: 2, 0x1001: 2, 0x1002: 2, 0x1003: 2, 0x1005: 2, 0x1006: 2, 0x1007: 3, 0x1009: 2,
        0x2000: 0, 0x2001: 5, 0x2002: 5, 0x2003: 3, 0x2004: 4, 0x2005: 2, 0x2006: 2, 0x2008: 0, 0x2009: 0, 0x200a: 1, 0x200b: 1, 0x200c: 1, 0x200d: 1, 0x200f: 1, 0x2015: 1, 0x2016: 2, 0x2017: 1,
        0x2018: 1, 0x201a: 1, 0x201b: 1, 0x201d: 1, 0x201f: 3, 0x2020: 1, 0x2021: 3, 0x2022: 1, 0x2023: 1, 0x2024: 1, 0x2026: 4, 0x2027: 1, 0x2028: 0, 0x2029: 1, 0x202b: 2, 0x202c: 1, 0x3000: 1, 0x3001: 0, 0x100b: 2, 0x2014: 1, 0x202d: 1, 0x3003: 0, 0xe001: 2, 0xe002: 2}
OVER = (0, 1, 2, 3, 4, 5, 0xd)                                                             # instructions that end the block

def instruction(d, p, skip):
    """the instruction at p: its parts, the place behind it, its number, where it jumps (0 = nowhere)"""
    L = []
    if skip: L.append((p, 8, 'unused: 8 bytes before each instruction, passed over (bit 1 of the marks)')); p += 8
    h = u32(d, p); n, c = h & 0xffff, h >> 16 & 0x7f; need(n in ARGS, 'instruction %04x at %x' % (n, p)); L.append((p, 4, 'instruction: number, count of arguments, marks')); p += 4
    if h >> 16 & 0x80: L.append((p, 4, 'more marks for the arguments')); p += 4
    need(c == ARGS[n], 'instruction %04x has %d arguments' % (n, c))
    if c: L.append((p, 4 * c, 'arguments'))
    return L, p + 4 * c, n, u32(d, p) if n == 0x1009 else 0

def battle_script(d):
    """1bcb, version 116 (hex): head, modes, states, lists of steps, blocks of instructions; every place counts from the start. docs/battle-scripts.md"""
    need(d[:4] == b'1bcb' and u32(d, 4) >> 8 == 0x116, 'version'); marks = u16(d, 8); skip = marks >> 1 & 1; modes = u16(d, 10); need(marks < 4, 'marks')
    L = [(0, 4, 'letters'), (4, 4, 'version'), (8, 4, 'marks, number of modes'), (16, 48, 'places of the blocks for events'), (64, 16 * modes, 'modes')]
    if any(d[12:16]): L.append((12, 4, 'unknown: word 3'))
    todo = [u32(d, p) for p in range(16, 64, 4)]
    for m in range(64, 64 + 16 * modes, 16):
        n, at = u16(d, m + 2), u32(d, m + 4); todo += [u32(d, m + 8), u32(d, m + 12)]; L.append((at, 20 * n, 'states')); need(u16(d, m) == 0, 'lower half of a mode')
        for s in range(at, at + 20 * n, 20):
            k, q = u16(d, s + 2), u32(d, s + 4); L.append((q, 4 * k, 'places of the steps')); todo += [u32(d, s + x) for x in (8, 12, 16)] + [u32(d, q + 4 * j) for j in range(k)]; need(u16(d, s) == 0, 'lower half of a state')
    seen = set(); todo = [p for p in todo if p]
    while todo:
        p = todo.pop()
        while p not in seen:
            seen.add(p); X, q, n, goal = instruction(d, p, skip); L += X
            if goal: todo.append(goal)
            if n in OVER: break
            p = q
    c = bytearray(len(d))
    for p, n, _ in L: c[p:p + n] = b'\1' * n
    p = 0
    while (p := c.find(b'\0', p)) >= 0 and any(d[p:]):                                        # what no block leads to
        e = c.find(b'\1', p); e = len(d) if e < 0 else e
        if not any(d[p:e]): p = e; continue
        while p < e: X, p, n, _ = instruction(d, p, skip); L += [(a, b, 'unused: instructions nothing leads to') for a, b, _ in X]
        need(p == e, 'gap')
    return L

READERS = {'RMF1': (mark('RMF1'), rmf1), 'EVD': (mark('EVD'), story_script), '1bcb': (mark('1bcb'), battle_script)}
