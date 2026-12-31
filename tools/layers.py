"""layers.py -- what the console draws over a mesh again: fur, shine, second pictures; and pictures that mirror what is around (vu1-meshes.md of radiata-decomp, section 8).

The files of a figure or room hold every corner once, as before. Beside them lies layers.json, only where there is such a thing: which corners it is for and the numbers of the disc.
godot/coats.gd makes the further corners from it when the figure is read.

  {mesh: {surface: [group, ..]}}       mesh = name of the node in the gltf, surface = number of the primitive. What is in no group is drawn as ever
  group: parts    [[first corner, corners, first triangle, triangles], ..], one for each batch, in the order of the file
         ball     1 = the picture mirrors what is around, the look counts for the whole object (code 14), 2 = for each corner (1a); 0 is left out
         lit      0 = the light of the room does not count for it, though it does for the rest of the mesh (kind of light 0 of the material)
         held     1 = the picture ends at its border and is not repeated (mark 200 of the node)
         glass    [share of the normal in metres, width, height]: it shows the picture behind it, moved along the normals and drawn together to that size (code 28)
         edge     [opacity where the surface faces the eye, what is added at its edge], 1 = 128 (code 2c)
         fur      {thick: metres between two steps, drawn: [steps that are seen], grow: change of red, green, blue (1 = 255) and opacity (1 = 128) with each step, shake: how far the picture jumps, in pictures} (codes c, e)
         second   {material, ball, uv: [across, down, ..] of its own, dim: its colours times this, as one of the two has no picture}: another picture on the same corners (codes 10, 12, 16, 1c)"""
import struct
import numpy as np
import roomfile as R

FUR, SHAKING = 0xc, 0xe                                 # shells; the same with a picture that jumps
SECOND, SECOND_OWN = 0x10, 0x12                         # second picture where the first is; with places of its own
BALL, BALL_AFTER, EACH, EACH_AFTER = 0x14, 0x16, 0x1a, 0x1c       # the picture mirrors: first or second one, look of the object or of the corner
EDGE, GLASS = 0x2c, 0x28                                # opacity by the edge; the picture behind it


def drawn(count, shaking):
    """the steps of fur that are seen. Code c makes a step and runs on into code e, which makes another and has it drawn; so only every second is seen, and the last. Code e alone has each drawn (vector program 0, 28e to 2e0)"""
    return list(range(1, count + 1)) if shaking else [min(k, count) for k in range(2, count + 2, 2)]


def of_batch(x, material, over, held):
    """what is done again with the corners of batch x, without its parts; {} = nothing. material(second): name of the material of its second picture. over: the opacity of the corners is written as a share of 255 / 128,
    held: the picture of the whole mesh is not repeated"""
    codes, rows, out = x.get('codes', ()), x.get('rows', {}), {}
    if x.get('alone'):
        out['lit'] = 0
    if held:
        out['held'] = 1
    for code in codes:
        raw = rows.get(code, b'')
        if code in (BALL, EACH):
            out['ball'] = 1 if code == BALL else 2
        elif code == EDGE and len(raw) >= 16:
            v = struct.unpack_from('<4f', raw)
            out['edge'] = [round(v[k] / (255 if over else 128), 5) for k in (0, 3)]
        elif code == GLASS and len(raw) >= 32:
            v = struct.unpack_from('<8f', raw)
            out['glass'] = [round(v[2] * .01, 5), round(v[4], 5), round(v[5], 5)]
        elif code in (FUR, SHAKING) and len(raw) >= 32:
            step, count, shake = struct.unpack_from('<fif', raw)
            grow = np.frombuffer(raw, '<f4', 4, 16) / [255, 255, 255, 128]
            if 0 < count < 64:
                out['fur'] = dict(thick=round(step * .01, 6), drawn=drawn(count, code == SHAKING), grow=grow.round(6).tolist(), **(dict(shake=round(shake, 5)) if shake else {}))
        elif code in (SECOND, SECOND_OWN, BALL_AFTER, EACH_AFTER) and x['second']:
            two = dict(material=material(x))
            if (x['second'][1] < 0) != x['bare']:
                two['dim'] = 128 / 255 if x['second'][1] < 0 else 255 / 128
            if code in (BALL_AFTER, EACH_AFTER):
                two['ball'] = 1 if code == BALL_AFTER else 2
            elif code == SECOND_OWN and len(raw) == 4 * len(x['pos']):
                two['uv'] = (np.frombuffer(raw, '<i2') / 4096).round(4).tolist()
            out['second'] = two
    return out


def of_surface(q, turn, triangles, material, over=False, held=False):
    """the groups of one primitive. q: its batches as they were written, turn: as for triangles()"""
    if not held and not any(x.get('alone') or set(x.get('codes', ())) & {FUR, SHAKING, SECOND, SECOND_OWN, BALL, BALL_AFTER, EACH, EACH_AFTER, EDGE, GLASS} for x in q):
        return []
    groups, corner, face = {}, 0, 0
    for x in q:
        n, m = len(x['pos']), len(triangles(x, turn))
        g = of_batch(x, material, over, held)
        if g:
            uv = g.get('second', {}).pop('uv', None)
            one = groups.setdefault(repr(g) + str(uv is None), dict(g, parts=[]))
            last = one['parts'][-1] if one['parts'] else None
            if last and 'fur' not in g and last[0] + last[1] == corner and last[2] + last[3] == face:      # fur is drawn batch by batch, the others can go together
                last[1] += n
                last[3] += m
            else:
                one['parts'].append([corner, n, face, m])
            if uv:
                one['second'].setdefault('uv', []).extend(uv)
        corner, face = corner + n, face + m
    return list(groups.values())
