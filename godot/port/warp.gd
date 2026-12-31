class_name PortWarp
extends MeshInstance3D
## Bends the picture behind it: the swirl that comes and goes round a passage of the shrine, tanks and glass vessels in a laboratory. Each corner of a net is drawn at a bent place and shows
## what lies behind its unbent one. data/warps.json of tools/export_warps.py; WarpRipple_Draw 001c12d0 (disc), WarpWave_Draw 001bf8d0 (rectangle), Warp_AddStripColoured 001c41d0.
## In the game it comes after all other things, bends them all and reads a copy of the picture 512 points high (ScreenCopy, docs/drawing.md of radiata-decomp), so what it shows is a little soft.
## Here a second view of the room gives that copy, since Godot's own holds the solid things only. It sleeps while nothing that bends is before the camera. It lacks the glow (glow.gd) and is
## as wide as the picture is, not 512 points.
## The second skin of two creatures, Zerotone (1074) and Skypulsar (1158), shows the same copy: what lies behind it, moved a little along the normals (GLASS in surface.gdshaderinc; vector code 28,
## Mesh_ChooseLayer 0020b060 gives such a mesh the layer of what bends). While it is seen they are nearly invisible.

## The net: VERTEX.x = number of the ring or row, VERTEX.y = number of the point in it, both counted from 0.
const CODE := """
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;
uniform sampler2D ground : filter_linear, repeat_disable;
uniform bool disc = true;
uniform vec2 many;             // points round and rings, or points across and down
uniform vec3 waves;            // how strong, how many, where they begin
uniform vec3 waves_down;       // of a rectangle: up and down
uniform vec3 twist;            // degrees, growth of the radius, more strength at the rim
uniform vec2 size;             // radii, or half sides
uniform vec2 zoom;             // below 1: the piece of the picture is enlarged
uniform vec4 colour;
uniform vec4 rim;
varying vec3 behind;           // place in the picture and depth, so that it runs evenly over the picture and not over the surface
varying vec4 shade;
varying float lost;            // above 0: a corner lies behind the camera, the triangle is left out

#include "res://tones.gdshaderinc"
#include "res://framing.gdshaderinc"
void vertex() {
	vec2 from;
	vec2 to;
	if (disc) {
		float width = (size.y - size.x) / (many.y - 1.0);       // one ring too many comes of it, as in the game
		float ring = max(VERTEX.x, 1.0);
		float share = ring / many.y;
		float far = size.x + ring * width;
		float bent = twist.y * share + far + (waves.x + twist.z * (ring - 1.0) / (many.y - 1.0)) * sin(TAU * (waves.z + waves.y * share));
		float angle = TAU * VERTEX.y / (many.x - 1.0);
		float turned = angle + radians(twist.x) * share;
		shade = mix(colour, rim, share);
		if (VERTEX.x < 0.5) {      // the inner edge goes with the first ring, but is not twisted
			far = size.x;
			bent -= width;
			turned = angle;
			shade = colour;
		}
		from = far * vec2(cos(angle), sin(angle));
		to = bent * vec2(cos(turned), sin(turned));
	} else {
		from = size * (2.0 * vec2(VERTEX.y, VERTEX.x) / (many - 1.0) - 1.0);       // one row too many here too
		float odd = mod(VERTEX.y, 2.0) < 0.5 ? 1.0 : -1.0;
		float down = VERTEX.x < 0.5 ? -1.0 : VERTEX.x < 1.5 || mod(VERTEX.x, 2.0) < 0.5 ? 1.0 : -1.0;
		to = from + vec2(odd * waves.x * sin(TAU * (waves.z + waves.y * VERTEX.x / many.y)),
				down * waves_down.x * sin(TAU * (waves_down.z + waves_down.y * (VERTEX.y + 1.0) / many.x)));
		shade = colour;
	}
	vec4 clip = framed(PROJECTION_MATRIX * MODELVIEW_MATRIX * vec4(from.x * 0.01, -from.y * 0.01, 0.0, 1.0), CAMERA_VISIBLE_LAYERS);
	VERTEX = vec3(to.x * 0.01, -to.y * 0.01, 0.0);
	float depth = -(MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).z;
	lost = clip.w > 0.01 && depth > 0.01 ? 0.0 : 1.0;
	behind = vec3((clip.xy / clip.w * zoom + 1.0) * 0.5, 1.0) * depth;
	POSITION = framed(PROJECTION_MATRIX * MODELVIEW_MATRIX * vec4(VERTEX, 1.0), CAMERA_VISIBLE_LAYERS);
}

void fragment() {
	if (lost > 0.0) {
		discard;
	}
	ALBEDO = shown(clamp(textureLod(ground, behind.xy / behind.z, 0.0).rgb * shade.rgb, 0.0, 1.0), OUTPUT_IS_SRGB);
	ALPHA = clamp(shade.a, 0.0, 1.0);
}
"""

