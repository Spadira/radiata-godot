"""smooth_figure.py -- rounds a figure of the game by program, as a mod. No window:

    blender -b --python tools/blender_mod.py -- persons/1083_1 off-jack-smooth do=tools/smooth_figure.py

Every triangle becomes N x N small ones on a curved surface (PN triangles). The old corners stay where they are and the curve follows the game's own normals:
what was drawn as round becomes round, a hard edge stays hard. Bones, faces, colours and places in the pictures are carried along.
HEAD=n and BODY=n choose N (2). PICTURES=FOLDER takes sharper pictures with the names of data/textures from there.

Measured with one figure in Jack's room, graphics card, 3 x resolution: N = 2 (4 x the triangles) keeps 60 pictures a second, head 3 and body 2 is at the limit,
N = 4 falls to about 40. The real game's vector unit is imitated by the processor, so triangles are dear there; Godot does not mind.

What went wrong on the way, and what now guards against it:
  a corner in the middle of another triangle's edge     such edges stay straight, or a hole opens
  locks of hair are front and back 0.5 mm apart          neither may move through what lies close to it, also of another mesh (part of the hair belongs to the body)
  lips touch in one expression and part in another       places that count as one are found anew for each expression
"""
import bpy, collections, math, os
import numpy as np


# the same directions with length 1
def unit(v): return v / np.maximum(np.linalg.norm(v, axis=-1, keepdims=True), 1e-12)


def shape(o):
    """the triangles of an object as it stands there and its corner normals, both in the room"""
    dg = bpy.context.evaluated_depsgraph_get(); m = o.evaluated_get(dg).data; M = np.array(o.matrix_world); T = len(m.polygons)
    v = np.empty(len(m.vertices) * 3, 'f4'); m.vertices.foreach_get('co', v); v = v.reshape(-1, 3) @ M[:3, :3].T + M[:3, 3]
    i = np.empty(T * 3, 'i4'); m.loops.foreach_get('vertex_index', i); n = np.empty(T * 9, 'f4'); m.corner_normals.foreach_get('vector', n)
    return v[i].reshape(T, 3, 3).astype('f8'), unit(n.reshape(T, 3, 3) @ np.linalg.inv(M[:3, :3])).astype('f8')


def smooth_all(objects, grade=lambda o: 2, **how):
    """all meshes of a figure: where two of them meet (hair of the head and of the body) they are rounded as one"""
    was = {o.name: shape(o) for o in objects}
    for o in objects:
        rest = [was[x.name] for x in objects if x is not o]
        smooth(o, other=(np.concatenate([x[0] for x in rest]), np.concatenate([x[1] for x in rest])) if rest else None, N=grade(o), **how)


