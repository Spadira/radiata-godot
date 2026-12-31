class_name PortLeadShow
extends Control
## The two signs of the playtest over a fight: the ring round somebody whose spell grows, and the green arrow over the one a healing is meant for (player_charge.cpp).

const RING := 30.0                 # in a picture 448 lines high
const LINES := 448.0  # height the numbers here are counted in
const LOW := Color8(120, 190, 255)  # the ring while the spell grows
const FULL := Color8(255, 214, 90)  # and when it has grown fully
const ARROW := Color8(90, 235, 110)  # colour of the arrow

var _played: PortPlayed  # says what is to be shown (played.gd)
var _camera: Camera3D  # of the fight
var _u := 0.0  # how much of the round is over


## For this way of being led.
static func over(played: PortPlayed) -> PortLeadShow:
	var s := PortLeadShow.new()
	s._played = played
	s.mouse_filter = MOUSE_FILTER_IGNORE
	s.set_anchors_preset(PRESET_FULL_RECT)
	return s


## Every picture; draws only when there is a ring or an arrow.
func show_between(u: float, camera: Camera3D) -> void:
	_u = u
	_camera = camera
	visible = _played.arrow() != null or _played.ring() >= 0
	if visible:
		queue_redraw()


## Where somebody is in the picture, so far over his feet; INF = behind the eye.
func _place(a: PortFighter, above: float) -> Vector2:
	if not a._is:
		return Vector2.INF
	var p := a._was[0].origin.lerp(a._is[0].origin, _u) + Vector3(0, above * 0.01, 0)
	return Vector2.INF if _camera.is_position_behind(p) else PortFraming.seen_at(_camera, p)


## The ring fills from above, clockwise; the arrow stays inside the picture also when the one it means is outside.
func _draw() -> void:
	if not _camera:
		return
	var one := size.y / LINES
	var full := _played.ring()
	var at := _place(_played._c.me, PortPlayed.ROUND) if full >= 0 else Vector2.INF
	if at.is_finite():
		draw_arc(at, RING * one, 0, TAU, 48, Color(0, 0, 0, 0.45), 6 * one, true)
		draw_arc(at, RING * one, -PI / 2, -PI / 2 + TAU * full, 48, FULL if full >= 1 else LOW + Color8(int(90 * full), 0, 0, 0), 4 * one, true)
	var whom := _played.arrow()
	at = _place(whom, PortPlayed.ABOVE) if whom else Vector2.INF
	if at.is_finite():
		at = at.clamp(size * Vector2(0.03, 0.08), size * 0.97)
		var tip := PackedVector2Array([Vector2(0, 0), Vector2(-11, -13), Vector2(-4.5, -13), Vector2(-4.5, -26), Vector2(4.5, -26), Vector2(4.5, -13), Vector2(11, -13)])
		for i in tip.size():
			tip[i] = at + tip[i] * one
		draw_colored_polygon(tip, ARROW)
		tip.append(tip[0])
		draw_polyline(tip, Color(0, 0.15, 0, 0.9), 1.5 * one, true)
