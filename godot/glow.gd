extends Node
## The soft glow over the whole picture, step by step like the game: the picture at 256 x 256, less a colour, doubled; halved again and again; the small copies
## added to the large one, each counting more than the one before; that times two and the strength added to the picture. Whatever is shown goes under scene.
## Nearly always only marked things glow, those the game draws last (docs/bridge.md). They are on a layer of their own; the scene is drawn once more without
## them, and where the two pictures differ, they are seen.
## A viewport is drawn before the one it hangs under, so each step hangs under the one that needs it.

const SIDE := 256  # points of the large copy
const COPIES := 4  # small ones, each half as large
const LAYER := 2  # of things that glow
const DEPTH_LAYER := 1 << 19                      # only the camera that looks at depths sees it
const BLURS := 3                                  # layers out of focus, at most

var scene := SubViewport.new()  # whatever is shown goes in here
var marked := -1                                  # the last picture with marked things in it
var _without := SubViewport.new()                 # the scene without them
var _eye := Camera3D.new()  # camera for that
var _steps: Array[ShaderMaterial] = []            # 0 = the darkened picture, then the copies
var _sum: ShaderMaterial  # adds the copies
var _last: ShaderMaterial  # puts everything together
var _now := []                                    # what came with this picture
var _blur := []                                   # out of focus (packet RDB1): picture, a, b, then 12 numbers per layer
var _depth := SubViewport.new()                   # how blurred everything is, a colour per layer
var _deep := Camera3D.new()  # camera for it
var _far := ShaderMaterial.new()  # measures it
var _soft: Array[ShaderMaterial] = []             # small picture, across and down per layer; small mask, across, down
var _soft_views: Array[SubViewport] = []  # they are drawn in


## Builds the chain of steps from the last to the first.
func _ready() -> void:
	var layer := CanvasLayer.new()
	layer.layer = -1
	add_child(layer)
	_last = _material("vec3 g = texture(b, UV).rgb; vec3 c = texture(a, UV).rgb; vec4 raw = texture(depth, UV); vec4 m = texture(mask, UV);"
			+ "for (int i = 0; i < blurs; i++) if (sharp[i] < 0.5 || raw[i] > 0.01) c = mix(c, i == 0 ? texture(blur0, UV).rgb : i == 1 ? texture(blur1, UV).rgb : texture(blur2, UV).rgb, min(m[i] * gain[i], 1.0) * much[i]);"
			+ "COLOR = vec4(min(c + min(g * 2.0, vec3(1.0)) * strength, vec3(1.0)), 1.0);",
			"uniform sampler2D depth : filter_nearest; uniform sampler2D mask : filter_linear; uniform sampler2D blur0 : filter_linear; uniform sampler2D blur1 : filter_linear; uniform sampler2D blur2 : filter_linear;"
			+ "uniform int blurs = 0; uniform vec3 sharp; uniform vec3 gain; uniform vec3 much; uniform sampler2D a : filter_nearest; uniform sampler2D b : filter_linear; uniform float strength = 0.0;")
	layer.add_child(_sheet(_last))
	var add := ""
	for i in COPIES:
		add += "c = min(c + texture(copy%d, UV).rgb * weights[%d], vec3(1.0));" % [i, i]
	var names := "uniform sampler2D large : filter_nearest; uniform vec4 weights = vec4(0.0);"
	for i in COPIES:
		names += "uniform sampler2D copy%d : filter_linear;" % i
	_sum = _material("vec3 c = texture(large, UV).rgb;" + add + "COLOR = vec4(c, 1.0);", names)
	var under := _step(self, SIDE, _sum)
	_last.set_shader_parameter("b", under.get_texture())
	var views: Array[SubViewport] = []
	for i in range(COPIES, -1, -1):               # from the smallest: the largest is drawn first
		var m: ShaderMaterial
		if i:
			m = _material("COLOR = vec4(texture(a, UV).rgb, 1.0);", "uniform sampler2D a : filter_linear;")
		else:
			m = _material("vec3 c = vec3(0.0); float seen = whole; for (int i = 0; i < 16; i++) { vec2 at = UV + (vec2(float(i & 3), float(i >> 2)) - 1.5) / 1024.0;"
					+ "vec3 one = texture(a, at).rgb; vec3 off = abs(one - texture(without, at).rgb); seen = max(seen, step(0.002, max(off.r, max(off.g, off.b)))); c += one / 16.0; }"
					+ "COLOR = vec4(min(max(c - less, vec3(0.0)) * 2.0, vec3(1.0)) * seen, 1.0);",
					"uniform sampler2D a : filter_linear; uniform sampler2D without : filter_linear; uniform float whole = 0.0; uniform vec3 less = vec3(0.55);")
		_steps.push_front(m)
		under = _step(under, SIDE >> i, m)
		views.push_front(under)
	for i in range(1, COPIES + 1):
		_steps[i].set_shader_parameter("a", views[i - 1].get_texture())
		_sum.set_shader_parameter("copy%d" % (i - 1), views[i].get_texture())
	_sum.set_shader_parameter("large", views[0].get_texture())
	under = _make_blur(under)
	under.add_child(scene)
	scene.add_child(_without)                     # also drawn before the first step, in the same world
	_without.add_child(_eye)
	scene.add_child(_depth)
	_depth.add_child(_deep)
	_deep.cull_mask = 1 | LAYER | DEPTH_LAYER
	_depth.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_deep.add_child(_veil())
	_eye.cull_mask = 1
	_without.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_without.msaa_3d = get_viewport().msaa_3d
	scene.msaa_3d = get_viewport().msaa_3d
	scene.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	scene.audio_listener_enable_3d = true
	_steps[0].set_shader_parameter("a", scene.get_texture())
	_steps[0].set_shader_parameter("without", _without.get_texture())
	_last.set_shader_parameter("a", scene.get_texture())
	get_viewport().size_changed.connect(_fit)
	_fit()


