"""Change a figure or a room in Blender and save it as a mod (docs/modding.md).

  blender --python tools/blender_mod.py -- persons/1083 my-mod
  blender --python tools/blender_mod.py -- rooms/a3 my-mod

Opens the model and adds a page "Radiata" to the side bar (N) with one button. The button writes mods/my-mod/persons/1083.glb with what was changed or
added, and the names of what was deleted. Everything else keeps coming from the disc, so a mod holds as little of the game as possible.

For tests:  blender -b --python tools/blender_mod.py -- persons/1083 my-mod do=FILE.py    runs FILE.py on the opened model, then saves
mods=FOLDER    another folder than mods/"""
import base64, subprocess
import hashlib
import json
import os
import re
import sys
import tempfile

import bpy
import numpy as np

HERE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ODD = {'persons/1413', 'persons/1241_1'}         # their bones stretch in a way Blender does not keep
was = {}                                        # object -> how it looked when it was opened
pictures = {}                                   # material -> file of its picture


# one field of all items (corners, faces ..) as bytes, to compare them
def values(items, field, width, kind='f4'):
    a = np.empty(len(items) * width, kind)
    items.foreach_get(field, a)
    return a.tobytes()


def looks(o):
    """changes when anything about the object does that a mod can carry"""
    m, h = o.data, hashlib.sha1()
    h.update(values(m.vertices, 'co', 3) + values(m.loops, 'vertex_index', 1, 'i4') + values(m.polygons, 'loop_total', 1, 'i4') + values(m.polygons, 'material_index', 1, 'i4'))
    h.update(values(m.corner_normals, 'vector', 3))
    for u in m.uv_layers:
        h.update(values(u.uv, 'vector', 2))
    for c in m.color_attributes:
        h.update(values(c.data, 'color', 4))
    for k in m.shape_keys.key_blocks if m.shape_keys else []:
        h.update(k.name.encode() + values(k.data, 'co', 3))
    names = [g.name for g in o.vertex_groups]
    h.update(repr([[(names[g.group], round(g.weight, 5)) for g in v.groups] for v in m.vertices]).encode())
    h.update(repr([(s.material and s.material.name, picture(s.material)) for s in o.material_slots]).encode())
    h.update(repr([(x.type, x.name) for x in o.modifiers]).encode())
    h.update(repr((o.parent and o.parent.name, o.parent_bone, [round(x, 5) for r in o.matrix_local for x in r])).encode())
    return h.hexdigest()


# the file a material shows, 'changed ..' if it was painted on since, '' = none
def picture(m):
    node = m and m.node_tree and next((n for n in m.node_tree.nodes if n.type == 'TEX_IMAGE' and n.image), None)
    if not node:
        return ''
    i = node.image
    return 'changed %s' % i.name if i.is_dirty or i.packed_file else os.path.normcase(os.path.abspath(bpy.path.abspath(i.filepath)))


# every mesh of the scene
def meshes():
    return [o for o in bpy.context.scene.objects if o.type == 'MESH']


# the matrix of a node of a gltf file, without its size
def local(n):
    x, y, z, w = n.get('rotation', (0, 0, 0, 1))
    m = np.eye(4)
    m[:3, :3] = np.array([[1 - 2 * (y * y + z * z), 2 * (x * y - z * w), 2 * (x * z + y * w)], [2 * (x * y + z * w), 1 - 2 * (x * x + z * z), 2 * (y * z - x * w)],
                          [2 * (x * z - y * w), 2 * (y * z + x * w), 1 - 2 * (x * x + y * y)]])
    m[:3, 3] = n.get('translation', (0, 0, 0))
    return m


def rest(g, folder):
    """Prepares a figure for Blender, which knows one rest pose per bone and guesses where the file is silent; a guess would bend the mesh.
    So the bodies that only throw a shadow are left out (they rest differently), and every bone between the used ones gets a rest pose too."""
    for n in g['nodes']:
        if n['name'].upper().startswith('SHADOW') and 'mesh' in n:
            del n['mesh']
            n.pop('skin', None)
    used = sorted({n['skin'] for n in g['nodes'] if 'skin' in n})
    for n in g['nodes']:
        if 'skin' in n:
            n['skin'] = used.index(n['skin'])
    g['skins'] = [g['skins'][k] for k in used]
    if not used:
        del g['skins']
        return
    up = {c: i for i, n in enumerate(g['nodes']) for c in n.get('children', [])}
    data = open(os.path.join(folder, g['buffers'][0]['uri']), 'rb').read()
    known = {}                                  # bone -> where it rests
    for s in g['skins']:
        a = g['accessors'][s['inverseBindMatrices']]
        v = g['bufferViews'][a['bufferView']]
        m = np.frombuffer(data, '<f4', 16 * a['count'], v.get('byteOffset', 0) + a.get('byteOffset', 0)).reshape(-1, 4, 4).transpose(0, 2, 1).astype('f8')
        mine = {j: np.linalg.pinv(x) for j, x in zip(s['joints'], m)}
        both = [j for j in mine if j in known]
        fit = known[both[0]] @ np.linalg.pinv(mine[both[0]]) if both else np.eye(4)
        known.update({j: fit @ x for j, x in mine.items() if j not in known})
    lines = []
    for j in known:                             # from every bone up to the top
        line = [j]
        while line[-1] in up:
            line.append(up[line[-1]])
        lines.append(line[::-1])
    shared = 0                                  # the lowest one all hang on
    while all(len(l) > shared + 1 for l in lines) and len({l[shared + 1] for l in lines}) == 1:
        shared += 1
    for l in lines:
        for k, j in enumerate(l):
            if k >= shared and j not in known:
                known[j] = known[l[k - 1]] @ local(g['nodes'][j]) if k > shared else np.eye(4)
    every = sorted(known)
    binds = np.stack([np.linalg.pinv(known[j]).T for j in every]).astype('<f4')
    new = binds.tobytes()
    g['buffers'].append(dict(uri='data:application/octet-stream;base64,' + base64.b64encode(new).decode(), byteLength=len(new)))
    g['bufferViews'].append(dict(buffer=len(g['buffers']) - 1, byteLength=len(new)))
    g['accessors'].append(dict(bufferView=len(g['bufferViews']) - 1, componentType=5126, count=len(every), type='MAT4'))
    g['skins'].append(dict(joints=every, inverseBindMatrices=len(g['accessors']) - 1))      # read last, so it counts


