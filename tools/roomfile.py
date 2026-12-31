"""Reads the graphics of a room from an extracted disc: RMAC / FPS_ files (docs/formats.md).

chunks(b)      every chunk: offset, tag, size
mesh(b, o)     the batches of an FPS chunk: positions, normals, uvs, colours, strip lengths
texture(b, o)  the picture an FPS chunk uses: (key, RGBA array) or None
nodes(b, o)    the scene tree (FSS chunk): names, parents, transforms, mesh offsets
"""
import os, re, struct
import numpy as np
import told

S = struct.unpack_from
CODES = 0, 2, 4, 6, 8, 0xc, 0xe, 0x10, 0x12, 0x14, 0x16, 0x1a, 0x1c, 0x28, 0x2c, 0x30, 0x32       # codes for extra work that are dealt with: bones, forms of numbers, a picture that moves; fur, second pictures, mirrors, edges in layers.py (vu1-meshes.md, 8). The others: docs/coverage.md
SIZE = {0: 4, 1: 2, 2: 1, 4: 8, 5: 4, 6: 2, 8: 12, 9: 6, 10: 3, 12: 16, 13: 8, 14: 4, 15: 2}


# as told above
def chunks(b):
    o = 0
    while o + 16 <= len(b):
        tag, size, _, step = b[o:o + 4].rstrip(b'\0').decode('latin1'), *S('<3I', b, o + 4)
        yield o, tag, size
        if not step:
            return
        o += step


def bounds(b, o):
    """lowest and highest corner as the file states them"""
    return np.array(S('<3f', b, o + 0x2c)), np.array(S('<3f', b, o + 0x38))


