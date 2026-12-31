extends SceneTree
## On which level the shadow of a stretched body ends (Shadow_ForLamp 0022ec80), against planes read out of the memory of the original in saved moments:  --headless -s port/shadow_plane_check.gd
## In b8 the light carries the shadow beyond the edge of the ground, so the height of the feet counts; in 3ac, 126, 132 and 139 the place where it lands is lower than the place under the mesh; in a6, 189 and f0 it is not.

const CASES := [      # room, feet, place of the mesh, direction of the sun, radius of the body, height of the ground the original took
	["b8", Vector3(-220.45, -7.57, 1789.8), Vector3(-225.6, -154.6, 1789.4), Vector3(0, 0.767, -0.642), 83.4, -7.57],
	["b8", Vector3(-219.2, -6.96, 1784.5), Vector3(-223.2, -154.6, 1778.0), Vector3(0, 0.767, -0.642), 83.4, -6.96],
	["3ac", Vector3(-139.6, -19.9, 3310.2), Vector3(-152.5, -149.1, 3315.4), Vector3(-0.321, 0.946, 0.036), 79.1, -16.06],
	["126", Vector3(-265.9, -380.3, -1158.9), Vector3(490.2, -573.3, -785.2), Vector3(-0.289, 0.912, -0.291), 82.2, -414.79],
	["132", Vector3(1045.0, 623.3, -3424.0), Vector3(1048.6, 494.1, -3437.3), Vector3(-0.289, 0.924, 0.248), 79.1, 627.52],
	["139", Vector3(20196.4, -549.8, -4881.4), Vector3(20193.2, -705.2, -4885.2), Vector3(-0.358, 0.921, 0.154), 89.0, -539.62],
	["a6", Vector3(113.4, -422.0, -257.5), Vector3(117.0, -569.1, -253.9), Vector3(0, 1, 0), 83.4, -418.41],
	["189", Vector3(-363.0, 3666.3, -1486.0), Vector3(-358.2, 3519.3, -1486.8), Vector3(0, 0.968, -0.252), 82.2, 3665.39],
	["f0", Vector3(2045.0, 610.0, 260.0), Vector3(2046.1, 462.9, 255.5), Vector3(0.051, 0.998, -0.034), 82.2, 609.67],
]


## Asks each room's walking ground as the shadows do, and compares; half a centimetre is allowed, the places above are rounded.
func _initialize() -> void:
	var data := ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	var s := PortShadows.new()
	var wrong := 0
	for c: Array in CASES:
		var info: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(data.path_join("rooms/%s/walk.json" % c[0])))
		s._ground.pieces = PortGround.open(info).pieces
		var got := s._under(c[2], c[3], c[1].y, c[4]).w - PortShadows.BELOW
		var good := absf(got - c[5]) < 0.5
		wrong += int(not good)
		print("%s: ground at %.2f, in the original %.2f%s" % [c[0], got, c[5], "" if good else "  WRONG"])
	var rises := data.path_join("shadow_rises.json")
	if FileAccess.file_exists(rises):
		var r: float = (JSON.parse_string(FileAccess.get_file_as_string(rises)) as Dictionary)["1083_1"].values()[0]
		wrong += int(absf(r - 83.43) > 0.01)
		print("radius of Jack's simple body in his first clothes: %.2f%s" % [r, "" if absf(r - 83.43) <= 0.01 else "  WRONG, should be 83.43"])
	else:
		print("shadow_rises.json is not there: the light's line begins at the mesh itself")
	print("%d WRONG" % wrong)
	s.free()
	OS.kill(OS.get_process_id())