# opens a figure or room, what = 'persons/1083' or 'rooms/a3', and notes how everything looks now
def start(what):
    file = '%s/data/%s/%s.gltf' % (HERE, what, 'person' if what.startswith('persons/') else 'room')
    if not os.path.exists(file):
        raise FileNotFoundError('There is no %s. Is the number right, and is the disc converted (SETUP.cmd)?' % file)
    g = json.load(open(file, encoding='utf8'))
    if what.startswith('persons/'):
        rest(g, os.path.dirname(file))
    for x in g['buffers'] + g.get('images', []):
        if not x['uri'].startswith('data:'):
            x['uri'] = os.path.normpath(os.path.join(os.path.dirname(file), x['uri'])).replace('\\', '/')
    file = os.path.join(tempfile.mkdtemp(prefix='radiata-'), os.path.basename(file))
    json.dump(g, open(file, 'w', encoding='utf8'), ensure_ascii=False)
    bpy.ops.import_scene.gltf(filepath=file, merge_vertices=False, import_pack_images=False, bone_heuristic='BLENDER', guess_original_bind_pose=True)
    for o in [o for o in meshes() if not o.users_collection or any(c.name.startswith('glTF_not_exported') for c in o.users_collection)]:
        bpy.data.objects.remove(o)              # the shape the importer draws bones with
    for o in [o for o in bpy.context.scene.objects if o.type == 'EMPTY']:
        if o.name.upper().startswith('SHADOW') and not o.children:
            bpy.data.objects.remove(o)
        else:
            o.empty_display_size = .02
    bpy.context.view_layer.update()
    was.update({o.name: looks(o) for o in meshes()})
    pictures.update({m.name: picture(m) for m in bpy.data.materials})


def for_game(file):
    """the same for the real game's picture; takes a second, and Godot does not need it"""
    global told
    try:
        r = subprocess.run(['python', os.path.join(os.path.dirname(os.path.abspath(__file__)), 'engine_convert.py'), file], capture_output=True, text=True, encoding='utf8', timeout=120,
                           env={k: v for k, v in dict(os.environ, PYTHONUTF8='1').items() if k not in ('PYTHONHOME', 'PYTHONPATH')}, creationflags=getattr(subprocess, 'CREATE_NO_WINDOW', 0))
        told = (r.stdout + r.stderr).strip().splitlines()[1 if not r.returncode else 0:]
    except (OSError, subprocess.SubprocessError) as e:
        told = ['The real game does not have it yet: %s' % e]


told = []                                                      # what the real game cannot show of it