def batches(b, q, end, count):
    """reads VIF unpack commands; one batch = strip lengths, normals, uvs, colours, positions, for figures also two bones and weights per corner"""
    out, cur, number, palette, blend, side, bare, alone, deep = [], {}, 0, 0, 0, 1, False, False, False
    second, codes, wanted = None, (), {}                     # second picture of the material; codes of this batch; row -> code whose numbers stand there, behind the corners
    extra = ()                                              # rows whose first number says which shift of the picture counts for this batch
    mask, row = 0, (0, 0, 0, 0)
    while q + 4 <= end:
        c, = S('<I', b, q)
        cmd, n = c >> 24 & 0x7f, (c >> 16 & 255) or 256
        if len(out) == count and cmd != 0x6c and c:         # after the last batch only its weights can follow
            break
        q += 4
        if cmd >= 0x60:
            k = cmd & 15
            raw = b[q:q + SIZE[k] * n]
            q += (SIZE[k] * n + 3) & ~3
            if cmd == 0x6d and c & 0x3ff == 0 and n == 7:   # rows 4 and 5: codes for extra work. 30, 32 = the picture moves (vu1-meshes.md of radiata-decomp, 8)
                v = S('<28h', raw)
                extra = [v[16 + i] for i in range(4) if v[20 + i] in (0x30, 0x32)]
                codes = [c_ for c_ in v[20:24] if c_ > 8]
                wanted = {v[16 + i]: v[20 + i] for i in range(4) if v[20 + i] in (0xc, 0xe, 0x12, 0x28, 0x2c)}
                for code in v[20:24]:
                    if code not in CODES:
                        told.note('codes for extra work in batches of meshes', '%x' % code)
            elif cmd == 0x6c and n == 1 and c & 0x3ff in extra and (cur or out):
                (cur or out[-1])['shift'] = 1 + (S('<I', raw)[0] & 1)
                continue
            elif not cur and out and c & 0x3ff in wanted and cmd in (0x65, 0x6c):
                out[-1].setdefault('rows', {})[wanted.pop(c & 0x3ff)] = raw
                continue
            if cmd == 0x62:
                cur = {'strips': list(raw), 'picture': (-1, 0) if bare else (number, palette), 'blend': blend, 'front': side == 0, 'side': side, 'bare': bare, 'alone': alone, 'deep': deep, 'codes': codes, 'second': second}
            elif not cur:                                   # between two batches: a head (address 7), or the weights of the last one
                if cmd == 0x6c and c & 0x3ff == 7 and n >= 8:
                    alone = S('<I', raw, 20)[0] == 0                                  # kind of light: 0 = its own colour, whatever the room says
                    blend, (number, palette) = raw[16], S('<2I', raw, 7 * 16 + 8)     # hold until the next head
                    deep = raw[16] != 0 and S('<I', raw, 0x1c)[0] == 0                # see-through, and yet it writes its depth (no_depth_write, material +2c)
                    side = S('<I', raw, 7 * 16)[0]                                    # 0 = drawn from its front only, 1 from both sides, 2 from both, but only from its front while the whole mesh is mixed because its opacity is below 1 (vu1-meshes.md of radiata-decomp, 7a)
                    bare = not S('<I', raw, 5 * 16 + 4)[0] >> 15 & 0x10                # drawn without a picture (TME of the tag for the strips)
                    second = None                                                     # (blending, picture, palette, mixed at all) of the second one (material +84 to +ec)
                    if n >= 14 and S('<I', raw, 0x74)[0]:
                        how = S('<I', raw, 0xb4)[0] >> 15
                        second = raw[0x80], S('<I', raw, 0xd8)[0] if how & 0x10 else -1, S('<I', raw, 0xdc)[0], bool(how & 0x40)
                if cmd == 0x6c and c & 0x3ff != 7 and out and n == len(out[-1]['pos']):
                    out[-1]['bones'] = np.maximum(np.frombuffer(raw, '<u4').reshape(n, 4)[:, ::2].astype(int) - 0x290, 0) // 4
                    out[-1]['weights'] = np.frombuffer(raw, '<f4').reshape(n, 4)[:, 1::2]
            elif cmd in (0x68, 0x6c):
                cur.setdefault('v3', []).append(np.frombuffer(raw, '<f4').reshape(n, 3 if k == 8 else 4)[:, :3])
            elif cmd in (0x69, 0x6d):
                cur.setdefault('v3', []).append(np.frombuffer(raw, '<i2').reshape(n, 3 if k == 9 else 4)[:, :3])
            elif cmd == 0x75:
                cur['uv'] = np.frombuffer(raw, '<i2').reshape(n, 2) / 4096.0
            elif cmd == 0x6e:
                cur['rgba'] = np.frombuffer(raw, 'u1').reshape(n, 4)
            elif cmd == 0x72 and not c & 0x4000:              # one normal for all, whole in the row
                cur.setdefault('v3', []).append(np.tile(np.frombuffer(struct.pack('<3I', *row[:3]), '<f4' if row[3] == 0x3f800000 else '<i4'), (n, 1)))
            elif cmd == 0x72:
                g = np.frombuffer(raw, 'u1')                    # one number per corner; the mask says which channels are the same for all and wait in the row
                cur['rgba'] = np.stack([np.full(n, row[i] & 255, 'u1') if mask >> 2 * i & 3 == 1 else g for i in range(4)], 1)
        elif cmd == 1 and c & 0xffff == 0x101 and 'v3' in cur:     # end of the batch
            v = cur.pop('v3')
            cur['pos'], cur['normal'] = v[-1], v[0] if len(v) > 1 else None
            if cur['pos'].dtype.kind == 'i':                # small meshes and figures: whole numbers
                cur['pos'] = cur['pos'] / 16.0
            if cur['normal'] is not None and cur['normal'].dtype.kind == 'i':
                cur['normal'] = cur['normal'] / 4096.0
            out.append(cur)
            cur = {}
        elif cmd == 0x20:
            mask, = S('<I', b, q)
            q += 4
        elif cmd in (0x30, 0x31):
            row = S('<4I', b, q) if cmd == 0x30 else row
            q += 16
        elif not (cmd < 8 or cmd in (0x10, 0x11, 0x13, 0x14, 0x15, 0x17)):
            raise ValueError('command %02x at %x' % (cmd, q - 4))
    return out


def mesh(b, o):
    """[(see_through, batches)] of the FPS chunk at o; 0x44 counts the batches of both parts together"""
    parts, left, out = S('<2I', b, o + 0x10), S('<I', b, o + 0x44)[0], []
    if left and not any(parts):
        parts = 0x60, 0                                         # eight meshes on the disc name no part but have batches: the game begins at 60 whatever stands there (Chunks_Rewind 00230320), and draws them with what is solid
    size = S('<I', b, o + 4)[0] + 0x10
    for p, clear in sorted((p, i == 1) for i, p in enumerate(parts) if p):
        out.append((p, clear, batches(b, o + p + 0x10, o + min([x + 0x10 for x in parts if x > p] + [size]), left)))
        left -= len(out[-1][2])
    if left:
        raise ValueError('%d batches missing at %x' % (left, o))
    numbers = materials(b, o)
    for _, _, q in out:
        for x in q:
            x['alone'] = x['alone'] and b[o + 0x4e] != 0        # a lit mesh, but this batch is not (layers.py)
            if x['second']:
                x['second'] = x['second'][0], -1 if x['second'][1] < 0 else numbers.index(x['second'][1]) if x['second'][1] in numbers else 0, *x['second'][2:]
            x['picture'] = -1 if x['bare'] else numbers.index(x['picture'][0]) if x['picture'][0] in numbers else 0, x['picture'][1]
    return [(clear, x) for _, clear, x in sorted(out, key=lambda x: x[1])]