# Rounds one object of the open model: every triangle becomes N x N (N = 4: sixteen), curved by `bend` (0 flat, 1 all the way).
# Weights, picture places, colours and the shapes of the face are carried over to the new points.
def smooth(o, other=None, N=4, bend=1.0, merge=25, rim=1.0, tight=.004):
    m = o.data; T = len(m.polygons); assert all(len(p.vertices) == 3 for p in m.polygons)
    vi = np.empty(T * 3, 'i4'); m.loops.foreach_get('vertex_index', vi); vi = vi.reshape(T, 3)
    keys = [k.name for k in m.shape_keys.key_blocks] if m.shape_keys else [None]; co = []
    for k in keys:
        a = np.empty(len(m.vertices) * 3, 'f4'); (m.shape_keys.key_blocks[k].data if k else m.vertices).foreach_get('co', a); co.append(a.reshape(-1, 3).astype('f8'))
    nl = np.empty(T * 9, 'f4'); m.corner_normals.foreach_get('vector', nl); nl = nl.reshape(T, 3, 3).astype('f8')
    uv = np.empty(T * 6, 'f4'); m.uv_layers[0].uv.foreach_get('vector', uv); uv = uv.reshape(T, 3, 2)
    ca = m.color_attributes[0]; c = np.empty(len(ca.data) * 4, 'f4'); ca.data.foreach_get('color', c); c = c.reshape(-1, 4); col = c[vi] if ca.domain == 'POINT' else c.reshape(T, 3, 4)
    W = np.zeros((len(m.vertices), max(1, len(o.vertex_groups))), 'f4')
    for v in m.vertices:
        for g in v.groups: W[v.index, g.group] = g.weight
    mat = np.array([p.material_index for p in m.polygons]); flat = np.array([not p.use_smooth for p in m.polygons])
    # places: corners that lie on the same spot
    ids = {}; pl = np.array([ids.setdefault(tuple(np.round(p, 5)), len(ids)) for p in co[0]]); P = pl[vi]
    # the neighbours' triangles in this object's own space
    M = np.array(o.matrix_world); I = np.linalg.inv(M); oX = np.zeros((0, 3, 3)); oN = oX
    if other: oX = other[0] @ I[:3, :3].T + I[:3, 3]; oN = unit(other[1] @ M[:3, :3])
    near = {}
    for p, i in zip(co[0], pl): near.setdefault(tuple(np.round(p, 4)), i)
    oP = np.array([[near.get(tuple(np.round(p, 4)), -1) for p in t] for t in oX], 'i4').reshape(-1, 3)
    # one normal for corners on the same spot that nearly agree
    G = collections.defaultdict(list)
    for t in range(T):
        for k in range(3): G[P[t, k]].append((t, k))
    oG = collections.defaultdict(list)
    for t, k in zip(*np.nonzero(oP >= 0)): oG[oP[t, k]].append(oN[t, k])
    n0 = nl.copy(); lim = math.cos(math.radians(merge))
    for g_, L in G.items():
        for t, k in L: nl[t, k] = sum(y for y in [n0[a, b] for a, b in L] + oG[g_] if y @ n0[t, k] > lim)
    nl = unit(nl)
    oM = oN.copy()
    for t, k in zip(*np.nonzero(oP >= 0)): oM[t, k] = unit(sum(y for y in [n0[a, b] for a, b in G[oP[t, k]]] + oG[oP[t, k]] if y @ oN[t, k] > lim))
    # adds to E, edge -> normals on each side, what the neighbour object has at the same edges; table: its corners -> ours
    def beside(E, table):                                          # the neighbours' sides of shared edges
        for t in range(len(oP)):
            for k in range(3):
                a, b = oP[t, k], oP[t, (k + 1) % 3]
                if a < 0 or b < 0: continue
                a, b = table.get(a, -1), table.get(b, -1); e = (a, b) if a < b else (b, a)
                if e in E: E[e].append((oM[t, k], oM[t, (k + 1) % 3]) if a < b else (oM[t, (k + 1) % 3], oM[t, k]))
        for e in E: E[e].sort(key=lambda y: tuple(np.round(np.concatenate(y), 3)))      # the same order for both of them
    # edges and the normals on each side
    E = collections.defaultdict(list)
    for t in range(T):
        for k in range(3):
            a, b = P[t, k], P[t, (k + 1) % 3]
            if a < b: E[a, b].append((nl[t, k], nl[t, (k + 1) % 3]))
            else: E[b, a].append((nl[t, (k + 1) % 3], nl[t, k]))
    beside(E, {i: i for i in range(len(ids))})
    # direction of each triangle, as long as twice its area
    def geo(x):                                                    # normal of each triangle
        return np.cross(x[:, 1] - x[:, 0], x[:, 2] - x[:, 0])
    base = co[0][vi]; g0 = geo(base); outs = []
    bary = [(i, j, N - i - j) for i in range(N, -1, -1) for j in range(N - i, -1, -1)]; B = np.array(bary, 'f8') / N; at = {b: i for i, b in enumerate(bary)}
    small = []
    for i in range(N):
        for j in range(N - i):
            k = N - 1 - i - j; small.append((at[i + 1, j, k], at[i, j + 1, k], at[i, j, k + 1]))
            if k >= 1: small.append((at[i + 1, j + 1, k - 1], at[i, j + 1, k], at[i + 1, j, k]))
    small = np.array(small)
    for ki, x in enumerate(co):
        X = x[vi]; nk = nl
        if ki:                                                     # an expression: turn the normals as its surface turns
            s0 = np.zeros((len(ids), 3)); s1 = s0.copy()
            for k in range(3): np.add.at(s0, P[:, k], g0); np.add.at(s1, P[:, k], geo(X))
            nk = unit(nl + (unit(s1) - unit(s0))[P])
        EK = E; Q = P
        if ki:
            here = {}; Q = np.array([here.setdefault(tuple(np.round(p, 5)), len(here)) for p in x])[vi]
            EK = collections.defaultdict(list)
            for t in range(T):
                for k in range(3):
                    a, b = Q[t, k], Q[t, (k + 1) % 3]
                    EK[(a, b) if a < b else (b, a)].append((nk[t, k], nk[t, (k + 1) % 3]) if a < b else (nk[t, (k + 1) % 3], nk[t, k]))
        if ki: beside(EK, {P[t, k]: Q[t, k] for t in range(T) for k in range(3)})
        # the point a third of the way from corner p to q through which the curve is drawn; ns = the normals at p, the triangle's own first
        def ctrl(p, q, ns, bend=bend):
            d = q - p; n = ns[0]; o2 = next((y for y in ns[1:] if abs(y @ n) < lim), None)
            if o2 is None: v = d - (d @ n) * n
            else:                                                  # a hard edge: the curve runs along it
                t = np.cross(n, o2); t /= max(np.linalg.norm(t), 1e-9); v = t * (d @ t)
                if np.linalg.norm(v) < .5 * np.linalg.norm(d): v = d
            w = v - d; l = np.linalg.norm(d)
            if o2 is not None and n @ o2 < -.2 and np.linalg.norm(n + o2) > .05:      # the edge of a thin lock: it may bend out of its surface, not sideways, where the next lock begins
                side = unit(n + o2); w = w - (w @ side) * side
            s = np.linalg.norm(w)
            if s > .45 * l: w *= .45 * l / s
            return p + (d + bend * w) / 3
        C = {}
        pos = {}
        for t in range(T):
            for k in range(3): pos[Q[t, k]] = X[t, k]
        # a corner in the middle of another triangle's edge: both that edge and its two halves stay straight, or a hole opens
        who = np.array(sorted(pos)); where = np.array([pos[i] for i in who]); more = oX.reshape(-1, 3); who = np.concatenate([who, np.full(len(more), -1)]); where = np.concatenate([where, more]); size = np.ptp(where, axis=0).max(); stay = set()
        for a, b in EK:
            d = pos[b] - pos[a]; l = np.linalg.norm(d)
            if l < 1e-6: continue
            f = (where - pos[a]) @ d / l / l; off = np.linalg.norm(where - pos[a] - f[:, None] * d, axis=1); on = (f > .02) & (f < .98) & (off < min(tight * size, .06 * l))
            if on.any():
                stay.add((a, b)); line = [a, *[i for i in who[on][np.argsort(f[on])] if i >= 0], b]
                for i, j in zip(line, line[1:]): stay.add((min(i, j), max(i, j)))
        for (a, b), L in EK.items():
            if (a, b) in stay: C[a, b] = pos[a] + (pos[b] - pos[a]) / 3; C[b, a] = pos[b] + (pos[a] - pos[b]) / 3
        for (a, b), L in EK.items():
            if (a, b) in stay: continue
            C[a, b] = ctrl(pos[a], pos[b], [y[0] for y in L], rim if len(L) == 1 else bend); C[b, a] = ctrl(pos[b], pos[a], [y[1] for y in L], rim if len(L) == 1 else bend)
        # no small triangle may fold over: where one does, the edges around it are made straighter, step by step
        gx = unit(geo(X))
        for turn in range(12):
            b300, b030, b003 = X[:, 0], X[:, 1], X[:, 2]; g = lambda i, j: np.array([C.get((Q[t, i], Q[t, j]), X[t, i]) for t in range(T)])
            b210, b120, b021, b012, b102, b201 = g(0, 1), g(1, 0), g(1, 2), g(2, 1), g(2, 0), g(0, 2)
            ee = (b210 + b120 + b021 + b012 + b102 + b201) / 6; b111 = ee + (ee - (b300 + b030 + b003) / 3) / 2
            u, v, w = B[:, 0:1], B[:, 1:2], B[:, 2:3]
            q = lambda a: a[:, None, :]
            Y = q(b300) * u**3 + q(b030) * v**3 + q(b003) * w**3 + 3 * (q(b210) * u*u*v + q(b120) * u*v*v + q(b201) * u*u*w + q(b021) * v*v*w + q(b102) * u*w*w + q(b012) * v*w*w) + 6 * q(b111) * u*v*w
            q4 = Y[:, small]; fold = np.einsum('tsc,tc->ts', unit(np.cross(q4[:, :, 1] - q4[:, :, 0], q4[:, :, 2] - q4[:, :, 0])), gx); bad = np.nonzero(fold.min(1) < .35)[0]
            if not len(bad): break
            for e in {(min(Q[t, k], Q[t, (k + 1) % 3]), max(Q[t, k], Q[t, (k + 1) % 3])) for t in bad for k in range(3)}:
                for a, b in (e, e[::-1]):
                    if (a, b) in C: line = pos[a] + (pos[b] - pos[a]) / 3; C[a, b] = line + (C[a, b] - line) * (.6 if turn < 10 else 0)
        # what lies close under another layer (scalp under locks, mouth under lips) must not swell through it, and a lock must not sink into what is under it
        from mathutils.bvhtree import BVHTree
        from mathutils import Vector
        flatp = np.einsum('bk,tkc->tbc', B, X).reshape(-1, 3); bump = Y.reshape(-1, 3) - flatp; bn = unit(np.einsum('bk,tkc->tbc', B, nk)).reshape(-1, 3)
        size = np.ptp(co[0], axis=0).max(); XX = np.concatenate([X, oX]); tn = unit(geo(XX)); tree = BVHTree.FromPolygons(XX.reshape(-1, 3).tolist(), np.arange(len(XX) * 3).reshape(-1, 3).tolist()); part = np.ones(len(bump)); own = np.repeat(np.arange(T), len(B))
        for i in np.nonzero(np.linalg.norm(bump, axis=1) > size * 2e-4)[0]:
            n = Vector(bn[i]) * (1 if bump[i] @ bn[i] > 0 else -1); at_ = Vector(flatp[i]) + n * size * 1e-5; far = size * .12
            for _ in range(4):
                hit, _n, f, d = tree.ray_cast(at_, n, far)
                if f is None: break
                if f != own[i]:
                    h = (hit - Vector(flatp[i])).length; up_ = abs(bump[i] @ bn[i])
                    if up_ > .25 * h: part[i] = .25 * h / up_
                    break
                at_ = hit + n * size * 1e-5
        _, same = np.unique(np.round(flatp, 5), axis=0, return_inverse=True); same = same.reshape(-1); least = np.ones(same.max() + 1); np.minimum.at(least, same, part)
        Y = (flatp + bump * least[same][:, None]).reshape(Y.shape)
        outs.append(Y)
        if not ki:
            NN = unit(q(nk[:, 0]) * u + q(nk[:, 1]) * v + q(nk[:, 2]) * w)
    UV = np.einsum('bk,tkc->tbc', B, uv); CO = np.einsum('bk,tkc->tbc', B, col); WW = np.einsum('bk,tkc->tbc', B, W[vi])
    # what stands on the ground stays on it
    Z = np.array(o.matrix_world)[2, :3]; low = (co[0] @ Z).min()
    for y in outs:
        h = (y @ Z) - low; y -= np.minimum(h, 0)[..., None] * Z / (Z @ Z)
    # one point for equal corners
    M = len(B); flatk = np.concatenate([np.round(outs[0], 5), np.round(NN, 3), np.round(UV, 5), np.repeat(mat[:, None, None], M, 1)], 2).reshape(T * M, -1)
    _, first, back = np.unique(flatk, axis=0, return_index=True, return_inverse=True); back = back.reshape(-1)
    F = back[(np.arange(T)[:, None, None] * M + small[None]).reshape(-1, 3)]; keep = np.array([len(set(f)) == 3 for f in F]); pick = np.repeat(np.arange(T), len(small))[keep]; F = F[keep]
    new = bpy.data.meshes.new(m.name + '_round'); V = [y.reshape(-1, 3)[first] for y in outs]
    new.from_pydata(V[0].tolist(), [], F.tolist())
    for s in m.materials: new.materials.append(s)
    new.polygons.foreach_set('material_index', mat[pick].astype('i4')); new.polygons.foreach_set('use_smooth', ~flat[pick])
    li = F.reshape(-1); u_ = new.uv_layers.new(name=m.uv_layers[0].name); u_.uv.foreach_set('vector', UV.reshape(-1, 2)[first][li].astype('f4').ravel())
    a_ = new.color_attributes.new(ca.name, ca.data_type, 'POINT'); a_.data.foreach_set('color', CO.reshape(-1, 4)[first].astype('f4').ravel()); new.color_attributes.active_color = a_
    nn = unit(NN.reshape(-1, 3)[first]); new.normals_split_custom_set_from_vertices(nn.tolist())
    old = o.data; groups = [g.name for g in o.vertex_groups]
    if m.shape_keys: o.shape_key_clear()
    o.data = new
    if groups:
        w_ = WW.reshape(-1, WW.shape[2])[first]
        for gi, name in enumerate(groups):
            vg = o.vertex_groups.get(name) or o.vertex_groups.new(name=name)
            for i in np.nonzero(w_[:, gi] > .002)[0]: vg.add([int(i)], float(w_[i, gi]), 'REPLACE')
    if keys[0]:
        for k, y in zip(keys, V):
            b = o.shape_key_add(name=k, from_mix=False); b.value = 0; b.data.foreach_set('co', y.astype('f4').ravel())
    print('ROUND', o.name, T, '->', len(F), 'points', len(first))


if __name__ != 'smooth_figure':                      # run by blender_mod.py, not imported
    smooth_all([o for o in bpy.context.scene.objects if o.type == 'MESH'], lambda o: int(os.environ.get('HEAD' if o.data.shape_keys else 'BODY', 2)))
    for m in bpy.data.materials if os.environ.get('PICTURES') else ():
        for n in m.node_tree.nodes if m.node_tree else ():
            if n.type == 'TEX_IMAGE' and n.image:
                f = os.path.join(os.environ['PICTURES'], os.path.basename(n.image.filepath))
                if os.path.exists(f):
                    n.image = bpy.data.images.load(f)
