"""storyscript.py FILE [N] [-list] | -check FOLDER... | -find WHAT FOLDER... -- the story scripts of a file (docs/story-scripts.md) as text. FILE is any unpacked file of the disc or a saved memory
image: every script in it is found by its "EVD". N shows only that one, -list only where they are. -check decodes everything below the folders and counts what does not fit;
-find shows every line there that contains WHAT (a regular expression, such as "set flag 394$" or "V60 =").
With the disc's image: storyscript.py ISO room:31 | person:112 | scene:508 | NUMBER [-list]. In -check and -find an image can stand in place of a folder; A B behind it takes
every B-th file from the A-th on, so that several runs can share the work."""
import os, re, struct, sys

NAMES = {0x00: 'end', 0x01: 'become_if', 0x02: 'jump', 0x03: 'wait', 0x04: 'start', 0x05: 'end_if', 0x06: 'scene', 0x0a: 'begin', 0x0b: 'stop', 0x0d: 'jump_table', 0x0e: 'event',
         0x0f: 'pause', 0x10: 'flags', 0x11: 'screen_state', 0x12: 'clock', 0x13: 'clock_switch', 0x14: 'set', 0x15: 'own', 0x16: 'fight_setup', 0x17: 'fight_member', 0x18: 'party',
         0x19: 'items', 0x1a: 'wear', 0x1b: 'window', 0x1c: 'come_back', 0x1d: 'game_speed', 0x1e: 'bundle', 0x1f: 'standstill', 0x20: 'actor', 0x21: 'actor_away', 0x22: 'model',
         0x23: 'motion', 0x24: 'motion_values', 0x25: 'motion_stop', 0x26: 'attach', 0x27: 'detach', 0x28: 'route', 0x29: 'route_stop', 0x2a: 'move', 0x2b: 'motion_place', 0x2c: 'alpha_mark',
         0x2d: 'look_at', 0x2e: 'nothing', 0x2f: 'body_bits', 0x30: 'place', 0x31: 'figure_values', 0x32: 'colour', 0x33: 'eyes', 0x34: 'face', 0x35: 'leave_when', 0x36: 'actor_value', 0x37: 'actor_effect',
         0x38: 'actor_emitter', 0x39: 'actor_list', 0x3a: 'actor_tie', 0x3b: 'hair_damping', 0x40: 'room_order', 0x41: 'people_enter', 0x42: 'room_start', 0x43: 'room_drop', 0x44: 'room_switch',
         0x45: 'room_motion', 0x46: 'room_part_stop', 0x47: 'room_hide', 0x48: 'floor', 0x49: 'floor_move', 0x4a: 'room_shake', 0x4b: 'room_speed', 0x4c: 'room_values', 0x4d: 'object_fade', 0x4e: 'room_ask',
         0x4f: 'fade_walls_for', 0x50: 'camera_use', 0x51: 'camera_mode', 0x52: 'camera_place', 0x53: 'camera_motion', 0x54: 'camera_move', 0x55: 'camera_look', 0x56: 'camera_path',
         0x57: 'camera_shake', 0x58: 'camera_shake_end', 0x59: 'camera_track', 0x5a: 'camera_focus', 0x60: 'picture_load', 0x61: 'picture_order', 0x62: 'sprite', 0x63: 'sprite_clear',
         0x64: 'flat_animation', 0x65: 'flat_animation_stop', 0x66: 'layer_order', 0x67: 'fade', 0x68: 'screen_look', 0x69: 'layer_mode', 0x6a: 'sprite_move', 0x70: 'music', 0x71: 'music_back_to',
         0x72: 'music_clear', 0x73: 'music_volume', 0x74: 'sound_set', 0x75: 'sound', 0x76: 'sound_stop', 0x78: 'echo', 0x79: 'listener', 0x7a: 'sound_mute', 0x7c: 'film',
         0x7d: 'film_end', 0x80: 'vibration_load', 0x81: 'vibration_play', 0x82: 'vibration_stop', 0x83: 'vibrate', 0x88: 'message_load', 0x89: 'message', 0x8a: 'black_bars', 0x8b: 'portrait',
         0x8e: 'text_place', 0x8f: 'text', 0xa0: 'actor_order', 0xa1: 'nothing', 0xc0: 'plan', 0xc1: 'room_of', 0xc2: 'nothing', 0xc3: 'reaction', 0xc4: 'motion_packs', 0xc5: 'wake_up',
         0xc6: 'follow', 0xc7: 'companion', 0xd0: 'fighter', 0xd1: 'part_scale', 0xd2: 'fighter_list', 0xd3: 'actor_copy', 0xd4: 'gap_to_place', 0xd5: 'effect', 0xd6: 'brain_order',
         0xe0: 'actor_note', 0xe1: 'flag_group_ask', 0xe2: 'flag_group_set', 0xf0: 'label', 0xf1: 'nothing', 0xff: 'nothing'}
