class_name PortSight
extends RefCounted
## Who is out of the picture: SightWatch_Update of the game. Of whoever is, the game leaves out Steps_Update: his feet make no noise and leave no dust, he lands without a thud and falls into water without a splash.
## The game asks it of every mesh by the ball round it (Models_CullAll); here one ball round the middle of the body is asked,
## as wide as he is high: so the steps of three scenes are heard and left out as in a recording of the original, 46 of 48.

const CM := 0.01                   # metres in a centimetre

var view: Array = []               # the picture of the round before: eye, what it looks at (metres), tangent of half its width, how it is turned; [] = none yet
var shape := 4.0 / 3.0             # its width to its height
var _away := {}                    # actor -> true, those out of it


## Another room: everybody counts as seen.
func clear() -> void:
	view = []
	_away.clear()


## Was he out of the picture when he was last asked about?
func was_out(w: PortJack) -> bool:
	return _away.has(w)


## Is he out of the picture? body: his shape (bodies.json).
func misses(w: PortJack, body: Dictionary) -> bool:
	if view and _outside(w.at, body):
		_away[w] = true
		return true
	_away.erase(w)
	return false


## Does the ball round a body at this place (cm, y downwards) lie wholly outside the picture?
func _outside(at: Vector3, body: Dictionary) -> bool:
	var half: float = body.get("high", 170.0) / 2
	var large := maxf(half * 2, Vector2(body.get("wide", 0.0), body.get("deep", 0.0)).length()) * CM
	var eye: Vector3 = view[0]
	var ahead: Vector3 = (view[1] - eye + Vector3(0.0001, 0, 0)).normalized()
	var turned := Basis.looking_at(ahead).rotated(ahead, -float(view[3]))
	var to := turned.inverse() * (Vector3(at.x, half - at.y, -at.z) * CM - eye)
	var side := Vector2(1, view[2]).normalized()         # cosine and sine of half the width of the picture
	var up := Vector2(1, view[2] / shape).normalized()   # and of its height
	return -to.z < -large or absf(to.x) * side.x + to.z * side.y > large or absf(to.y) * up.x + to.z * up.y > large
