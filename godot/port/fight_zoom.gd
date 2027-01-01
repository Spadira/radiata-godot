class_name PortFightZoom
extends CanvasLayer
## The way into a fight: the last picture stays, grows out of itself and dissolves, then the room of the fight comes through it (ZoomFade_Step, ZoomFadeDraw_BuildZoom).
## Every picture is made of the one shown before it: that one a little brighter, half of it once more in another size, through a cloud the picture it all began with, later the
## new room, and a thin tint over all. What the fight needs is set up and loaded behind it; until the room is there nobody acts, only stands.
## Tests that run without a picture or with PortField.silent have none, unless they set `wanted`. A played game is silent too, but always has it (PortField.played).


const HOLDS := 15.0                # rounds: 1/60 s
const RUNS_OUT := 90.0             # then the old picture gets weaker
const COMES := 24.0                # the room through the mask, faintly
const CLEARS := 15.0               # until it is there alone
const GROWS := 0.0006111111        # each round; sizes below 1 lay a smaller picture over the larger one
const SMALLEST := 0.925
const LARGEST := 1.125
const WANDERS := 0.1 / 30          # the cloud, in its own widths, each round
const SETTLES := 4                 # pictures the old one stands still: the first ones of a new room take long, and nothing moves yet that could stumble

## the shader. was: the picture shown last; old: the one it began with; the screen behind it: the new room. Numbers as in the original, 128 = whole, in its picture of 576 x 416
const CODE := """
shader_type canvas_item;
uniform sampler2D was : filter_linear, repeat_disable;
uniform sampler2D old : filter_linear, repeat_disable;
uniform sampler2D cloud : filter_linear, repeat_enable;
uniform sampler2D room : hint_screen_texture, filter_linear, repeat_disable;
uniform int how = 0;            // 0 the old picture alone, 1 the one shown last once more, 2 one round further
uniform bool comes = false;     // the new room shows through the cloud, not the old picture
uniform float larger = 1.0;     // size of the picture that is laid over
uniform float brighter = 133.0;
uniform float middle = 128.0;   // how much shows through in the middle
uniform float rim = 128.0;      // and a picture's diagonal away from it
uniform float upper = 0.0;      // where the cloud is stronger it is open altogether
uniform float wide = 1.0;       // size of the cloud
uniform vec2 at = vec2(0.5);    // its middle
uniform float turned = 0.0;

const vec2 SIZE = vec2(576.0, 416.0);

// what the original's picture memory keeps of a colour: whole 255ths, never rounded up. Without it everything gets white, since each picture is made a little brighter
vec3 kept(vec3 c) {
	return min(floor(c * 255.0 + 0.01), vec3(255.0)) / 255.0;
}

// the picture shown last; it is laid on half a point to the left and 3/16 of one higher than it was
vec3 last(vec2 uv) {
	vec2 d = 1.0 / SIZE;
	vec3 up = mix(textureLod(was, uv, 0.0).rgb, textureLod(was, uv + vec2(d.x, 0.0), 0.0).rgb, 0.5);
	vec3 low = mix(textureLod(was, uv + vec2(0.0, d.y), 0.0).rgb, textureLod(was, uv + d, 0.0).rgb, 0.5);
	return kept(kept(mix(up, low, 0.1875)) * brighter / 128.0);
}

void fragment() {
	vec3 c;
	if (how == 0) {
		c = textureLod(old, UV, 0.0).rgb;
	} else if (how == 1) {
		c = textureLod(was, UV, 0.0).rgb;
	} else {
		c = last(UV);
		vec2 over = (UV - 0.5) / larger + 0.5;
		if (all(greaterThanEqual(over, vec2(0.0))) && all(lessThanEqual(over, vec2(1.0)))) {
			c = kept(mix(c, kept(last(min(over, 1.0 - vec2(4.5, 6.5) / SIZE)) * 130.0 / 128.0), 0.5));      // its edge right and below is not to be trusted
		}
		vec2 off = (UV - 0.5) * SIZE;
		float far = length(SIZE) * wide;
		float opened = mix(middle, rim, min(length(off) / far, 1.0)) / 128.0;
		float s = sin(turned);
		float t = cos(turned);
		float mist = textureLod(cloud, at + mat2(vec2(t, s), vec2(-s, t)) * off / SIZE.y / 1.5, 0.0).r * 128.0;
		opened *= mist < upper ? min(mist / upper, 1.0) : 1.0;
		c = kept(mix(c, comes ? textureLod(room, SCREEN_UV, 0.0).rgb : textureLod(old, UV, 0.0).rgb, floor(opened * 128.0) / 128.0));
		c = kept(mix(c, vec3(177.0, 151.0, 126.0) / 255.0, 3.0 / 128.0));
	}
	COLOR = vec4(c, 1.0);
}
"""

static var wanted := false         # a test that is silent wants it
static var _cloud: Texture2D       # and its cloud
static var _shader: Shader         # the same for every fight
var _look := ShaderMaterial.new()
var _before := SubViewport.new()   # keeps the picture shown last
var _time := 0.0                   # rounds since it began to move
var _drawn := 0                    # pictures since it is there
var _larger := SMALLEST            # see the shader
var _at := Vector2(0.5, 0.5)       # middle of the cloud
var _way := Vector2.ZERO           # and how far it goes each round
var _hidden := []                  # what of the fight does not show yet


## The shader of the growing picture, made once; warm.gd draws with it before the first fight does.
static func shader() -> Shader:
	if not _shader:
		_shader = Shader.new()
		_shader.code = CODE
	return _shader