# commands that begin with an actor when bit 0 of the bits is set; without the bit it is the script's own actor
ACTOR = {0x17, 0x19, 0x1a, 0x20, 0x21, 0x22, 0x23, 0x24, 0x25, 0x26, 0x27, 0x28, 0x29, 0x2a, 0x2b, 0x2c, 0x2d, 0x2f, 0x30, 0x31, 0x32, 0x33, 0x34, 0x35, 0x36, 0x37, 0x38, 0x3b, 0x8b,
         0xc0, 0xc1, 0xc4, 0xd0, 0xd1, 0xd3, 0xe0}
ASK = {0x00: 'hp', 0x01: 'max_hp', 0x02: 'max_hp_limit', 0x03: 'eva', 0x06: 'money', 0x07: 'luk', 0x08: 'actor+30', 0x09: 'affection', 0x0a: 'guarded_hits_taken',
       0x0b: 'hits_taken', 0x0c: 'ailment', 0x0d: 'friend_now', 0x0e: 'ground_piece', 0x0f: 'spoken_to', 0x10: 'kicked', 0x11: 'doing_now', 0x12: 'own_story',
       0x13: 'record+6c', 0x14: 'group', 0x16: 'weapon', 0x17: 'worn_kind2', 0x18: 'actor_bits', 0x19: 'room', 0x1a: 'who', 0x1b: 'record+8b', 0x1c: 'record+8c',
       0x1d: 'own_bits', 0x1e: 'duel_not_lost', 0x1f: 'motion', 0x20: 'motion_kind', 0x21: 'plan_percent', 0x22: 'group_flag', 0x23: 'counts_reset_nightly',
       0x24: 'ground0', 0x25: 'ground1', 0x26: 'ground2', 0x27: 'ground3', 0x28: 'ground4', 0x29: 'ground5', 0x2a: 'camera_area', 0x2b: 'items_carried', 0x2c: 'in_hurry',
       0x2d: 'own0', 0x2e: 'own1', 0x2f: 'own2', 0x30: 'own3', 0x31: 'own4', 0x32: 'target', 0x33: 'spell_time', 0x34: 'motion_next', 0x35: 'motion_next_kind',
       0x36: 'spell_level', 0x37: 'fighter_owner', 0x38: 'is_woman', 0x39: 'item_in_use', 0x3a: 'throw_row', 0x3b: 'thrown_down', 0x3c: 'touched',
       0x3d: 'route_percent', 0x3e: 'variant', 0x3f: 'volty_percent', 0x40: 'model_kind', 0x41: 'not_on_list', 0x42: 'first_stolen', 0x43: 'level',
       0x44: 'experience', 0x45: 'motion_frame', 0x46: 'order', 0x47: 'group_link', 0x48: 'won_once', 0x4a: 'save_just_loaded'}
