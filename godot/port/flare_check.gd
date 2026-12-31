extends SceneTree
## A part of the lens flare that reaches past what the drawing unit of the console can number is left out as a whole (FlareDisc_Draw, FlareRing_Draw, FlarePolygon_Draw, FlareRays_Draw):
##   godot --headless -s port/flare_check.gd
## Each kind twice, just inside of the edge and just outside. flare.gd draws it for the port (lens_flare.gd) and for the window beside the running original.

const Flare := preload("res://flare.gd")
const REACH := 100.0               # of each part, points

var wrong := 0                     # how many tests failed


## Begins once the tree stands.
func _init() -> void:
	_run.call_deferred()


## Goes through the four kinds.
func _run() -> void:
	for kind in 4:
		for side in 4:
			var way: Vector2 = [Vector2.LEFT, Vector2.RIGHT, Vector2.UP, Vector2.DOWN][side]
			var most := 2048.0 if side in [0, 2] else 2047.0
			var seen := []
			for more in [-1.0, 1.0]:
				seen.append(_corners(kind, Vector2(288, 208) + way * (most - REACH + more)) > 0)
			wrong += int(seen != [true, false])
			print("%s kind %d towards %s: inside drawn %s, outside drawn %s" % ["ok   " if seen == [true, false] else "WRONG", kind, way, seen[0], seen[1]])
	print("%d WRONG" % wrong)
	quit(int(wrong > 0))


## How many corners a part of this kind has when its middle lies there, in points of the picture. Every one reaches REACH points in all.
func _corners(kind: int, at: Vector2) -> int:
	var b := PackedByteArray()
	b.resize(48 + 68)
	b.encode_float(0, 1)                                 # +10 opacity
	var parts: Array = [[0x18, 0x1c], [0x28, 0x2c, 0x30, 0x34, 0x38], [], [0x24, 0x28, 0x2c]][kind]
	for k: int in parts:
		b.encode_float(k - 16, REACH / parts.size())
	if kind == 0 or kind == 2:
		b.encode_u32(0x10, 5 if kind == 0 else 1)        # +20 corners, or points of a ray
	b.encode_float(52, REACH)                            # length of the one ray
	b.encode_float(84, REACH / 2)                        # its notch
	var f := Flare.new()
	f._b = b
	f._part(kind, 1 if kind == 2 else 0, 0, at, 1, 0, 1)
	var many: int = f._at.size()
	f.free()
	return many