const LAYER := 1 << 18             # drawing layer of what bends: the usual camera sees it, the second view does not
const BODY := 1 << 16              # of a creature with such a skin, the whole of it: only the second view leaves it out
const HIGH := 512                  # points of the copy from top to bottom

static var _all: Variant = null    # the file, once read
static var _shader: Shader
static var _here: Array[PortWarp] = []     # those of the room
static var _skins: Array[MeshInstance3D] = []       # meshes of creatures that show what is behind them
static var _view: SubViewport      # the copy of the picture; made when something needs it for the first time, and taken away when nothing here can need it

var tracks := []                   # [only by order?, [[what, track], ..]] of the file
var _values := {}                  # name in the shader -> value


## The shader of all of them, made once.
static func shader() -> Shader:
	if not _shader:
		_shader = Shader.new()
		_shader.code = CODE
	return _shader


## What bends the picture in this room: number of the node -> PortWarp, each in its place. id as in data/rooms.
static func open(data: String, id: String, room: Room) -> Dictionary:
	if _all == null:
		var path := data.path_join("warps.json")
		_all = PortKnown.take(path) if FileAccess.file_exists(path) else {}
	var out := {}
	_here.clear()
	for k: String in _all.get(id, {}):
		var w := PortWarp.new()
		w._make(_all[id][k])
		room.add_child(w)
		out[int(k)] = w
		_here.append(w)
	return out


## Looks for meshes of this figure that show what is behind them (two creatures have one) and puts them on the drawing layer the second view leaves out.
static func add_skins(figure: Node) -> void:
	for m: MeshInstance3D in figure.find_children("*", "MeshInstance3D", true, false):
		if _glassy_of(m):
			m.layers = BODY
			_skins.append(m)


## The materials of a mesh that show what is behind it. They are asked for anew each time: a figure gets materials of its own with its first colour (Room.tint_own).
static func _glassy_of(m: MeshInstance3D) -> Array[ShaderMaterial]:
	var out: Array[ShaderMaterial] = []
	for s in m.get_surface_override_material_count():
		var how := m.get_surface_override_material(s) as ShaderMaterial
		if how and how.get_shader_parameter("glass") != null:
			out.append(how)
	return out


## Is this mesh in the camera's view (planes = its frustum) and not hidden? more: metres its box is made larger, for figures that move.
static func _before(m: MeshInstance3D, planes: Array[Plane], more := 0.0) -> bool:
	var box := (m.global_transform * m.get_aabb()).grow(more)
	return m.is_visible_in_tree() and not planes.any(func(p: Plane) -> bool: return p.distance_to(box.get_support(-p.normal)) > 0)


## Makes the second view, asleep, beside the camera.
static func _make_view(camera: Camera3D) -> void:
	_view = SubViewport.new()
	_view.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_view.add_child(Camera3D.new())
	camera.get_parent().add_child(_view)