WHO = {0x26ac: 'leader', 0x26b2: 'speaker', 0x26de: 'hung0', 0x26df: 'hung1', 0x26e0: 'hung2', 0x26f2: 'companion0', 0x26f3: 'companion1', 0: 'self'}
WHO.update({0x26ad + i: 'party%d' % i for i in range(5)}); WHO.update({0x26b3 + i: 'party_sorted%d' % i for i in range(5)}); WHO.update({0x26e1 + i: '*v%d' % i for i in range(10)})
CMP = {0: '==', 2: '>=', 3: '>'}; NOT = {'==': '!=', '>=': '<', '>': '<='}
WAIT = {3: ('fade', {0: 'fade', 1: 'old picture caught'}), 4: ('message', {}), 5: ('camera', {}), 8: ('vibration', {}), 9: ('room', {}), 0xd: ('music', {})}
GROUP = {0: 'leads', 1: 'is in the party', 2: 'is a person', 3: 'is 1001-1176', 4: 'is 2001-2250', 5: 'is 3001-3186', 6: 'is 4001-4299', 7: 'is a fighter'}

def number(x):
    f = struct.unpack('<f', struct.pack('<I', x))[0]
    return '%.6g' % f if 1e-4 < abs(f) < 1e7 and x & 0x7fffffff > 0x30000000 else str(x) if x < 100000 else str(x - (1 << 32)) if x > 0xffff0000 else '%x' % x + 'h'
def numbers(p):
    """argument words as text; four words that hold letters are the name of a part"""
    out, i = [], 0
    while i < len(p):
        s = struct.pack('<4I', *p[i:i + 4]).rstrip(b'\0') if i + 4 <= len(p) else b''
        if len(s) > 2 and all(48 <= c < 123 for c in s): out.append('"%s"' % s.decode()); i += 4
        else: out.append(number(p[i])); i += 1
    return ' '.join(out)
def who(x): n, c = x & 0xffff, x >> 16 & 0xff; return WHO.get(n, str(n)) + ('#%d' % c if c else '')
def var(n): return 'v%d' % (n - 1000) if 1000 <= n < 1010 else 'random' if n == 0 else 'V%d' % n if n < 256 else {1100: 'own_b0', 1101: 'waiting', 1102: 'own_b3'}.get(n, 'var%d' % n)
def flags(n, more): return 'flag %x' % n + ('..%x' % (n + more) if more else '')
def place(n): return {1010: 'ground of self', 1011: 'own place', 1012: 'fighter place', 1013: 'own place back'}.get(n, '*v%d' % (n - 1000) if 1000 <= n < 1010 else 'place %d' % n)

