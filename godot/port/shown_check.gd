extends SceneTree
## Is every figure shown that the script of an ordinary attack makes? The scripts beside the movements of sets _3_ are read here once more, simply, and each figure they make must be
## a missile, the way of a blade, or a row of battle/shown.json with a figure that can be opened; then every row is played by a fighter and must be gone afterwards.
##   Godot --rendering-driver opengl3 --path godot -s port/shown_check.gd      (without a screen nothing is drawn: --headless checks only the lists)

const BLADE := 4002

var _wrong := 0  # rows that are missing or stay


## Begins with the next picture.
func _init() -> void:
	_go.call_deferred()


## Reads all scripts, then plays all rows.
func _go() -> void:
	var data := ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	var shown: Dictionary = PortKnown.json(data.path_join("battle/shown.json"))
	var sent: Dictionary = PortKnown.json(data.path_join("battle/missiles.json"))["sent"]
	var many := [0, 0, 0]                                # blades, missiles, shown
	for f in DirAccess.get_files_at(data.path_join("battle/moves")):
		if not f.contains("_3_"):
			continue
		var name_ := f.get_basename()
		var moves: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(data.path_join("battle/moves/" + f)))
		for k: String in moves:
			var made := _made_by(moves[k])
			var blades := made.count(BLADE)
			var flying: Array = sent.get(name_, {}).get(k, []).map(func(r: Dictionary) -> int: return int(r["figure"]))
			var seen: Array = shown["sets"].get(name_, {}).get(k, []).map(func(r: Dictionary) -> int: return int(r["figure"]))
			many[0] += blades
			many[1] += flying.size()
			many[2] += seen.size()
			for one: int in flying + seen:
				made.erase(one)
			made = made.filter(func(n: int) -> bool: return n != BLADE)
			if made:
				_wrong += 1
				print("WRONG %s movement %s: nobody shows %s" % [name_, k, made])
	print("%d blades, %d missiles, %d figures only shown" % many)
	if DisplayServer.get_name() != "headless":
		var files := {}
		for s: Dictionary in shown["sets"].values():
			for rows: Array in s.values():
				for r: Dictionary in rows:
					files[str(int(r["file"]))] = files.get(str(int(r["file"])), {})
					files[str(int(r["file"]))][int(r["movement"])] = true
					for n: Array in r["then"]:
						files[str(int(r["file"]))][int(n[1])] = true
		var plays := 0
		for file: String in files:
			var m := PortMark.open(data, Mods.new("", true), file)
			if not m:
				_wrong += 1
				print("WRONG figure of file %s cannot be opened" % file)
				continue
			root.add_child(m)
			for n: int in files[file]:
				plays += 1
				if not m._moves.has(n):
					_wrong += 1
					print("WRONG file %s has no movement %d" % [file, n])
					continue
				m.play(n)
				var rounds := 0
				while not m.over and rounds < 1500:
					m.step()
					m.show_between(1, Basis.IDENTITY)
					rounds += 1
				if not m.over:
					_wrong += 1
					print("WRONG file %s movement %d is still there after %d rounds" % [file, n, rounds])
			m.free()
		print("%d movements of %d files played" % [plays, files.size()])
	print(preload("res://port/verdict.gd").line("shown_check", many[0] + many[1] + many[2], _wrong, "figures"))
	quit(int(_wrong > 0))


## The figures 4001 to 4999 a script makes before its last label, in order.
static func _made_by(w: Array) -> Array:
	var out := []
	var end: int = w[2] if w[2] > 0 and w[2] < w.size() else w.size()
	var i := 3
	while i < end:
		var word := int(w[i])
		var op := word & 255
		if op == 0xf0 and word >> 28 & 7 == 7:
			break
		var n := word >> 8 & 255 if op < 0xf0 else 0
		if op == 0x20 and word >> 16 & 1 and n > 0:
			var who := int(w[i + 1]) & 0xffff
			if who > 4000 and who < 5000:
				out.append(who)
		i += 1 + n
	return out