def save(what, mod):
    """-> file, changed or new objects, deleted ones"""
    bpy.context.view_layer.update()
    now = {o.name: o for o in meshes()}
    take = [o for n, o in now.items() if was.get(n) != looks(o)]
    gone = sorted(set(was) - set(now))
    file = '%s/%s/%s.glb' % (MODS, mod, what)
    if not take and not gone:
        return file, [], []
    os.makedirs(os.path.dirname(file), exist_ok=True)
    carry = set(take)
    for o in take:                              # what it hangs on tells where it belongs
        while o.parent:
            o = o.parent
            carry.add(o)
        carry.update(m.object for x in carry.copy() for m in getattr(x, 'modifiers', []) if m.type == 'ARMATURE' and m.object)
    hung = [o for o in carry if o.type == 'MESH' and o not in take]
    bpy.ops.object.select_all(action='DESELECT')
    for o in carry:
        o.hide_set(False)
        o.select_set(True)
    scene, cut, named = bpy.context.scene, [], []
    scene['radiata_hide'] = gone
    scene['radiata_only'] = [o.name for o in take]
    for m in {s.material for o in take for s in o.material_slots if s.material}:
        name = re.sub(r'\.\d+$', '', m.name)  # a copy of one that is there
        if name in pictures:
            if picture(m) == pictures[name]:  # the disc has it: only its name goes into the mod
                for l in [l for l in m.node_tree.links if l.from_node.type == 'TEX_IMAGE']:
                    cut.append((m.node_tree, l.from_socket, l.to_socket))
                    m.node_tree.links.remove(l)
            else:
                named.append((m, m.name))
                m.name = 'new-' + name          # keeps how the game draws it
    half = file[:-4] + '.part.glb'                # Godot looks for changes all the time and must not see half a file
    try:
        bpy.ops.export_scene.gltf(filepath=half, export_format='GLB', use_selection=True, export_extras=True, export_animations=False, export_vertex_color='ACTIVE',
                                  export_all_vertex_colors=False, export_yup=True, export_morph_normal=False, export_apply=False, export_rest_position_armature=True)
    finally:
        for tree, a, b in cut:
            tree.links.new(a, b)
        for m, n in named:
            m.name = n
    os.replace(half, file)
    for_game(file)
    return file, sorted(o.name for o in take), gone


# the button: writes what was changed into the mod
class RADIATA_OT_save(bpy.types.Operator):
    bl_idname, bl_label = 'radiata.save', 'Save to the mod'

    # saves; what is chosen and the mode stay as they were
    def execute(self, context):
        active, chosen = context.view_layer.objects.active, list(context.selected_objects)
        mode = active.mode if active else 'OBJECT'
        if mode != 'OBJECT':
            bpy.ops.object.mode_set(mode='OBJECT')
        try:
            file, new, gone = save(WHAT, MOD)
        finally:                                # as it was before
            for o in context.view_layer.objects:
                o.select_set(o in chosen)
            context.view_layer.objects.active = active
            if mode != 'OBJECT':
                bpy.ops.object.mode_set(mode=mode)
        print('MOD', file, new, gone, sep=' | ')
        self.report({'INFO'}, 'Nothing is changed' if not new and not gone else '%d changed or new, %d deleted: %s' % (len(new), len(gone), file))
        for x in told[:6]:
            self.report({'WARNING'}, 'Real game: ' + x.strip())
        return {'FINISHED'}


# the page at the side of the 3D view
class RADIATA_PT_page(bpy.types.Panel):
    bl_label, bl_space_type, bl_region_type, bl_category = 'Radiata', 'VIEW_3D', 'UI', 'Radiata'

    # what stands on it
    def draw(self, context):
        if WHAT in ODD:
            self.layout.label(text='The body of this figure will bend wrongly', icon='ERROR')
        self.layout.label(text='%s: mod %s' % (WHAT, MOD))
        self.layout.operator('radiata.save')


def opened():
    """With a window: the importer needs it, and while Blender starts there is none. Then the page comes to the front."""
    window = bpy.context.window_manager.windows[0]
    area = next(a for a in window.screen.areas if a.type == 'VIEW_3D')
    region = next(r for r in area.regions if r.type == 'WINDOW')
    with bpy.context.temp_override(window=window, area=area, region=region):
        if not was:
            try:
                start(WHAT)
            except Exception as e:
                text = str(e)
                print('ERROR', text)
                bpy.context.window_manager.popup_menu(lambda menu, _: menu.layout.label(text=text), title='Radiata', icon='ERROR')
                return None
            space = area.spaces.active
            space.shading.type = 'MATERIAL'
            space.show_region_ui = True
            for o in bpy.context.scene.objects:
                o.select_set(o.type == 'MESH')
            if WHAT.startswith('persons/'):
                bpy.ops.view3d.view_axis(type='BACK')          # they look away from the front
            bpy.ops.view3d.view_selected()
            bpy.ops.object.select_all(action='DESELECT')
            return .5
        try:
            next(r for r in area.regions if r.type == 'UI').active_panel_category = 'Radiata'
        except TypeError:                       # not drawn yet
            return .5
    return None


args = sys.argv[sys.argv.index('--') + 1:] if '--' in sys.argv else []
if __name__ == '__main__' and len(args) < 2:
    sys.exit(__doc__)
if __name__ == '__main__':
    WHAT, MOD = args[0].strip('/').replace('\\', '/'), args[1]
    MODS = next((a[5:] for a in args[2:] if a.startswith('mods=')), HERE + '/mods')
    do = next((a[3:] for a in args[2:] if a.startswith('do=')), None)
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.context.preferences.use_preferences_save = False          # these are not the user's own, so they must not be kept
    bpy.context.preferences.view.show_splash = False
    bpy.utils.register_class(RADIATA_OT_save)
    bpy.utils.register_class(RADIATA_PT_page)
    if do:
        start(WHAT)
        exec(compile(open(do, encoding='utf8').read(), do, 'exec'), {'bpy': bpy, 'np': np})
        bpy.ops.radiata.save()
    else:
        bpy.app.timers.register(opened, first_interval=.3)