def condition(kind, a, b):
    k, neg = kind & 0x7f, kind >> 7; op = CMP.get(a >> 29 & 3, '?'); op = NOT.get(op, op) if neg else op; val = var(b) if a >> 31 else number(b); no = 'not ' if neg else ''
    if k == 0: return no + 'always'
    if k == 1: return '%s %s %s' % (flags(a & 0xffff, a >> 16 & 15), op, val)
    if k == 2: return '%s %s %s' % (var(a & 0xfff), op, val)
    if k == 3: return no + '%s of buttons %x+%x %s' % ('all' if a >> 16 & 1 else 'any', a & 0xffff, b & 0xffff, 'pressed' if a >> 17 & 1 else 'held')
    if k == 4: return 'clock%s(%s) %s %s' % (('', '0', '1', '?')[a >> 4 & 3], ' '.join(n for i, n in enumerate(('second', 'minute', 'hour', 'day')) if a >> i & 1), op, val)
    if k == 5: return '%s %s %s' % ('message time' if a & 1 else 'message line', op, val)
    if k == 6: return no + '%s within %d of %s%s' % (who(a), b >> 16 & 0x3fff, place((a >> 24 | b << 8) & 0xffff) if b >> 30 & 1 else who((a >> 24 | b << 8) & 0xffffff), ' (flat)' if b >> 31 else '')
    if k == 7: return '%s.%s %s %s' % (who(a & 0xffff), ASK.get(a >> 16 & 255, 'ask%x' % (a >> 16 & 255)), op, val)
    if k == 8: return no + '%s %s' % (who(a & 0xffff), GROUP.get(a >> 24, '?'))
    if k == 9: return no + '%s %s %s (%g deg, +-%d)' % (who(a), 'looks the same way as' if b >> 31 else 'faces', {0: 'a direction', 1: who((a >> 24 | b << 8) & 0xffffff), 2: place((a >> 24 | b << 8) & 0xffff)}.get(b >> 28 & 7, '?'), (b >> 16 & 31) * 11.25, (b >> 21 & 127) * 2)
    if k == 0xa: return no + 'script %s%s%s %s' % (var(b & 0xffff) if b >> 29 & 1 else b & 0xffff, ' kind %d' % (a >> 24) if b >> 31 else '', ' of ' + who(a) if b >> 30 & 1 else '', 'exists' if b >> 28 & 1 else 'runs')
    if k == 0xb: return '%s.ground%d %s %s' % ('anybody' if a >> 28 & 1 else who(a), a >> 24 & 15, op, val)
    if k == 0xc: return no + '%s == %d' % ('room of ' + who(a & 0xffff) if not b >> 29 else 'room in place %d' % ((b >> 29) - 1), b & 0xffff)
    if k == 0xd: return no + '%s.record+%x == %d' % (who(a & 0xffff), 0x7e if b >> 31 else 0x7c, b & 0xffff)
    if k == 0xe: return no + '%s has a model' % who(a)
    if k == 0xf: return no + 'last fight was %x' % (a & 0xffff)
    if k == 0x10: return '%s of %s %s %s' % ('item %d' % (a >> 14 & 0x3fff) if a >> 14 & 0x3fff else 'things', who(a & 0x3fff), op, val)
    if k == 0x11: return no + ('a wall lies within %d of %s, %d deg from where he looks' % (b & 0xffff, who(a), b >> 16 & 0x7fff) if b >> 31 else 'a wall lies between %s and %s' % (who(a), who(b & 0xffffff)))
    if k == 0x12: return 'height of %s over the floor %s %s' % (place(a & 0xffff) if a >> 28 & 1 else who(a), op, val)
    if k == 0x13: return 'hits landed by %s%s %s %s' % (who(a), '' if a >> 28 & 1 else ' (guarded ones too)', op, val)
    return no + 'kind%x(%x, %x)' % (k, a, b)

GAME = {0: 'game.wide_picture', 1: 'game.picture_mode', 2: 'game.131', 3: 'game.sound_output', 4: 'game.play_time', 5: 'game.surprise', 6: 'game.party_size', 7: 'game.stick7',
        8: 'game.stick8', 9: 'game.stick9', 0xa: 'game.sticka', 0xb: 'game.30_pictures', 0xc: 'game.program', 0xd: 'game.busy'}
def side(k, x):
    if k == 0: return flags(x & 0xffff, x >> 16 & 0xff)
    if k == 1: return var(x & 0xffff)
    if k == 2: return '%s.%s' % (who(x & 0xffffff), ASK.get(x >> 24, 'ask%x' % (x >> 24)))
    if k == 3: return GAME.get(x & 0xffff, 'game%x' % (x & 0xffff))
    if k == 4: return 'item%d.%d' % (x & 0xffff, x >> 24)
    if k == 5: return '%s.%s' % (place(x & 0xffff), 'xyzw'[x >> 24 & 3])
    return number(x) if k == 15 else 'side%x(%x)' % (k, x)