## Reads the cloud, once; ahead.gd does it in the dark long before the first fight. false = the disc was converted before this was known.
static func read_cloud(data: String) -> bool:
	if not _cloud:
		var cloud := Image.new()
		if not FileAccess.file_exists(data + "/battle/zoom_mask.png") or cloud.load(data + "/battle/zoom_mask.png") != OK:
			return false
		_cloud = ImageTexture.create_from_image(cloud)
	return true


## Lays the picture that is on the screen now over everything of `on` but the menus. null = there is none: a test, or the disc was converted before this was known.
static func over(on: Node, data: String, tested: bool) -> PortFightZoom:
	if DisplayServer.get_name() == "headless" or tested and not wanted:
		return null
	if not read_cloud(data):
		return null
	var z := PortFightZoom.new()
	var seen := PortKeptPicture.of(on.get_tree().root, z)
	if not seen:
		z._before.free()
		z.free()
		return null
	z.layer = 19
	z._look.shader = shader()
	z._look.set_shader_parameter("old", seen)
	z._look.set_shader_parameter("cloud", _cloud)
	z._look.set_shader_parameter("turned", TAU * randf())
	z._way = Vector2.from_angle(TAU * randf()) * WANDERS
	z._before.size = seen.get_size()
	z._before.disable_3d = true
	z._before.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	var copy := TextureRect.new()                        # drawn before the picture of the window, so it still holds the one of last time
	copy.texture = on.get_tree().root.get_texture()
	copy.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	copy.size = seen.get_size()
	z._before.add_child(copy)
	z.add_child(z._before)
	z._look.set_shader_parameter("was", z._before.get_texture())
	var sheet := ColorRect.new()
	sheet.material = z._look
	sheet.set_anchors_preset(Control.PRESET_FULL_RECT)
	sheet.mouse_filter = Control.MOUSE_FILTER_IGNORE
	z.add_child(sheet)
	RenderingServer.frame_post_draw.connect(z._was_drawn)
	on.add_child(z)
	return z


## A picture is out. The next one goes a round further only if a round has passed: how fast the picture smears must not depend on the screen.
func _was_drawn() -> void:
	_drawn += 1
	if _drawn > SETTLES:
		_look.set_shader_parameter("how", 1)


## One round. true = the fight has to wait. plays: a lesson plays beside this fight, its script begins as soon as the room comes; that of the star (scene 4) only when the camera has flown. flies: the camera still flies through the room (fight_opening.gd): the picture
## is gone in its time, but everything goes on waiting.
func holds(fight: PortFight, show: Array, plays: bool, flies := false) -> bool:
	if is_queued_for_deletion():
		return false
	if not _time and not _hidden:
		for c: Variant in show:                           # neither bars nor marks nor lists yet
			if c and c.visible:
				c.visible = false
				_hidden.append(c)
	if _drawn > SETTLES and visible:
		_go_on()
	var there := _time >= HOLDS + RUNS_OUT
	fight.put_in(there)                                  # until then nobody sees whether bodies are there
	var done := _time >= HOLDS + RUNS_OUT + COMES + CLEARS
	if done and flies:
		visible = false                                  # nothing of it is drawn any more
		_before.render_target_update_mode = SubViewport.UPDATE_DISABLED
		done = false
	if done or there and plays:
		for c: Variant in _hidden:
			if is_instance_valid(c):
				c.visible = true
				if c is PortFightShow:                   # its bars are seen sliding in (order 11 of their windows, script of the opening)
					c.come_in()
		_hidden.clear()
		fight.still = 0
		if done:
			queue_free()
		return false
	fight.still = 2                                      # no menu in between; the pause holds everything, this too
	fight.strike = false                                 # what is pressed now is lost: nobody acts before the original's script of the opening is over
	fight.hold = false
	if fight.played:
		fight.played.asks_help = 0
	for f in fight.fighters:
		if f.actor.shown:
			(f.actor as PortFighter).live()
			(f.actor as PortFighter).note()
	return true


## Has the room of the fight not come through yet?
func covers() -> bool:
	return _time < HOLDS + RUNS_OUT


## The values of the next picture (ZoomFade_Step).
func _go_on() -> void:
	var t := _time
	var left := 64.0
	var rim := 0.0
	var upper := 128.0
	if t >= HOLDS + RUNS_OUT:
		var u := maxf(t - HOLDS - RUNS_OUT - COMES, 0) / CLEARS
		left = lerpf(56, 128, u)
		rim = lerpf(8, 128, u)
		upper = 0.0
		_look.set_shader_parameter("comes", true)
		_look.set_shader_parameter("wide", 0.5)
		_look.set_shader_parameter("brighter", 131.0)
	elif t >= HOLDS:
		var u := (t - HOLDS) / RUNS_OUT
		left = lerpf(64, 27, u)
		upper = lerpf(128, 190, u)
	_larger = minf(_larger + GROWS, LARGEST)
	_at = (_at + _way).posmod(1.0)
	_look.set_shader_parameter("middle", floorf(left))
	_look.set_shader_parameter("rim", floorf(rim))
	_look.set_shader_parameter("upper", floorf(upper))
	_look.set_shader_parameter("larger", _larger)
	_look.set_shader_parameter("at", _at)
	_look.set_shader_parameter("how", 2)
	_time += 1


## Without a picture or a fight behind it nothing is left of it.
func _exit_tree() -> void:
	if RenderingServer.frame_post_draw.is_connected(_was_drawn):
		RenderingServer.frame_post_draw.disconnect(_was_drawn)