def movers(b, ns, i, o, parts):
    """marks the batches of node i's mesh whose picture slides (modifier 68) or mirrors the room (66), or that alone take the colour of a curve player (69). A modifier says how many batches there are, and one bit for each; batches are counted
    as the chunk's head lists the two parts"""
    filed = [x for _, q in sorted(zip(S('<2I', b, o + 16), (0, 1))) for c, p in parts if c == bool(q) for x in p]
    for n in ns:
        if n['parent'] == i and n['kind'] in (66, 68, 69):
            a = n['mesh'] + 16
            count, bits = (S('<I', b, a)[0], a + 16) if n['kind'] == 66 else (S('<H', b, a)[0], a + 32)
            on = [b[bits + k // 8] >> k % 8 & 1 for k in range(count)]
            if n['kind'] == 69:                              # for all of them it is simply the object's colour
                for on_, x in zip(on, filed) if not all(on) else ():
                    x['own'] = x.get('own', False) or bool(on_)
                continue
            for on_, x in zip(on, filed):
                x.setdefault('moves', [0, 0])[n['kind'] == 66] = on_
    return filed


def tints(b, ns):
    """{node: [red, green, blue, opacity]}: the colour that the marked batches of a mesh have before any movement gives them another (modifier 69; Tint_SetData)"""
    return {n['parent']: [round(x, 4) for x in S('<4f', b, n['mesh'] + 24)] for n in ns if n['kind'] == 69}


def materials(b, o):
    """the number each material of a mesh has, in the order of their chain: a batch names its picture by it. The numbers can have gaps, and not every material is used"""
    out, m = [], o + S('<I', b, o + 0x18)[0]
    while m + 0x18 <= len(b) and len(out) < 256:
        step, number = S('<2I', b, m + 0x10)
        out.append(number >> 16)
        if not step:
            break
        m = o + step
    return out


def fog_on_unlit(on=False):
    """whether surfaces the light of the room does not count for get fog like all others: option --fog of export_room.py and export_person.py, or RADIATA_FOG_ON_UNLIT=1. Off unless it was asked for:
    the original does it, but it changes the look of 384 rooms. Kept in the environment, so that the processes that do the work know it too, and export_title.py"""
    if on:
        os.environ['RADIATA_FOG_ON_UNLIT'] = '1'
    return bool(os.environ.get('RADIATA_FOG_ON_UNLIT'))


def marks(b, o, clear, blend, layer=False, front=False, clear_air=False, own=False):
    """how the mesh at o is drawn, as an ending for its material's name: 4e is 0 if the light of the
    room does not count for it (fire, lamps, sky, stars). In the original the fog does all the same (Mesh_Draw and Scene_SetEachDrawn never ask for 4e), here only with fog_on_unlit(). What is behind a see-through one is mixed with it, or it is added (light) or subtracted (shadows):
    PS2 register ALPHA, in the head of a batch. 46 darkens what is behind by its alpha, 49 brightens it; 9 (one thing on the disc, room 188) is drawn as mixed.
    A layer lies on a solid mesh with the same corners (light on water, eyes on a face) and is drawn before all that is see-through. What is marked front is not seen from behind.
    clear_air: 4 in the node's own marks: no fog (sky, clouds, stars). own: takes a colour of its own from the running game (packet RDC1)"""
    return ('_clear' if clear else '') + {0x48: '_light', 0x42: '_dark', 0x49: '_lift'}.get(blend if clear else 0, '') + ('_layer' if layer else '') + ('_unlit' if not b[o + 0x4e] else '') + ('_nofog' if clear_air or not (b[o + 0x4e] or fog_on_unlit()) else '') + ('_front' if front else '') + ('_own' if own else '')


def by_picture(parts):
    """[(see_through, layer, (picture number, palette number), batches)]: what can be drawn in one go. Every batch says itself how it is mixed; those that are, in the solid part of a mesh, are layers on it"""
    out = []
    for clear, q in parts:
        for blend, k, front, own in sorted({(x['blend'], x['picture'], x['front'], x.get('own', False)) for x in q}):
            one = [x for x in q if (x['blend'], x['picture'], x['front'], x.get('own', False)) == (blend, k, front, own)]
            if blend == 0x46 and all('rgba' in x for x in one):           # only its alpha counts: the same as mixing with black
                one = [{**x, 'rgba': x['rgba'] * np.array([0, 0, 0, 1], 'u1')} for x in one]
            out.append((blend != 0, blend != 0 and not clear, k, one))
    return out


def skin(b, o):
    """IDOM block of a skin: (node number of every bone, matrices mesh -> bone, [per batch: bones and weights per corner])"""
    batches_, nb, at = S('<3I', b, o + 0x10)
    bones = S('<%dI' % nb, b, o + 0x20)
    m = np.tile(np.eye(4), (nb, 1, 1))
    m[:, :3] = np.array(S('<%df' % (12 * nb), b, o + 0x20 + 4 * nb)).reshape(nb, 4, 3).transpose(0, 2, 1)
    q, out = o + 0x10 + at, []
    for _ in range(batches_):
        size, corners = S('<HB', b, q)
        n, = S('<H', b, q + 4)
        t, f = S('<2I', b, q + 8)
        j, one = 0, []
        for more in b[q + 16:q + 16 + corners]:              # how many bones after the first
            ids = [(b[q + t + j] >> 2) - 4] + list(b[q + t + j + 1:q + t + j + 1 + more])
            one.append((ids, S('<%df' % (more + 1), b, q + f + 4 * j)))
            j += more + 1
        if j != n:
            raise ValueError('weights do not add up at %x' % q)
        out.append(one)
        q += size
    return bones, m, out


def face(b, o, batches_):
    """IDOM block of a changed face: (its number, per batch how far each corner moves at full strength); batches_ in the order of the file"""
    number, count, _, at = S('<4I', b, o + 0x10)              # at: where the shifts begin; one bit per batch stands before them
    if count != len(batches_):
        raise ValueError('face at %x is for %d batches, not %d' % (o, count, len(batches_)))
    q, out = o + 0x10 + at, []
    for k, x in enumerate(batches_):
        move = np.zeros((len(x['pos']), 3))
        if b[o + 0x30 + k // 8] >> k % 8 & 1:
            n, _, size = S('<3I', b, q)
            r = np.frombuffer(b, '<f4', n * 8, q + 16).reshape(n, 8)              # shift, 0, the same for the normal, number of the corner; for one percent
            move[np.frombuffer(b, '<u4', n * 8, q + 16).reshape(n, 8)[:, 7]] = r[:, :3] * 100
            q += size
        out.append(move)
    return number, out


def unswizzle8(raw, w, h):
    """8-bit picture that was uploaded as a 32-bit one of half the width and height"""
    y, x = np.mgrid[0:h, 0:w]
    block = (y & ~15) * w + (x & ~15) * 2
    swap = (y + 2 >> 2 & 1) * 4
    row = ((y & ~3) >> 1) + (y & 1) & 7
    return np.frombuffer(raw, 'u1')[block + row * w * 2 + (x + swap & 7) * 4 + (y >> 1 & 1) + (x >> 2 & 2)]


BLOCK32 = np.array([[0, 1, 4, 5, 16, 17, 20, 21], [2, 3, 6, 7, 18, 19, 22, 23], [8, 9, 12, 13, 24, 25, 28, 29], [10, 11, 14, 15, 26, 27, 30, 31]])
WORD32 = np.array([[0, 1, 4, 5, 8, 9, 12, 13], [2, 3, 6, 7, 10, 11, 14, 15]])
BLOCK4 = np.array([[0, 2, 8, 10], [1, 3, 9, 11], [4, 6, 12, 14], [5, 7, 13, 15], [16, 18, 24, 26], [17, 19, 25, 27], [20, 22, 28, 30], [21, 23, 29, 31]])


def nibble4():
    """place of a pixel inside a 32 x 16 block of a 4-bit picture"""
    a = np.array([0, 8, 32, 40, 64, 72, 96, 104])
    a = np.concatenate([a, a + 2, a + 4, a + 6])
    turned = np.concatenate([a[i:i + 8][[4, 5, 6, 7, 0, 1, 2, 3]] for i in range(0, 32, 8)])
    even = np.stack([a, a + 16, turned + 1, turned + 17])
    odd = np.stack([turned, turned + 16, a + 1, a + 17]) + 128
    return np.concatenate([even, odd, even + 256, odd + 256])


NIBBLE4 = nibble4()


def unswizzle4(raw, cw, ch):
    """4-bit picture (cw * 2 by ch * 4) that was uploaded as a 32-bit one of cw by ch"""
    y, x = np.mgrid[0:ch, 0:cw]
    word = (y // 32 * (cw // 64) + x // 64) * 2048 + BLOCK32[y % 32 // 8, x % 64 // 8] * 64 + WORD32[y % 2, x % 8] + y % 8 // 2 * 16
    mem = np.zeros(word.max() + 2048 & ~2047, '<u4')
    mem[word] = np.frombuffer(raw, '<u4').reshape(ch, cw)
    m = mem.view('u1')
    y, x = np.mgrid[0:ch * 4, 0:cw * 2]
    n = (y // 128 * (cw // 64) + x // 128) * 16384 + BLOCK4[y % 128 // 16, x % 128 // 32] * 512 + NIBBLE4[y % 16, x % 32]
    return m[n >> 1] >> (n & 1) * 4 & 15


def picture_offset(b, o, number=0):
    """the FIS block a batch of an FPS chunk draws with: behind its material, or that of an earlier mesh. Materials form a chain"""
    if number < 0:                                          # drawn without a picture
        return None
    m = o + S('<I', b, o + 0x18)[0]
    for _ in range(number):
        step, = S('<I', b, m + 0x10)
        if not step or o + step + 0x40 > len(b):
            raise ValueError('no picture %d at %x' % (number, o))
        m = o + step
    r, = S('<i', b, m + 0x38)
    f = m + (r or 0x40)
    return f if 0 <= f < len(b) and b[f:f + 3] == b'FIS' else None


def uploads(b, f):
    """[(format, width, height, bytes)] in the order the block sends them"""
    q, end, out, r = f + 0x10 + (S('<I', b, f + 0x24)[0] or 0x70), f + 0x10 + S('<I', b, f + 4)[0], [], {}      # the later pictures of a film have a shorter head
    while q + 16 <= end:
        a, g = S('<2Q', b, q)
        q += 16
        if a >> 60 == 1 and g == 0xe:
            for _ in range(a & 0x7fff):
                v, k = S('<2Q', b, q)
                r[k] = v
                q += 16
        elif a >> 58 & 3 == 2:
            n = (a & 0x7fff) * 16
            out.append((r[0x50] >> 56 & 63, r[0x52] & 0xfff, r[0x52] >> 32 & 0xfff, b[q:q + n]))
            q += n
    return out


def picture(b, f, palette=0):
    """RGBA of the FIS block at f in one of its palettes; None if its layout is not understood"""
    pal_at, pal_size = S('<2I', b, f + 0x1c)
    up = uploads(b, f)
    if len(up) == 1 and not pal_size and up[0][0] == 0:
        _, w, h, raw = up[0]
        img = np.frombuffer(raw, 'u1').reshape(h, w, 4).copy()
    elif len(up) == 2 and up[0][0] == 0:
        kind = S('<I', b, f + 0x10 + pal_at + 12)[0] & 63
        pal = np.frombuffer(up[0][3], 'u1').reshape(-1, 4)
        fmt, w, h, raw = up[1]
        if kind == 0x13:
            i = np.arange(256)
            pal = pal[palette * 256 if len(pal) > palette * 256 else 0:][i & 0xe7 | (i & 8) << 1 | (i & 16) >> 1]        # two effect files (2018, 2204) name a palette that is not there
            idx = np.frombuffer(raw, 'u1').reshape(h, w) if fmt == 0x13 else unswizzle8(raw, w * 2, h * 2)
        elif kind == 0x14:
            i = np.arange(16)
            pal = pal[palette // 2 * 32 + palette % 2 * 8:][i % 8 + i // 8 * 16]        # two palettes lie side by side
            two = np.frombuffer(raw, 'u1')
            idx = np.stack([two & 15, two >> 4], 1).reshape(h, w) if fmt == 0x14 else unswizzle4(raw, w, h)
        else:
            return None
        img = pal[idx].copy()
    else:
        return None
    img[..., 3] = np.minimum(img[..., 3].astype(int) * 255 // 128, 255)     # 128 = opaque on the PS2
    return img


def name(raw):
    """a name as the converter, Godot and the mods use it; the engine's mod loader makes the same (player_mods.cpp in radiata-recomp/engine)"""
    return re.sub(r'[.:@/"%]', '_', raw.encode('latin1').decode('cp932', 'replace')) or 'object'


HEAD = {4: 32, 6: 256, 7: 4, 8: 20, 9: 20, 10: 4, 11: 4}        # sizes of the pieces before the entries


class Ring:
    """finds nodes by name as the game does for a movement (Scene_FindNode 00239820): from the last hit on and round to the beginning. So two nodes of the same name each get their own tracks"""
    # names: of all nodes, in the order of the file
    def __init__(self, names):
        self.names, self.at = list(names), 0

    # number of the node with this name, None = there is none
    def find(self, name):
        many = len(self.names)
        for i in range(many):
            k = (self.at + i) % many
            if self.names[k] == name:
                self.at = k
                return k
        return None


def nodes(b, o):
    """list of dicts in file order; the head is read as the game does it (f_0023a480 in radiata-decomp)"""
    end, out, q, count = o + 0x10 + S('<I', b, o + 4)[0], [], o + 0x10, 0
    while q + 4 <= end:
        t, = S('<I', b, q)
        q += 4
        if t == 3:
            break
        if t == 2:
            count, = S('<I', b, q + 4)
            q += 8
        elif t == 5:
            q += 4 + 16 * S('<I', b, q)[0]
        elif t in HEAD:
            q += HEAD[t]
        else:
            return out
    while len(out) < count and q + 0x80 <= end:
        size, name = S('<2H', b, q)
        if size < 0x80:
            break
        rest = name + 16 if name else size                   # what hangs on the entry stands behind its name
        out.append(dict(at=q - o, name=b[q + name:q + name + 16].split(b'\0')[0].decode('latin1') if name else '', parent=S('<i', b, q + 4)[0], mesh=S('<I', b, q + 8)[0], kind=b[q + 15], of=S('<I', b, q + 0x18)[0],
                        rot=S('<4f', b, q + 0x24), pos=S('<3f', b, q + 0x34), scale=S('<3f', b, q + 0x44),
                        rot2=S('<4f', b, q + 0x54), pos2=S('<3f', b, q + 0x64), scale2=S('<3f', b, q + 0x74),
                        rest=S('<%dI' % (max(size - rest, 0) // 4), b, q + rest)))
        q += size
    for n in out:
        if n['kind'] in (1, 8) and 0 < n['of'] < len(out):               # a copy of another object: its own number for the mesh only says where the next one begins
            n['mesh'] = out[n['of']]['mesh']
        else:
            n['of'] = 0
    return out


def floor(b):
    """walkable floor (RLF2): (corners n x 3 x 3, flags, kind); low byte of kind = door number"""
    sections, _, points, _ = S('<HHII', b, 4)
    tri, flags, kind, o = [], [], [], 0x10
    for _ in range(sections):
        nt, ne = S('<HH', b, o + 4)
        c = np.array(S('<3f', b, o + 8))
        o += 0x30
        for i in range(nt):
            t = S('<6H', b, o + 12 * i)
            tri.append([np.array(S('<3f', b, points + 16 * j)) + c for j in t[:3]])
            flags.append(t[4])
            kind.append(t[5])
        o += nt * 12 + ne * 4
    return np.array(tri), flags, kind


def matrix(rot, pos, scale, turn=-1):
    """turn -1: the file stores the inverse rotation (checked against the floors, docs/formats.md)"""
    x, y, z, w = rot
    x, y, z = x * turn, y * turn, z * turn
    m = np.eye(4)
    m[:3, :3] = np.array([[1 - 2 * (y * y + z * z), 2 * (x * y - w * z), 2 * (x * z + w * y)],
                          [2 * (x * y + w * z), 1 - 2 * (x * x + z * z), 2 * (y * z - w * x)],
                          [2 * (x * z - w * y), 2 * (y * z + w * x), 1 - 2 * (x * x + y * y)]]) * np.array(scale)
    m[:3, 3] = pos
    return m


def world(ns, turn=-1):
    """matrix of every node; the second transform moves only the node's own mesh"""
    up = {c: i for i, n in enumerate(ns) for c in n['rest'] if c < len(ns)}
    mats = {}

    # the matrix of node i with those it hangs on, worked out once
    def of(i):
        if i not in mats:
            m = matrix(ns[i]['rot'], ns[i]['pos'], ns[i]['scale'], turn) if i else np.eye(4)      # Root: scale 0 = not set
            mats[i] = of(up[i]) @ m if i in up else m
        return mats[i]
    return [(of(i), of(i) @ matrix(n['rot2'], n['pos2'], n['scale2'], turn)) for i, n in enumerate(ns)]
