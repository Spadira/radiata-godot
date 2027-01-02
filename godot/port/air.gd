class_name PortAir
extends RefCounted
## Colour and fog of a room: from the head of its scene, and by the hour where the room has curves for that (Room_Load, Room_Update, Camera_StepRoomValues).

var light := Vector3.ONE  # colour of the room, times which every surface is drawn; 1 = as painted
var sky := Vector3.ZERO            # colour of the fog, and of what lies behind everything
var curve := Vector2(1, 0)         # a colour keeps x + y / distance of itself; distance in game numbers, 100 = 1 m
var foggy := false  # the head of the scene has fog
var glow := PortGlow.STRENGTH      # of the glow round bright places, as the room says (glow.gd, of_room); by the hour in rooms 9 and 1f8 (Room_Update 00272080)
var _glow: PortTrack               # its curve, the marks of the node LFlareStr
var _motion: PortMotion  # the moving parts of the room: it holds the curves and the room's own time
var _own := 0                      # bit 0 fog, bit 1 colour, bit 2 glow: go by the room's own time
var _fog := []                     # value far, value near (255 = clear), near, far
var _begin := 0.0                  # where the fog begins and ends, 0 to 1 of the way from near to far
var _end := 1.0  # 0 = near, 1 = far
var _fade: Array = []              # colour ordered by a script: [from, to, rounds, of]
var _sky_fade: Array = []  # the same for the sky


## Takes colour and fog from what rooms.json says about the room. Without a head it stays white and clear.
static func open(info: Dictionary, motion: PortMotion) -> PortAir:
	var a := PortAir.new()
	a._motion = motion
	a._own = int(info.get("own_clock", 0))
	a._glow = motion.marks_of("LFlareStr")
	var head: Array = info.get("air") if info.get("air") else []
	if head:
		a.light = Vector3(maxf(head[0], 0), maxf(head[1], 0), maxf(head[2], 0))
		a.foggy = head[3] != null
		if a.foggy:
			a.sky = Vector3(head[3][0], head[3][1], head[3][2])
			a._fog = head[3].slice(3)
	return a


## One round. clock: time of the game in rounds. The order counts: the curve of the hour, over it a colour ordered by a script, then the fog.
func step(clock: int) -> void:
	var hour := clock % PortState.DAY / PortMotion.DAY_STEP
	var free := _motion.free
	if free.has("AmbientColor"):
		light = free["AmbientColor"].place(_motion.time if _own & 2 else hour + _motion.shift)
	if _fade:
		_fade[2] += 1
		light = _fade[0].lerp(_fade[1], minf(_fade[2] / _fade[3], 1))
	light = light.max(Vector3.ZERO)
	if _glow:
		glow = _glow.number(_motion.time if _own & 4 else hour + _motion.shift)
	if is_instance_valid(PortGlow.here):
		PortGlow.here.strength = glow
	var t: float = _motion.time if _own & 1 else hour + 120 * int(_motion.shift / 120)
	if free.has("FogColor"):
		sky = free["FogColor"].place(t).clamp(Vector3.ZERO, Vector3.ONE)
	if free.has("FogNear"):
		_begin = free["FogNear"].number(t)
	if free.has("FogFar"):
		_end = free["FogFar"].number(t)
	if _sky_fade:
		_sky_fade[2] += 1
		sky = _sky_fade[0].lerp(_sky_fade[1], minf(_sky_fade[2] / _sky_fade[3], 1))
	curve = Vector2(1, 0)
	if foggy:
		var near: float = _fog[2] + _begin * (_fog[3] - _fog[2])
		var far: float = _fog[2] + _end * (_fog[3] - _fog[2])
		if far != near:                                      # Depth_TwoValues
			curve = Vector2(((_fog[0] - _fog[1]) * (far + near) / (far - near) + _fog[0] + _fog[1]) / 2, near * far * (_fog[1] - _fog[0]) / (far - near)) / 255


## Another colour of the room, or of the sky, for good; it goes before the hour (Room_FadeAmbient). rounds below 0 end that.
func fade(to: Vector3, rounds: float, of_sky := false, from := Vector3.INF) -> void:
	var f := []
	if rounds >= 0:
		f = [from if from != Vector3.INF else sky if of_sky else light, to, 0.0, maxf(rounds, 1)]
	# Both setters publish the colour immediately as well as installing a one-round curve.
	if rounds == 0:
		if of_sky:
			sky = to.clamp(Vector3.ZERO, Vector3.ONE)
		else:
			light = to.max(Vector3.ZERO)
	if of_sky:
		_sky_fade = f
	else:
		_fade = f


## Hands colour, sky and fog to the shaders of the rooms and figures. The fog there counts metres, here centimetres, hence 0.01.
func show() -> void:
	RenderingServer.global_shader_parameter_set("light", light)
	RenderingServer.global_shader_parameter_set("fog", sky)
	RenderingServer.global_shader_parameter_set("fog_curve", Vector2(curve.x, curve.y * 0.01))
	RenderingServer.set_default_clear_color(Color(sky.x, sky.y, sky.z))
