"""Changes a model the way a person would in Blender; tests/check_models.py says what must come of it.
A figure: a wider body, a new hat on the head's bone, another picture on one material. A room: the first object higher, a ball added, the last object deleted."""
import bpy, bmesh
from mathutils import Matrix
S = bpy.context.scene
mesh = [o for o in S.objects if o.type == 'MESH']


# an object of one colour; make puts its form into an empty mesh
def new(name, colour, make):
    m = bpy.data.meshes.new(name)
    b = bmesh.new()
    make(b)
    b.to_mesh(m)
    b.free()
    o = bpy.data.objects.new(name, m)
    S.collection.objects.link(o)
    k = bpy.data.materials.new(name)
    k.use_nodes = True
    next(n for n in k.node_tree.nodes if n.type == 'BSDF_PRINCIPLED').inputs['Base Color'].default_value = colour
    m.materials.append(k)
    return o


rig = next((o for o in S.objects if o.type == 'ARMATURE'), None)
if rig:
    body = max((o for o in mesh if o.vertex_groups), key=lambda o: len(o.data.vertices))
    xs = [v.co.x for v in body.data.vertices]
    mid = (min(xs) + max(xs)) / 2
    for v in body.data.vertices:
        v.co.x = mid + (v.co.x - mid) * 1.15
    old = body.data.materials[0]
    red = bpy.data.images.new('red', 8, 8)
    red.pixels = [.8, .1, .1, 1] * 64
    red.pack()
    next(n for n in old.node_tree.nodes if n.type == 'TEX_IMAGE').image = red
    head = next(b.name for b in rig.data.bones if b.name.endswith('Head'))

    # a cone, 40 cm high
    def hat(b):
        bmesh.ops.create_cone(b, cap_ends=True, segments=24, radius1=.16, radius2=.02, depth=.4)
    h = new('party hat', (.1, .3, .9, 1), hat)
    h.parent, h.parent_type, h.parent_bone = rig, 'BONE', head
    bpy.context.view_layer.update()
    top = rig.matrix_world @ rig.pose.bones[head].matrix
    h.matrix_world = Matrix.Translation(top.translation + __import__('mathutils').Vector((0, 0, .5)))
else:
    for v in mesh[0].data.vertices:
        v.co.y *= 1.5
    b = new('mod ball', (1, .5, 0, 1), lambda b: bmesh.ops.create_uvsphere(b, u_segments=16, v_segments=8, radius=.3))
    b.location = (0, 0, 1)
    bpy.data.objects.remove(mesh[-1])