## The small soft pictures of what is out of focus, each under the one that needs it.
func _make_blur(under: Node) -> Node:
	var soften := "vec4 c = vec4(0.0); vec4 all = vec4(0.0); for (int i = -8; i <= 8; i++) { float x = float(i); vec4 w = exp(-1.625 * x * x / max(soft * soft, vec4(0.01))); c += texture(a, UV + along * x) * w; all += w; } COLOR = c / all;"
	var names := "uniform sampler2D a : filter_linear; uniform vec4 soft = vec4(1.0); uniform vec2 along;"
	var shrink := "vec4 c = vec4(0.0); for (int i = 0; i < 64; i++) c += %s; COLOR = c / 64.0;"
	var at := "texture(a, UV + (vec2(float(i & 7), float(i >> 3)) - 3.5) / (8.0 * size))"
	for i in BLURS * 2 + 4:
		var mask := i >= BLURS * 2 + 1
		var m: ShaderMaterial
		if i == 0 or i == BLURS * 2 + 1:
			m = _material(shrink % ("vec4(max((%s.rgb - 0.02) / 0.98, vec3(0.0)), 1.0)" % at if mask else at), "uniform sampler2D a : filter_linear; uniform vec2 size;")
			m.set_shader_parameter("size", Vector2(64, 46) if mask else Vector2(128, 92))
		else:
			m = _material(soften, names)
		_soft.append(m)
	for i in range(_soft.size() - 1, -1, -1):
		var v := _step(under, 64, _soft[i])
		v.size = Vector2i(64, 46) if i >= BLURS * 2 + 1 else Vector2i(128, 92)
		_soft_views.push_front(v)
		under = v
	_soft[0].set_shader_parameter("a", scene.get_texture())
	_soft[BLURS * 2 + 1].set_shader_parameter("a", _depth.get_texture())
	for k in BLURS + 1:                              # across, then down
		var first := k * 2 + 1 if k < BLURS else BLURS * 2 + 2
		var small := Vector2(128, 92) if k < BLURS else Vector2(64, 46)
		_soft[first].set_shader_parameter("a", _soft_views[0 if k < BLURS else BLURS * 2 + 1].get_texture())
		_soft[first].set_shader_parameter("along", Vector2(1.0 / small.x, 0))
		_soft[first + 1].set_shader_parameter("a", _soft_views[first].get_texture())
		_soft[first + 1].set_shader_parameter("along", Vector2(0, 1.0 / small.y))
		_last.set_shader_parameter("blur%d" % k if k < BLURS else "mask", _soft_views[first + 1].get_texture())
	_last.set_shader_parameter("depth", _depth.get_texture())
	return under


## Lies over the whole picture of the depth camera and shows how blurred each point is (f_001c8f50, f_001c8cd0).
func _veil() -> MeshInstance3D:
	_far.shader = Shader.new()
	_far.shader.code = "shader_type spatial; render_mode unshaded, depth_test_disabled, depth_draw_never, cull_disabled, fog_disabled, shadows_disabled;
uniform sampler2D depths : hint_depth_texture, filter_nearest; uniform vec2 ab; uniform int blurs = 0; uniform vec4 one[3]; uniform vec4 two[3];
#include \"res://tones.gdshaderinc\"
void vertex() { POSITION = vec4(VERTEX.xy, 0.0, 1.0); }
void fragment() {
	vec4 p = INV_PROJECTION_MATRIX * vec4(vec3(SCREEN_UV, texture(depths, SCREEN_UV).r) * 2.0 - 1.0, 1.0);
	float z = ab.x + ab.y / max(-p.z / p.w * 100.0, 1.0);
	vec3 c = vec3(0.0);
	for (int i = 0; i < blurs; i++) {
		float at = z / one[i].x; float way = sign(one[i].w - one[i].z);
		float v = (at - one[i].y) * way < 0.0 ? 0.0 : clamp((at - one[i].z) / (one[i].w - one[i].z), 0.0, 1.0);
		if (two[i].x != two[i].y && (at - two[i].x) * way > 0.0) v = clamp((at - two[i].y) / (two[i].x - two[i].y), 0.0, 1.0);
		c[i] = two[i].z > 0.0 && z > two[i].z ? 0.0 : 0.02 + 0.98 * v;
	}
	ALBEDO = shown(c, OUTPUT_IS_SRGB);
	ALPHA = 1.0;
}"
	var q := MeshInstance3D.new()  # covers the picture
	var sheet := QuadMesh.new()  # its mesh
	sheet.size = Vector2(2, 2)
	q.mesh = sheet
	q.material_override = _far
	q.layers = DEPTH_LAYER
	q.extra_cull_margin = 16384
	q.position = Vector3(0, 0, -1)
	_far.render_priority = 127
	return q


