class_name PortSubPictures
extends Node
## Panes in a room that show what a second camera sees: leaves drifting behind the windows of the castle, and the mirror of the toilet in the theatre (1fa). Which, and what is seen there: data/sub_pictures.json of tools/export_sub_pictures.py.
## Scene_Build (its end), Renderer_FillSubPictures and Renderer_OrderAll of the game.

## What a second camera takes over with the lens of the room's camera (Camera_CopyLens 001b4870): on a wide picture its second zoom, by which it sees more (Camera_SetShape 0027a3f0). For the
## usual lens of 40 degrees; the lens of the moment in which the room was built can differ a little.
const WIDE := 0.7253
const LAYER := 1 << 17             # drawing layer of what is seen only there; the usual camera does not look at it

var _look := 0                     # pictures drawn since the room was opened

static var _all: Variant = null    # the file, once read
static var _seen := {}             # shader -> the same for a pane

## Share of a dot of the pane that something was drawn on in the view, mixed from the four dots round it as the picture is.
const DRAWN := """
float drawn(sampler2D view, vec2 uv) {
	ivec2 size = textureSize(view, 0);
	vec2 at = uv * vec2(size) - 0.5;
	vec2 part = fract(at);
	float sum = 0.0;
	for (int i = 0; i < 4; i++) {
		ivec2 corner = ivec2(i & 1, i >> 1);
		vec3 c = texelFetch(view, (ivec2(floor(at)) + corner + size * 8) % size, 0).rgb;
		vec2 share = mix(1.0 - part, part, vec2(corner));
		sum += max(c.r, max(c.g, c.b)) > 0.0 ? share.x * share.y : 0.0;
	}
	return sum;
}
"""


## The second cameras of a room and the panes that show them, null = it has none, or nothing is seen. room and particles as the field has them.
static func open(data: String, id: String, room: Room, particles: PortParticles) -> PortSubPictures:
	if _all == null:
		var path := data.path_join("sub_pictures.json")
		_all = JSON.parse_string(FileAccess.get_file_as_string(path)) if FileAccess.file_exists(path) else {}
	if not _all.has(id) or DisplayServer.get_name() == "headless":
		return null
	var p := PortSubPictures.new()
	for a: Array in _all[id]:
		if int(a[1]) or not a[2] or not a[3] or not a[6]:        # kind 1, a camera that looks at the usual one, is nowhere on the disc
			continue
		var view := SubViewport.new()
		view.size = Vector2i(int(a[0]), int(a[0]))
		view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		var eye := Camera3D.new()
		eye.cull_mask = LAYER
		eye.fov = rad_to_deg(2 * atan(tan(float(a[5]) / 2) / WIDE))
		eye.near = 0.2                                       # Renderer_SubPictureWindow: 20 and 40000 cm
		eye.far = 400
		eye.environment = Environment.new()                  # black where nothing is: it is added to what lies behind the pane
		eye.environment.background_mode = Environment.BG_COLOR
		eye.environment.background_color = Color.BLACK
		view.add_child(eye)
		p.add_child(view)
		eye.transform = Transform3D(Basis.looking_at(_godot(a[3]) - _godot(a[2])), _godot(a[2]))
		eye.rotate_object_local(Vector3.BACK, a[4])
		for n: float in a[7]:
			if particles and particles.sources.has(int(n)) and particles.sources[int(n)].store:
				for o: MeshInstance3D in particles.sources[int(n)].store.shapes:
					o.layers = LAYER
		for n: float in a[8]:                                # what is seen in the room and there as well
			for m: MeshInstance3D in _meshes(room.part(int(n))):
				m.layers |= LAYER
		for n: float in a[6]:
			for how: ShaderMaterial in Room.own_materials(room.part(int(n)), "plain"):
				how.set_shader_parameter("picture", view.get_texture())
				how.shader = seen(how.shader)
	if not p.get_child_count():
		p.free()
		return null
	return p


## Somebody may come in while the room is open.
func _process(_delta: float) -> void:
	_look += 1
	if _look % 15 == 1:
		_people_in()


## Everybody in the room is seen in such a picture as well: the body of nearly every figure's file is marked for the pictures 1 to 3 (+88 = 15 or 31), its body for the shadow is not.
func _people_in() -> void:
	for who: Node in get_parent().find_children("*", "Person", true, false):
		for m: MeshInstance3D in who.find_children("*", "MeshInstance3D", true, false):
			if m.layers & (1 | PortGlow.LAYER):
				m.layers |= LAYER


## The shader of a pane: where the view is empty there is nothing, so no fog comes to lie there either. The game wipes a view to 0 and shows it with TEXA 80 / 80 and bit 15, by which a black dot has
## no opacity (Renderer_OpenSubPicture 001f0e30). Black that was drawn counts as empty here, there it does not.
static func seen(of: Shader) -> Shader:
	if of in _seen.values():
		return of
	if not _seen.has(of):
		_seen[of] = Shader.new()
		_seen[of].code = of.code.replace("void fragment() {", DRAWN + "\nvoid fragment() {").replace("INV_VIEW_MATRIX);", "INV_VIEW_MATRIX);\n\tp.a *= drawn(picture, UV);")
	return _seen[of]


## The meshes of a part of the room.
static func _meshes(o: Node3D) -> Array:
	return o.find_children("*", "MeshInstance3D", true, false) + ([o] if o is MeshInstance3D else []) if o else []


## A place of the file (cm, y down, z ahead) in Godot (metres, y up).
static func _godot(v: Array) -> Vector3:
	return Vector3(v[0], -v[1], -v[2]) * 0.01