## After the camera has been aimed: the copy is taken from the same place, if anything that bends can be seen.
static func show_through(camera: Camera3D) -> void:
	if not _here and not _skins:
		if is_instance_valid(_view):
			_view.queue_free()
			_view = null
		return
	if DisplayServer.get_name() == "headless":
		return
	var need: Array[ShaderMaterial] = []                                    # what shows the copy in this picture
	var planes := camera.get_frustum()
	for i in range(_here.size() - 1, -1, -1):
		if not is_instance_valid(_here[i]):
			_here.remove_at(i)
		elif _before(_here[i], planes):
			need.append(_here[i].material_override)
	for i in range(_skins.size() - 1, -1, -1):
		if not is_instance_valid(_skins[i]):
			_skins.remove_at(i)
		elif _before(_skins[i], planes, 1.0):
			for how in _glassy_of(_skins[i]):
				var tint: Variant = how.get_shader_parameter("tint")        # opacity 0: the usual skin is seen
				if tint == null or (tint as Vector4).w > 0:
					need.append(how)
	if need and not is_instance_valid(_view):
		_make_view(camera)
	if is_instance_valid(_view):
		_view.render_target_update_mode = SubViewport.UPDATE_ALWAYS if need else SubViewport.UPDATE_DISABLED
	if not need:
		return
	for how in need:
		how.set_shader_parameter("ground", _view.get_texture())
	var large := camera.get_viewport().get_visible_rect().size
	_view.size = Vector2i(roundi(HIGH * large.x / large.y), HIGH)
	var eye := _view.get_child(0) as Camera3D
	eye.cull_mask = camera.cull_mask & ~(LAYER | BODY)
	eye.environment = camera.environment
	eye.global_transform = camera.global_transform
	eye.keep_aspect = camera.keep_aspect
	eye.fov = camera.fov
	eye.near = camera.near
	eye.far = camera.far


## Builds the net of one of them out of its numbers in the file.
func _make(from: Dictionary) -> void:
	var disc: bool = from.has("round")
	var many: Array = from["round"] if disc else from["across"]
	var points := PackedVector3Array()
	var corners := PackedInt32Array()
	var round := int(many[0])
	for ring in int(many[1]) + 1:
		for i in round:
			points.append(Vector3(ring, i, 0))
			if ring and i:
				var here := ring * round + i
				corners.append_array([here - round - 1, here - round, here - 1, here - 1, here - round, here])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_INDEX] = corners
	var net := ArrayMesh.new()
	net.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var wide := 0.025 * maxf(from["size"][0], from["size"][1])            # with room for the waves
	net.custom_aabb = AABB(Vector3(-wide, -wide, -0.1), Vector3(2 * wide, 2 * wide, 0.2))
	mesh = net
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var m: Array = from["at"]
	transform = Transform3D(Basis(Vector3(m[0], m[4], m[8]), Vector3(m[1], m[5], m[9]), Vector3(m[2], m[6], m[10])), Vector3(m[3], m[7], m[11]))
	var how := ShaderMaterial.new()
	how.shader = shader()
	how.render_priority = Material.RENDER_PRIORITY_MAX                   # after all others
	layers = LAYER
	material_override = how
	tracks = from["tracks"]
	var c: Array = from["colours"]
	var rim: Array = c[c.size() - 1]
	var v: Array = from["waves"]
	_values = {zoom = Vector2(from["zoom"][0], from["zoom"][1]), disc = disc, many = Vector2(many[0], many[1]), size = Vector2(from["size"][0], from["size"][1]), waves = Vector3(v[0], v[1], v[2]),
		waves_down = Vector3.ZERO if disc else Vector3(v[3], v[4], v[5]), colour = Vector4(c[0][0], c[0][1], c[0][2], c[0][3]), rim = Vector4(rim[0], rim[1], rim[2], rim[3]),
		twist = Vector3(from["twist"][0], from["twist"][1], from["twist"][2]) if disc else Vector3.ZERO}
	for k: String in _values:
		how.set_shader_parameter(k, _values[k])


## One of its values has moved: what as in the file ("waves", "size.1", "rim.3" ..), and its track at this time (Motion_SetValues, kinds 217 to 244).
func put(track: PortTrack, time: float, what: String) -> void:
	var name_ := "waves_down" if what == "waves.1" else what.get_slice(".", 0)
	var v: Variant = _values[name_]
	if v is Vector3:
		v = track.place(time)
	elif what.contains("."):
		v[int(what.get_slice(".", 1))] = track.number(time)
	else:
		var c := track.place(time)
		v = Vector4(c.x, c.y, c.z, v.w)
	_values[name_] = v
	(material_override as ShaderMaterial).set_shader_parameter(name_, v)
	visible = _values.colour.w > 0.0 or _values.rim.w > 0.0
