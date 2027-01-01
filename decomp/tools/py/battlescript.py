"""battlescript.py FILE [OFFSET (hex)] [-list] -- a fighter's script (docs/battle-scripts.md) as text. FILE is a saved memory image or an unpacked script; without an
offset every script in it is shown ("1bcb"), with -list only where they are."""
import struct, sys

EVENTS = {0x1c: 'its target was lost, changed or cannot be fought', 0x20: 'the order of its leader changed', 0x24: 'it changed to its other set of motions', 0x28: 'lying', 0x2c: '(never: not used by the program)', 0x30: 'was hit', 0x34: 'asked: which command to give', 0x38: 'asked: which link'}
OPS = {0x0000: 'end', 0x0001: 'start_again', 0x0002: 'next_step', 0x0003: 'step', 0x0004: 'state', 0x0005: 'state_by', 0x0006: 'random', 0x0007: 'counter', 0x0008: 'story_flag',
       0x0009: 'fight_number', 0x000a: 'fight_time', 0x000b: 'state_time', 0x000c: 'clock', 0x000d: 'other_script', 0x000e: 'is_at', 0x000f: 'wait', 0x0010: 'keep_event', 0x0011: 'recall_event',
       0x0012: 'shared_table', 0x0013: 'which_attack', 0x0014: 'mode_for_order', 0x0015: 'choose_command', 0x0016: 'choose_link',
       0x1000: 'set', 0x1001: 'add', 0x1002: 'sub', 0x1003: 'mul', 0x1004: 'div', 0x1005: 'and', 0x1006: 'or', 0x1007: 'compare', 0x1008: 'set_point', 0x1009: 'jump_if', 0x100a: 'abs', 0x100b: 'angle_between',
       0x2000: 'stop', 0x2001: 'walk_to', 0x2002: 'walk_to_point', 0x2003: 'walk_way', 0x2004: 'walk_forward', 0x2005: 'attack', 0x2006: 'turn_to', 0x2007: 'rest', 0x2008: 'get_up', 0x2009: 'act114', 0x200a: 'throw_self_down',
       0x200b: 'set_target', 0x200c: 'get_target', 0x200d: 'remember', 0x200e: 'get_leader', 0x200f: 'guard', 0x2010: 'is_guarding', 0x2011: 'nothing', 0x2012: 'nothing', 0x2013: 'place_of', 0x2014: 'facing_of', 0x2015: 'doing',
       0x2016: 'ask', 0x2017: 'ask_average', 0x2018: 'side_of', 0x2019: 'last_hit_done', 0x201a: 'last_hit_taken', 0x201b: 'distance', 0x201c: 'direction', 0x201d: 'angle_front', 0x201e: 'angle_back', 0x201f: 'search',
       0x2020: 'order_of', 0x2021: 'give_command', 0x2022: 'order_done', 0x2023: 'link', 0x2024: 'fly_height', 0x2025: 'move19', 0x2026: 'watch', 0x2027: 'watch_result', 0x2028: 'mark_time', 0x2029: 'chance_to_go_on', 0x202a: 'spell_level',
       0x202b: 'heal_percent', 0x202c: 'near_enough', 0x202d: 'cure', 0x3000: 'way_point', 0x3001: 'free_place', 0x3002: 'room', 0x3003: 'nearest_edge'}
OPS.update({0xe000: 'nothing', 0xe001: 'is_same', 0xe002: 'is_same_side'})
WHOM = {0: 'party_leader', -1: 'nobody', -2: 'self', -3: 'target', -4: 'remembered', -5: 'other_leader'}
KIND = ('own', 'state', 'timer', 'shared', 'event', 'r', 'kept')
CMP = ('==', '!=', '<=', '<', '>=', '>')
ENDS = (0, 1, 2, 3, 4, 5, 0xd)