class Script:
    def __init__(self, data, at, end=None):
        self.at, end = at, len(data) if end is None else end; self.w = struct.unpack_from('<%dI' % ((end - at) // 4), data, at); self.bad = []; t = self.w[2]; self.stop = t if 0 < t < len(self.w) else len(self.w)
        self.labels = list(self.w[t + 1:t + 1 + (self.w[t] & 0xffff)]) if 0 < t < len(self.w) else []; self.lines = self.decode(); self.size = self.stop + (1 + len(self.labels) if self.labels else 0)
    def decode(self):
        """(word, text, goes on, target or None); a script without labels ends at its last 'end' nothing jumps over"""
        out, i, far = [], 3, 0; self.go = {}
        while i < self.stop:
            h = self.w[i]; op, n, b = h & 255, h >> 8 & 255 if h & 255 < 0xf0 else 0, h >> 16 & 255; a = self.w[i + 1:i + 1 + n]
            if i + 1 + n > self.stop or op not in NAMES: self.bad.append((i, h)); self.stop = i; break
            x, t = self.text(i, h, op, b, a)
            if t is not None: far = max(far, t); self.go[t] = 1
            out.append((i, x, h >> 31, t)); i += 1 + n
            if op == 0 and i > far and not self.labels: self.stop = i; break
        have = {l[0] for l in out} | {self.stop}; self.bad += [(l[0], 'jump to %d' % l[3]) for l in out if l[3] is not None and l[3] not in have]; return out
    def text(self, i, h, op, b, a):
        name = NAMES[op]; p = list(a); t = None; own = ''
        if op == 2: k = a[0] >> 24; x = (a[0] & 0xffffff) - ((a[0] & 0x800000) << 1); t = i + 2 + (2 if k else 0) + x; return ('if %s goto %d' % (condition(k, a[1], a[2]), t) if k else 'goto %d' % t), t
        if op == 5: return 'end if ' + condition(b, a[0], a[1]), t
        if op in (1, 4, 0xb):
            k, num = a[0] >> 24, a[0] & 0xffff; p = p[1:]; c = ' if ' + condition(k, p[0], p[1]) if k else ''; p = p[2:] if k else p; f = a[0] >> 16 & 15 if op == 4 else 0
            return '%s script %d kind %d%s%s%s%s' % (name.split('_')[0], num, b & 15, ' for ' + who(p[0]) if b & 16 and p else '', c, ''.join(s for j, s in enumerate((' +actor', ' +part', ' +variables', ' +place')) if f >> j & 1), ' (waits for it)' if op == 4 and b & 0x80 else ''), t
        if op == 3 and a:
            k, m = a[0] & 0xffff, a[0] >> 16; soft = {0: '', 1: ' (goes on)', 2: ' (only asks)', 3: ' (no longer)'}[b >> 6]
            if k == 1: s = '%g/60 s' % struct.unpack('<f', struct.pack('<I', a[1]))[0] if len(a) > 1 else 'time'
            elif k == 6 and len(a) > 1: s = '%s: %s' % (who(a[1]), ' '.join(q for j, q in enumerate(('motion', 'route', 'turning', 'turning', 'opacity', 'colour', 'size', 'particles', 'blending')) if m >> j & 1))
            elif k == 7 and len(a) > 1: s = 'script %d kind %d' % (a[1] & 0xffff, a[1] >> 16 & 255)
            elif k == 2: s = 'loading %x' % m
            elif k == 10: s = 'part of the room, %x' % m
            else: s = WAIT[k][1].get(m, WAIT[k][0] + (' %d' % m if m else '')) if k in WAIT else 'kind %d.%d' % (k, m)
            return 'wait %s%s' % (s, soft), t
        if op == 0xd: return 'jump_table %s, labels of kind %d%s' % (('%s' % (number(a[0]) if a else '?'), side(0, a[0]) if a else '?', var(a[0]) if a else '?', 'second of the day')[b & 3], b >> 5, '' if b & 8 else ' (or the last one below)'), t
        if op == 0x10: n = b & 15; v = a[0] >> 16 & (2 << n) - 1; return ('%s flag %x' % ('set' if v else 'clear', a[0] & 0xffff) if not n else '%s = %x' % (flags(a[0] & 0xffff, n), v)), t
        if op == 0x14: k = a[0]; return '%s %s %s' % (side(k >> 4 & 15, a[1]), ('=', '+=', '-=', '*=', '/=', '%=', '&=', '|=')[k & 7], side(k >> 8 & 15, a[2])), t
        if op == 0x12 and b >> 2 & 3: c = 'clock' + ('', '0', '1', '?')[b & 3]; return '%s = %s' % ((var(a[0]), c) if b >> 2 & 3 == 1 else (c, var(a[0]))), t
        if op == 0xa: return 'begin %s (flag 63 = started)' % {1: 'the field', 2: 'the fight', 5: 'the title', 6: 'the fight without zoom'}.get(b & 63, b & 63), t
        if op == 0x18: return '%s %s' % (('out of the party:', 'into the party:', 'leads:', 'must stay in the party:')[b & 3], who(a[0])), t
        if op == 0x1b: return 'window %d order %d%s' % (a[0] & 0xffff, a[0] >> 16, ''.join(' ' + number(x) for x in a[1:])), t
        if op == 0x40: return 'order room %s, place %d' % (var(a[0] & 0xffff) if b & 0x80 else a[0] & 0xffff, b & 3), t
        if op == 0x83: return 'vibrate %d pictures, big %d small %d' % (a[0] >> 16, a[0] & 255, a[0] >> 8 & 1), t
        if op == 0xf0: return 'label %d.%d' % (h >> 28 & 7, h >> 8 & 0xfffff), t
        if op == 0xd5 and p:
            q = p[1:]; by = who(q.pop(0)) if b & 1 and q else 'self'; on = who(q.pop(0)) if b & 2 and q else 'self'
            return '%s effect %x by %s on %s %s' % ('end' if b & 128 else 'start', p[0], by, on, numbers(q)), t
        if op == 0x3a and p: q = p[1:]; own = who(q.pop(0)) if b & 1 and q else 'self'; return '%s actor_tie %d way %d /%x %s' % (own, p[0] & 255, p[0] >> 8 & 255, b & ~1, numbers(q)), t
        if op == 0x6a and p: return 'sprite_move /%x sprite %d bits %x %s' % (b, p[0] & 0xffff, p[0] >> 16, numbers(p[1:])), t
        if op in ACTOR: own = (who(p.pop(0)) if p else '?') if b & 1 else 'self'; b &= ~1
        if op == 0xc1: return '%s is in %s' % (own, 'no room' if b & 0x80 or not b & 2 or not p else var(p[0] & 0xffff) if b & 4 else 'room %x' % (p[0] & 0xffff)), t
        if op == 0x23 and len(p) > 1:
            q = p[2:]; s = '%s motion %d.%d, blend %d' % (own, p[1] & 0xffffff, p[1] >> 24, p[0] & 0xffff)
            for j, m in ((1, 'from'), (2, 'time'), (3, 'to'), (4, 'speed')):
                if b >> j & 1 and q: s += ', %s %s' % (m, number(q.pop(0)))
            return s + ''.join(' ' + number(x) for x in q), t
        if op == 0x28: s = [number(x) for x in p] if len(p) % 3 else ['(%s, speed %g)' % (place(p[j] & 0xffff) if p[j + 1] >> 16 & 1 else ' '.join(str(v - 65536 if v > 32767 else v) for v in (p[j] & 0xffff, p[j] >> 16, p[j + 1] & 0xffff)), (p[j + 2] & 0xffff) / 1000) for j in range(0, len(p), 3)]; return '%s route %s' % (own, ' '.join(s)), t
        return ' '.join([own] * bool(own) + [name] + (['/%x' % b] if b else []) + [numbers(p)] * bool(p)), t
    def show(self):
        w = self.w[1]; print('version %d%s%s, %d words' % (self.w[0] >> 24, ', starts at once' if w & 1 else '', ('', ', one per kind and number', ', one per actor', ', one per actor, kind and number')[w >> 1 & 3], self.stop))
        for i, x, on, _ in self.lines: print('%5d%s %s%s' % (i, ':' if i in self.go else ' ', x, '' if on or x == 'end' else '   ..'))
        for b in self.bad: print('  does not fit:', b)

def scripts(data):
    at = data.find(b'EVD')
    while at >= 0:
        if at % 4 == 0 and at + 12 <= len(data) and data[at + 3] == 1 and data[at + 4] < 16 and data[at + 5:at + 8] == b'\0\0\0' and struct.unpack_from('<I', data, at + 8)[0] < 0x10000: yield at
        at = data.find(b'EVD', at + 3)

def whole(data, at): s = Script(data, at); return s.w[:s.size]

def on_disc(iso, what=None, a=0, b=1):
    """(where it is, data) of all pieces of the disc with scripts, or only of one file or scene"""
    import disc
    D = disc.Disc(iso); scene = what and what.startswith('scene:'); T = D.file(5); T = next(T[p:p + z] for i, _, p, z in disc.pack(T) if i == 0)
    at = struct.unpack_from('<%dI' % struct.unpack_from('<H', T, 4), T, 8); names = {}
    for i, x in enumerate(at): names[x] = i                                                      # scenes without anything share the place of the next one
    for n in [186] if scene else [disc.number(what)] if what else [n for n in D.numbers() if n > 1][a::b]:
        try: parts = list(disc.parts(D.file(n)))
        except (struct.error, IndexError): continue                                                 # not a file made of pieces
        for x, d in parts:
            if scene and x != at[int(what[6:])]: continue
            where = ('scene %d' % names[x] if n == 186 and x in names else 'file %d%s' % (n, ' part %d' % x if x else '')) + ', '; have = set()
            for name, _, y in disc.pieces(d):
                yield where + 'piece ' + name, y; have.update(whole(y, at) for at in scripts(y))
            if d[:2] == b'SL' or b'EVD' not in d: continue
            starts = list(scripts(d))                                                               # packs in packs without a head of their own (the director, 1471) hide some
            for q, z in zip(starts, starts[1:] + [len(d)]):
                if whole(d[:z], q) not in have and not Script(d[:z], q).bad: yield where + 'at %x' % q, d[q:z]

if __name__ == '__main__':
    p = [x for x in sys.argv[1:] if x[0] != '-']
    if '-check' in sys.argv or '-find' in sys.argv:
        what = re.compile(p.pop(0)) if '-find' in sys.argv else None; n = m = bad = 0; seen = set(); used = {}
        def folder(top):
            for d, _, fs in os.walk(top):
                for f in fs:
                    with open(os.path.join(d, f), 'rb') as h: b = h.read(4); b = b + h.read() if b[:3] == b'EVD' or b == b'Kods' or b == b'kods' else b''
                    yield os.path.relpath(os.path.join(d, f), top), b
        share = [int(x) for x in p if x.isdigit()]
        for top in [x for x in p if not x.isdigit()]:
            for f, b in on_disc(top, None, *share) if os.path.isfile(top) else folder(top):
                for at in scripts(b):
                    s = Script(b, at); key = s.w[:s.size]
                    if key in seen: continue
                    seen.add(key); n += 1; m += len(s.lines)
                    for i, x, _, _ in s.lines if what else ():
                        if what.search(x): print('%s %x %d: %s' % (f, at, i, x))
                    if s.bad: bad += 1; print(f, '%x' % at, s.bad[:3])
        print('%d different scripts, %d commands, %d scripts with something that does not fit' % (n, m, bad)); sys.exit()
    if len(p) > 1 and p[0].lower().endswith('.iso'):
        for f, b in on_disc(p[0], p[1]):
            for at in scripts(b):
                s = Script(b, at); print('==== %s: %d commands' % (f, len(s.lines)))
                if '-list' not in sys.argv: s.show()
        sys.exit()
    data = open(p[0], 'rb').read()
    for k, at in enumerate(scripts(data)):
        if len(p) > 1 and k != int(p[1]): continue
        s = Script(data, at); print('==== script %d at %x: %d commands' % (k, at, len(s.lines)))
        if '-list' not in sys.argv: s.show()
