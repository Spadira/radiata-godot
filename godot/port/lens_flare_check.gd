extends SceneTree
## The lamp in the lens (lens_flare.gd): which rooms have one, and whether the numbers flare.gd takes are those of the file. Headless:  -s port/lens_flare_check.gd

var _wrong := 0


## One room without a lamp in the lens, then the two that have one: their packet is read again piece by piece, as flare.gd reads it, and laid beside the numbers of flares.json.
func _initialize() -> void:
	var data := ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	_close_at_zero()
	if not FileAccess.file_exists(data.path_join("flares.json")):
		print("no flares.json: nothing else to check")
		print("lens_flare_check: %d WRONG" % _wrong)
		quit(int(_wrong > 0))
		return
	_is("a room without one", PortLensFlare.open(data, "a3"), null)
	for id: String in ["186", "187"]:
		var f := PortLensFlare.open(data, id)
		var b := f._parts
		var o := 0
		var kinds := {}
		for e: Array in f._head["elements"]:
			var kind := b.decode_u32(o)
			var rays := b.decode_u32(o + 8)
			kinds[kind] = kinds.get(kind, 0) + 1
			if not is_equal_approx(b.decode_float(o + 4), e[1]) or not is_equal_approx(b.decode_float(o + 12), e[2]) or b.decode_u32(o + 16) != int(e[3]):
				_is("%s: head of an element" % id, [b.decode_float(o + 4), b.decode_float(o + 12), b.decode_u32(o + 16)], e.slice(1, 4))
			for i in rays:
				var ray := o + 60 + 68 * i
				var length := b.decode_float(ray + 4)
				if length < e[7] or length > e[8] + e[9]:
					_is("%s: length of ray %d" % [id, i], length, [e[7], e[8] + e[9]])
			o += 60 + 68 * rays
		_is(id + ": length of the packet", o, b.size())
		_is(id + ": polygons, rings, rays, discs", [kinds.get(0), kinds.get(1), kinds.get(2), kinds.get(3)], [9, 2, 1, 4])
		f.free()
	print("lens_flare_check: %d WRONG" % _wrong)
	quit(int(_wrong > 0))


## Two rays may lie close together only where the angles begin anew: in 2000 pairs that happens some sixty times, and nearly never anywhere else.
func _close_at_zero() -> void:
	seed(3)
	var across := 0
	var elsewhere := 0
	for i in 2000:
		var b := PortLensFlare._rays([3, 0, 0, 0, 0, 2, 0, 1, 1, 0, 1, 1, 0, 0.0])
		var one := b.decode_float(0)
		var other := b.decode_float(68)
		if absf(angle_difference(one, other)) < PI / 2 - 0.001:
			if absf(one - other) > PI:
				across += 1
			else:
				elsewhere += 1
	print("rays closer than a quarter turn: %d across 0, %d elsewhere" % [across, elsewhere])
	_is("some lie close across 0", across > 30, true)
	_is("and hardly any elsewhere", elsewhere < 10, true)


## One line of the result; counts the wrong ones.
func _is(what: String, here: Variant, there: Variant) -> void:
	_wrong += int(here != there)
	print("%s  %s: %s%s" % ["right" if here == there else "WRONG", what, here, "" if here == there else ", should be %s" % [there]])