class Script:
    def __init__(self, data, at): self.d, self.at = data, at
    def u32(self, o): return struct.unpack_from('<I', self.d, self.at + o)[0]
    def i32(self, o): return struct.unpack_from('<i', self.d, self.at + o)[0]
    def var(self, o):                                      # kind, number, bit (ff = the whole)
        a, i, bit = self.d[self.at + o:self.at + o + 3]
        return '%s%d%s' % (KIND[a] if a < 7 else 'kind%d_' % a, i, '' if bit == 0xff else '.%d' % bit)
    def arg(self, o, bits):                                # two bits: 1 = a constant, 2 = with a fraction
        if not bits & 1: return self.var(o)
        return '%g' % struct.unpack_from('<f', self.d, self.at + o)[0] if bits & 2 else str(self.i32(o))
    def block(self, o):
        """the instructions of a block: (offset, text, target of a jump or None)"""
        out, far = [], o
        for _ in range(3000):
            start = o; w = self.u32(o); n, f, bits = w & 0xffff, w >> 16 & 0xff, w >> 24; o += 4
            if f & 0x80: bits |= (self.u32(o) & 0xffff) << 8; o += 4
            c = f & 0x7f; name = OPS.get(n, 'op%04x' % n); t = None; a = lambda k, s: self.arg(o + 4 * k, bits >> s & 3)
            if n == 0x1009: t = self.u32(o); x = 'if %s%s goto %x' % ('not ' if bits & 4 else '', a(1, 0), t); far = max(far, t)
            elif n == 0x1007: x = '%s = %s %s %s' % (self.var(o), self.var(o + 4), CMP[self.d[self.at + o + 3] % 6], a(2, 0))
            elif 0x1000 <= n <= 0x1006: x = '%s %s %s' % (self.var(o), ('=', '+=', '-=', '*=', '/=', '&=', '|=')[n - 0x1000], a(1, 0))
            elif n in (3, 4): v = self.u32(o); x = '%s %d%s' % (name, v & 0xffff, '.%d' % (v >> 16) if n == 4 else '')
            elif n == 6: x = 'r0 = random %d..%d' % (self.i32(o), self.i32(o + 4) - 1)
            elif n == 5: x = 'state %d + %s . %s' % (self.i32(o), a(1, 0), a(2, 2))
            else: x = ' '.join([name] + [a(k, 2 * k) for k in range(c)])
            o += 4 * c; out.append((start, x, t))
            if n in ENDS and o > far: break
        return out
    def show(self, title, o):
        if not o: return
        print('  %s:' % title); b = self.block(o); marks = {t for _, _, t in b if t is not None}
        for at, x, _ in b: print('    %5x%s %s' % (at, ':' if at in marks else ' ', x))
    def all(self):
        print('version %x' % (self.u32(4) >> 8)); self.show('every picture, last of all', self.u32(0x10)); self.show('on (re)start', self.u32(0x14)); self.show('once after loading', self.u32(0x18))
        for k, name in EVENTS.items(): self.show('when ' + name, self.u32(k))
        for m in range(self.u32(8) >> 16):
            r = 0x40 + 16 * m; n, at = self.u32(r) >> 16, self.u32(r + 4); print('mode %d' % m); self.show('on entry', self.u32(r + 8)); self.show('every picture', self.u32(r + 12))
            for i in range(n):
                q = at + 20 * i; print(' state %d.%d' % (m, i))
                for k, name in ((8, 'on entry'), (12, 'every picture'), (16, 'on leaving')): self.show(name, self.u32(q + k))
                for j in range(self.u32(q) >> 16): self.show('step %d' % j, self.u32(self.u32(q + 4) + 4 * j))

if __name__ == '__main__':
    data = open(sys.argv[1], 'rb').read(); where = [int(a, 16) for a in sys.argv[2:] if not a.startswith('-')]
    if not where:
        i = -1
        while (i := data.find(b'1bcb', i + 1)) >= 0:       # packed ones and other versions do not have these two numbers
            if i % 4 == 0 and data[i + 5:i + 8] == b'\x16\1\0' and 0 < struct.unpack_from('<I', data, i + 0x44)[0] < 0x10000: where.append(i)
    for a in where:
        print('script at %x' % a)
        if '-list' not in sys.argv: Script(data, a).all()
