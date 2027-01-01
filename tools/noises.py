"""The game's noises (steps, doors, weapons, water): little scores played on the instruments of a sound set. This plays them into a wave, the way the
sound processor's driver and the sound chip do (docs/sound-processor.md of radiata-decomp, section 4). Used by export_sound.py: it takes the pieces of a sound set as bytes and gives back samples; no file is read or written here.
A set comes with the instruments of set 0 behind its own. A wave is mono, 48000 Hz: where the sound comes from is worked out while the game runs."""
import hashlib, math, struct
import numpy as np
import told
S, RATE, TICK = struct.unpack_from, 48000, 800                          # a tick is a picture of 1/60 s
OCTAVE = 17144, 18160, 19240, 20384, 21596, 22880, 24244, 25684, 27212, 28828, 30544, 32360
KEYS = [OCTAVE[n % 12] >> 7 - n // 12 for n in range(84)] + [17144]       # register value of a key, the driver's own table; 1000h = 48000 Hz
STANDARD = (0x53f, 0x5fc3, 0x7f, 0x40, 0, 0)


class Sample:
    """decoded once: everything up to the end, and where it goes back to (-1 = it ends)"""
    # b: the set, at: where the sound begins; unpacks it up to its end mark
    def __init__(self, b, at):
        out, a, c, q, loop, self.loop = [], 0, 0, at, 0, -1
        while q + 16 <= len(b):
            f, s, flags = min(b[q] >> 4, 4), min(b[q] & 15, 12), b[q + 1]
            k1, k2 = ((0, 0), (60, 0), (115, -52), (98, -55), (122, -60))[f]
            if flags & 4:
                loop = len(out)
            for x in b[q + 2:q + 16]:
                for v in (x & 15, x >> 4):
                    v = ((v ^ 8) - 8 << 12 >> s) + (a * k1 + c * k2 + 32 >> 6)
                    v = max(-32768, min(32767, v))
                    a, c = v, a
                    out.append(v)
            q += 16
            if flags & 1:
                self.loop = loop if flags & 2 else -1
                break
        self.raw = b[at:q]
        self.wave = np.array(out + [0] * 4, np.float64)
        self.long = len(out)

    def at(self, place):
        """four-point interpolation at places in samples"""
        i = place.astype(np.int64)
        t = place - i
        if self.loop >= 0:
            wrap = lambda x: np.where(x >= self.long, self.loop + (x - self.long) % max(self.long - self.loop, 1), x)
        else:
            wrap = lambda x: np.minimum(x, self.long)
        w = self.wave
        a, b, c, d = (w[wrap(np.maximum(i + k, 0))] for k in (-1, 0, 1, 2))
        out = b + .5 * t * (c - a + t * (2 * a - 5 * b + 4 * c - d + t * (3 * (b - c) + d - a)))
        return out if self.loop >= 0 else np.where(i < self.long, out, 0)


class Bank:
    """instruments of one set: number -> regions"""
    # b: the set, w: where its instruments begin
    def __init__(self, b, w):
        data, q, self.of = w + S('<I', b, w + 8)[0], w + 0x20, {}
        self.b, self.data, self.samples, self.curves = b, data, {}, 0
        while q < data:
            z, number = S('<2H', b, q)
            if not z:
                break
            r, regions = q + 4, []
            while r < q + z:
                rz, back, flags, _, _, k0, k1, v0, v1, left, right, tr, fine, place = S('<HHBBH6B2bI', b, r)
                if not rz:
                    break
                tone = STANDARD
                if back:
                    tone = S('<HHBBHB', b, r + rz - 24)                  # lies behind the region it belongs to
                    if any(S('<6H', b, r + rz - 12)):
                        self.curves += 1                                  # a volume or pitch that moves: not played
                regions.append((k0, k1, v0, v1, flags & 3, left, tr, fine, place, tone, flags))
                r += rz
            self.of.setdefault(number, regions)
            q += z

    # the sound at this place, unpacked once
    def sample(self, place):
        if place not in self.samples:
            self.samples[place] = Sample(self.b, self.data + place)
        return self.samples[place]


def envelope(a1, a2, held, long):
    """level (0 to 7fff) for `long` samples of a voice let go after `held`; steps of the chip, not one by one"""
    out, level, at, phase = np.zeros(long, np.float64), 0, 0, 1
    floor = (a1 & 15) + 1 << 11
    while at < long:
        if at >= held and phase < 4:
            phase = 4
        if phase == 1:
            shift, step, down, curved = a1 >> 10 & 31, a1 >> 8 & 3, 0, a1 >> 15
        elif phase == 2:
            shift, step, down, curved = a1 >> 4 & 15, 0, 1, 1
        elif phase == 3:
            shift, step, down, curved = a2 >> 8 & 31, a2 >> 6 & 3, a2 >> 14 & 1, a2 >> 15
        else:
            shift, step, down, curved = a2 & 31, 0, 1, a2 >> 5 & 1
        cycles = 1 << max(shift - 11, 0)
        delta = (-8 + step if down else 7 - step) * (1 << max(11 - shift, 0))
        if curved and not down and level > 0x6000:
            cycles *= 4
        if curved and down:
            delta = delta * level >> 15
        until = min(at + cycles, long)
        if at < held < until:
            until = held
        out[at:until] = level
        if until - at == cycles or phase != 4:
            level = max(0, min(0x7fff, level + delta))
        at = until
        if phase == 1 and level >= 0x7fff:
            phase = 2
        elif phase == 2 and level <= floor:
            phase = 3
        elif phase == 4 and level <= 0:
            break
        if phase == 3 and (level <= 0 and down or level >= 0x7fff and not down):       # stays there until it is let go
            if at < held:
                out[at:min(held, long)] = level
                at = held
            if level <= 0:
                break
    return out, at


def events(b, q, form, end):
    """(ticks to wait afterwards, state, data 1 or length, data 2 or velocity)"""
    # a number of 7 bits a byte, as in MIDI files: number, place behind it
    def number(q):
        v = 0
        while True:
            x = b[q]
            q += 1
            v = v << 7 | x & 127
            if x < 128:
                return v, q
    out = []
    while q < end:
        s = b[q]
        wait, q = number(q + 1)
        if s < 128:
            length = wait
            if not form:
                length, q = number(q)
            out.append((wait, s, length, b[q]))
            q += 1
        else:
            out.append((wait, s, b[q], b[q + 1]))
            if s & 0xf0 == 0xb0 and b[q] == 0x7f:
                break
            q += 2
    return out


# one of the score's channels
class Channel:
    # as it stands before the score says anything
    def __init__(self):
        self.c = {7: 127, 11: 127, 0x0e: 127, 0x10: 127, 0x0c: 64, 0x11: 64, 0x15: 64, 0x16: 64, 5: 0, 0x41: 0}
        self.instrument, self.bend, self.last = 0, 0, None


def unroll(ev, limit):
    """[(tick, state, a, b)] with the loops walked through until `limit`; the ticks at which the endless loop begins anew; end tick"""
    out, t, i, stack, rounds = [], 0, 0, [], []
    while i < len(ev) and t <= limit and len(out) < 20000:
        wait, s, a, v = ev[i]
        if s & 0xf0 == 0xb0 and s >= 128 and a in (0x7c, 0x7d, 0x7e, 0x7f):
            t += wait
            if a == 0x7c:
                stack.append([i, 1, t])
            elif a == 0x7d and stack:
                top = stack[-1]
                if v == 0 or top[1] < v:
                    if v == 0:
                        if t == top[2]:                                  # a round without time would never end
                            break
                        rounds.append(t)
                        top[2] = t
                    top[1] += 1
                    i = top[0]
                else:
                    stack.pop()
            elif a == 0x7f:
                break
        else:
            out.append((t, s, a, v))
            t += wait
        i += 1
    return out, rounds, t


CONTROLS = 0, *range(2, 6), 7, 8, 0x0b, 0x0c, 0x0e, 0x0f, 0x10, 0x11, 0x15, 0x16, 0x18, 0x19, 0x1a, 0x1b, 0x1c, 0x20, 0x41, 0x7e      # that are followed, or do nothing by themselves: 2 to 4, a trembling whose depth is never set
VOLUMES = (7, 0x0b, 0x0e, 0x10)                                         # controls that are multiplied to the volume of a channel
PITCHES = (0x0c, 0x11, 0x15, 0x16)                                      # controls that shift its pitch: fine 1, 2 and transposition 1, 2
LONGEST = 6000                                                          # ticks of the longest score, with room: whether it begins again is seen at its end
RINGS = 4 * RATE                                                        # samples: a note let go longer ago than this is not heard any more


def loudness(ch, own):
    """volume of a voice, 0 to 1: the four volumes of its channel times its own (from velocity and tone)"""
    loud = ch.c[7] * ch.c[11] * ch.c[0x0e] * own >> 21
    return (ch.c[0x10] * 127 * loud >> 14) / 128


def shift(ch):
    """semitones the controls and the bend of a channel add to a key"""
    return ch.c[0x15] - 64 + ch.c[0x16] - 64 + (ch.bend * 12 / 128 + ch.c[0x0c] - 64 + ch.c[0x11] - 64) / 64


def changed(ch, out, now, loud):
    """a control has moved at sample `now`: the notes that still sound follow it (loud: volume, else pitch)"""
    for note in reversed(out):
        if now > note['end'] + RINGS:
            break
        if loud:
            note['louds'].append((now - note['at'], loudness(ch, note['own'])))
        else:
            note['keys'].append((now - note['at'], note['base'] + shift(ch)))


def voices(score, find):
    """the notes of one channel, each with the sample of its start, its end, and how to play it.
    louds, keys = [(samples after the start, value from then on)]: controls that move while the note sounds, as in a step that swells"""
    ch, on, out = Channel(), {}, []
    for t, s, a, v in score:
        kind = s & 0xf0
        if s >= 128:
            if kind == 0xb0:
                ch.c[a] = v
                if a not in CONTROLS:
                    told.note('controls in noises', '%x' % a)
                if a in VOLUMES or a in PITCHES:
                    changed(ch, out, t * TICK, a in VOLUMES)
            elif kind == 0xc0:
                ch.instrument = (ch.c.get(0x20, 0) << 14) + (v << 7) + a
                for number in range(0x18, 0x20):                       # a new instrument comes with its own envelope
                    ch.c.pop(number, None)
            elif kind == 0xe0:
                ch.bend = S('>h', bytes((a, v)))[0]      # one number with sign, high byte first, not the 14 bits of MIDI
                changed(ch, out, t * TICK, False)
            continue
        if s in on and on[s]['end'] > t * TICK:                          # still sounds: only its length is renewed. One whose length ends in this tick is let go before (06:117c), and begins anew
            if v == 0:
                on[s]['end'] = t * TICK
            elif a:
                on[s]['end'] = (t + a) * TICK
            continue
        if not v or not a or ch.c.get(8):                              # control 8: the makers silenced this channel
            continue
        for k0, k1, v0, v1, curve, left, tr, fine, place, tone, flags in find(ch.instrument):
            if not (k0 <= s <= k1 and v0 <= v <= v1) or flags & 0x80:
                continue
            vel = v * (v + 1) >> 7 if curve == 1 else v * (128 - v) >> 7 if curve == 2 else v
            own = 127 * tone[2] * 127 * vel >> 21                          # volume before the channel's
            base = s + tr + fine / 64                                      # key before the channel's shifts
            note = {'at': t * TICK, 'end': (t + a) * TICK, 'key': base + shift(ch), 'base': base, 'keys': [], 'from': None, 'glide': 0,
                    'loud': loudness(ch, own), 'own': own, 'louds': [], 'left': left, 'place': place, 'adsr': list(tone[:2]), 'instrument': ch.instrument}
            if (ch.c[0x41] >= 64 or flags & 0x40) and ch.last is not None:
                note['from'], note['glide'] = ch.last + tr, ch.c[5] or tone[5]
            for number, word, low, wide in ((0x18, 0, 8, 7), (0x19, 0, 4, 4), (0x1a, 1, 6, 7), (0x1b, 1, 0, 5), (0x1c, 0, 0, 4)):
                if number in ch.c:
                    mask = (1 << wide) - 1 << low
                    note['adsr'][word] = note['adsr'][word] & ~mask | ch.c[number] << low & mask
            on[s] = note
            out.append(note)
        ch.last = s
    return out


# how fast a sample is played for this key of its scale: 1 = as recorded (the sound chip counts in 1/0x1000 and goes up to 0x3fff)
def rate(key):
    while key <= 0:
        key += 12
    while key >= 84:
        key -= 12
    over = math.ceil(key - 1e-9)                                        # between two keys a straight line in 64 steps, down from the upper one: the bytes of the regions nearly always tune downwards
    return min(KEYS[over] - ((KEYS[over] - KEYS[over - 1]) * round((over - key) * 64) >> 6), 0x3fff) / 0x1000


SLOPE = 100 / 384 * 0x3fff                                              # samples the chip's volume takes for its whole range: 180h of 3fffh each 33 lines


def course(loud, louds, long):
    """volume for each of `long` samples: loud at first, then every value of louds, reached no faster than the driver moves the chip's volume"""
    if not louds:
        return loud
    xs, ys, now = [0], [loud], loud
    for i, (at, to) in enumerate(louds):
        if at >= long:
            break
        after = louds[i + 1][0] if i + 1 < len(louds) else long
        took = max(1, abs(to - now) * SLOPE)
        reach = now + (to - now) * min(1, (after - at) / took)           # the next change comes before it is there
        xs += [at, min(at + took, max(after, at + 1))]
        ys += [now, reach]
        now = reach
    return np.interp(np.arange(long), xs, ys)


def play(b, e, end, find, bank_of):
    """a sound at place e of a set -> (wave, where it goes back to in samples or -1, loudness when it is not at a place) or None"""
    size, _, _, _, many, _, form = S('<IHHBBBB', b, e)
    tracks = [events(b, e + 12 + o, form, min(e + size + 8, end)) for o in S('<%dI' % many, b, e + 12) if o]
    first = [unroll(t, LONGEST) for t in tracks]
    endless = [r for r in first if r[1]]
    limit = 1200
    if endless:
        periods, settle = [], 0
        for _, rounds, _ in endless:
            periods.append(rounds[1] - rounds[0] if len(rounds) > 1 else rounds[0])
            settle = max(settle, rounds[0])
        together = int(np.lcm.reduce(periods))
        if together > 1200:
            together = max(periods) * max(1, 480 // max(periods))
        length = together * max(1, -(-180 // together))                  # at least three seconds, or the same water drips every moment
        settle += max(periods)
        limit = settle + length
        first = [unroll(t, limit) for t in tracks]
    notes = [n for score, _, _ in first for n in voices(score, find)]
    if not notes:
        return None
    if not endless:                                                     # when the last channel has ended every note is let go in the next picture
        over = max(t for _, _, t in first) + 1
        for n in notes:
            n['end'] = min(n['end'], over * TICK)
    long = (limit * TICK) if endless else max(n['end'] for n in notes) + 4 * RATE
    out, used, lefts = np.zeros(long), 0, []
    for n in notes:
        room = long - n['at']
        if room <= 0:
            continue
        sample = bank_of(n['instrument']).sample(n['place'])
        step = rate(n['key'])
        need = room if sample.loop >= 0 else min(room, int(sample.long / step * (4 if n['glide'] or n['keys'] else 1)) + 2)
        level, stop = envelope(*n['adsr'], n['end'] - n['at'], need)
        stop = min(stop, need)
        if n['glide']:
            k = np.minimum(np.arange(stop) // TICK, n['glide'] + 1)
            a = rate(n['from'])
            steps = step - (step - a) * np.maximum(n['glide'] - k + 1, 0) / (n['glide'] + 1)
            place = np.concatenate(([0], np.cumsum(steps)[:-1])) if stop else np.zeros(0)
        else:
            steps = [rate(n['key'])] + [rate(k) for _, k in n['keys']]
            ends = [min(max(at, 0), stop) for at, _ in n['keys']] + [stop]
            if len(steps) > 1:                                          # it bends while it sounds
                each = np.repeat(steps, np.diff([0] + ends))
                place = np.concatenate(([0], np.cumsum(each)[:-1])) if stop else np.zeros(0)
            else:
                place = np.arange(stop) * step
        wave = sample.at(place) * level[:stop] / 0x8000 * course(n['loud'], n['louds'], stop)
        out[n['at']:n['at'] + stop] += wave
        used = max(used, n['at'] + stop)
        lefts.append((float((wave * wave).sum()), n['left']))
    flat = sum(w * l for w, l in lefts) / (sum(w for w, _ in lefts) or 1)
    if endless:
        begin, x = settle * TICK, 2400
        now, before = out[-x:].copy(), out[begin - x:begin]
        like = float((now * before).sum() / (np.sqrt((now * now).sum() * (before * before).sum()) + 1e-9))
        b1 = np.linspace(0, 1, x)
        a1 = 1 - b1
        out[-x:] = (now * a1 + before * b1) / np.sqrt(np.maximum(a1 * a1 + b1 * b1 + 2 * a1 * b1 * max(like, 0), .25))
        return out, begin, flat
    loud = np.flatnonzero(np.abs(out[:used]) >= 1)
    if not len(loud):
        return None
    return out[:loud[-1] + 1], -1, flat


# one set of noises: scores and instruments
class Set:
    # below: set 0, whose instruments come behind its own
    def __init__(self, b, below=None):
        self.b, self.head, self.below = b, S('<I', b, 4)[0], below
        self.number = S('<I', b, 12)[0]
        self.bank = Bank(b, self.head)
        self.missing = set()
        if S('<I', b, 0x20)[0] != 0xffffffff:
            self.table = ()
            return
        low = min(x for x in S('<4I', b, 0x24) if x)
        self.table = S('<%dI' % ((low - 4) // 4), b, 0x24)

    # the instruments number belongs to
    def bank_of(self, number):
        return self.bank if number in self.bank.of or not self.below else self.below.bank

    # the regions of an instrument; what is missing is noted
    def find(self, number):
        regions = self.bank_of(number).of.get(number, ())
        if not regions:
            self.missing.add(number)
        return regions

    def key(self, n):
        """the same score on the same instruments has the same name in every set"""
        e = 0x20 + self.table[n]
        size, _, _, _, many, _, form = S('<IHHBBBB', self.b, e)
        h = hashlib.md5(self.b[e + 9:e + size])
        for o in S('<%dI' % many, self.b, e + 12):
            if o:
                for _, s, a, v in events(self.b, e + 12 + o, form, min(e + size + 8, self.head)):
                    if s & 0xf0 == 0xc0:
                        i = (v << 7) + a
                        for r in self.find(i):
                            h.update(repr(r[:8] + r[9:]).encode() + self.bank_of(i).sample(r[8]).raw)
        return h.hexdigest()[:12]

    # noise n as a wave, see play() below
    def play(self, n):
        return play(self.b, 0x20 + self.table[n], self.head, self.find, self.bank_of)