## As large as the window.
func _fit() -> void:
	scene.size = DisplayServer.window_get_size().max(Vector2i(2, 2))
	_without.size = scene.size
	_depth.size = scene.size


## A material that works out each point with this shader text; names: what it needs.
static func _material(what: String, names: String) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = Shader.new()
	m.shader.code = "shader_type canvas_item; render_mode unshaded, blend_disabled; %s void fragment() { %s }" % [names, what]
	return m


## A sheet over the whole picture with this material.
static func _sheet(m: ShaderMaterial) -> ColorRect:
	var r := ColorRect.new()
	r.set_anchors_preset(Control.PRESET_FULL_RECT)
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	r.material = m
	return r


## One step: a square picture that is drawn before what it hangs under.
static func _step(under: Node, side: int, m: ShaderMaterial) -> SubViewport:
	var v := SubViewport.new()
	v.size = Vector2i(side, side)
	v.disable_3d = true
	v.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	v.add_child(_sheet(m))
	under.add_child(v)
	return v


## Packet RDG1 in tools/bridge.py.
func take(b: PackedByteArray) -> void:
	_now = [b.decode_u32(4), b.decode_u32(8), Vector3(b.decode_u8(12), b.decode_u8(13), b.decode_u8(14)) / 255.0, b.decode_float(16), b.decode_float(20), b.decode_u32(24)]


## Packet RDB1 in tools/bridge.py.
func take_blur(b: PackedByteArray) -> void:
	_blur = [b.decode_u32(4)] + Array(b.slice(12, 20 + b.decode_u32(8) * 48).to_float32_array())


## Hands on the numbers of what is out of focus; without a packet for this picture it is switched off.
func _draw_blur(picture: int) -> void:
	var n := mini((_blur.size() - 3) / 12, BLURS) if _blur and _blur[0] == picture else 0
	var mode := SubViewport.UPDATE_ALWAYS if n else SubViewport.UPDATE_DISABLED
	_depth.render_target_update_mode = mode
	for v in _soft_views:
		v.render_target_update_mode = mode
	_last.set_shader_parameter("blurs", n)
	_far.set_shader_parameter("blurs", n)
	if not n:
		return
	var one: Array[Vector4] = []
	var two: Array[Vector4] = []
	var sharp := Vector3.ZERO
	var gain := Vector3.ZERO
	var much := Vector3.ZERO
	var mask := Vector4.ONE
	for i in BLURS:
		var r: Array = _blur.slice(3 + i * 12, 15 + i * 12) if i < n else [1, 0, 0, 1, 0, 0, 0, 128, 1, 1, 0, 0]
		one.append(Vector4(r[0], r[1], r[2], r[3]))
		two.append(Vector4(r[4], r[5], r[6], 0))
		sharp[i] = 1.0 if r[6] > 0 else 0.0
		gain[i] = r[10]
		much[i] = r[11]
		mask[i] = r[9]
		for k in 2:
			_soft[1 + i * 2 + k].set_shader_parameter("soft", Vector4.ONE * r[8] * 128.0 / r[7])
	for k in 2:
		_soft[BLURS * 2 + 2 + k].set_shader_parameter("soft", mask)
	_far.set_shader_parameter("ab", Vector2(_blur[1], _blur[2]))
	_far.set_shader_parameter("one", one)
	_far.set_shader_parameter("two", two)
	_last.set_shader_parameter("sharp", sharp)
	_last.set_shader_parameter("gain", gain)
	_last.set_shader_parameter("much", much)


## The picture is complete: without a packet for it, or without anything marked, there is no glow.
func draw(picture: int) -> void:
	_draw_blur(picture)
	var whole: bool = _now and _now[5] == 0
	var on: bool = _now and _now[0] == picture and (whole or marked == picture)
	_without.render_target_update_mode = SubViewport.UPDATE_ALWAYS if on and not whole else SubViewport.UPDATE_DISABLED
	_last.set_shader_parameter("strength", clampf(_now[3], 0.0, 1.0) if on else 0.0)
	if not on:
		return
	var n := mini(_now[1], COPIES)
	var w := Vector4.ZERO
	for i in n:
		w[i] = pow(1.0 + _now[4], i) / (_now[1] + 1)
	_sum.set_shader_parameter("weights", w)
	_steps[0].set_shader_parameter("less", _now[2])
	_steps[0].set_shader_parameter("whole", 1.0 if whole else 0.0)


## After the camera has been aimed.
func follow(camera: Camera3D) -> void:
	for eye: Camera3D in [_eye, _deep]:
		eye.global_transform = camera.global_transform
		eye.fov = camera.fov
		eye.near = camera.near
		eye.far = camera.far
		eye.keep_aspect = camera.keep_aspect
