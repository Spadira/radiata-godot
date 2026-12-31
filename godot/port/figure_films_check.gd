extends SceneTree
## Films on figures that go with their movements (figure_films.gd): every figure of data/orders/figure_films.json plays every movement that names one.
## In each round the picture seen has to be the one a slow count through the film gives; every film needs surfaces of its own; and with the hooks taken out ("without") nothing may move.
## godot --headless --path godot -s port/figure_films_check.gd

var _bad := 0
var _seen := 0  # pictures compared


## The tree has to stand first; then _run().
func _initialize() -> void:
	_run.call_deferred()


## Counts and prints what is wrong.
func _say(right: bool, words: String) -> void:
	if not right:
		_bad += 1
		if _bad < 30:
			print("WRONG  ", words)


## The picture at time t (whole rounds) of a film that goes round and round, stays or comes back, counted round by round.
static func _slow(steps: Array, way: int, t: int) -> int:
	var frames := []
	for i in steps.size():
		for k in int(steps[i][0]):
			frames.append(i)
	if way == 1:
		var back := frames.duplicate()
		back.reverse()
		frames += back
	if way == 2:
		return frames[mini(t, frames.size() - 1)]
	return frames[t % frames.size()]


## Every figure with films: is each film on a surface of its own, and does it change in every movement that names it? "without": the films are not moved, to see that the check finds it.
func _run() -> void:
	var data := ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	var all: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(data.path_join("orders/figure_films.json")))
	var without := "without" in OS.get_cmdline_user_args()
	for file: String in all.films:
		var figure := Person.open(data, file, Mods.new("", false))
		root.add_child(figure)
		var own := PortOwn.open(data, file, figure)
		var films := own.films if own else null
		if not films:
			_say(all.films[file].values().all(func(v: Array) -> bool: return v[6]), "%s: its films are not found" % file)
			print("%s: the face moves its films" % file)
			figure.free()
			continue
		var taken := {}
		for n: String in films._films:
			var m: PortPictures.Moving = films._films[n]
			for on: Array in m.on:
				_say(not on.is_empty(), "%s %s: no surface shows it" % [file, n])
				for how: ShaderMaterial in on:
					_say(not taken.has(how), "%s %s: shares a surface with %s" % [file, n, taken.get(how, "")])
					taken[how] = n
		var number := file.get_slice("_", 0)
		var moves := PortMoves.open(data, file)
		var changes := 0
		var last := {}  # film -> the picture seen in the round before
		var played := 0
		for set_name: String in all.sets:
			if set_name.get_slice("_", 0) != number or not "_" in set_name or set_name.get_slice("_", 1) == "6" or not moves.add(data, 7, set_name):
				continue
			for k: String in all.sets[set_name]:
				if not moves.moves.has(7 * PortMoves.SET + int(k)):
					continue
				played += 1
				moves.begin(7 * PortMoves.SET + int(k), 0.0)
				var rounds := mini(int(moves.moves[moves.now].length), 400)
				for r in rounds:
					moves.step()
					moves.pose()
					if not without:
						own.step(moves)
					for n: String in films._films:
						var named: Dictionary = films._own if films._own.has(n) else films._tracks.get("%s/%s" % [set_name, k], {})
						if not named.has(n):
							continue
						var t: float = films._time if films._own.has(n) else maxf(moves.time, 0)
						var at := roundi(named[n].number(t)) if named[n] else int(t)
						var m: PortPictures.Moving = films._films[n]
						var steps: Array = all.films[file][n][4]
						var want: String = steps[_slow(steps, int(all.films[file][n][2]), at)][1][0]
						var shown: Texture2D = m.on[0][0].get_shader_parameter("picture")
						_seen += 1
						_say(steps[m.now.x][1][0] == want and (Room.bare or shown and shown == PortPictures._picture(data, want, null)), "%s %s, movement %s of %s at %.1f: another picture" % [file, n, k, set_name, t])
						if r and steps[m.now.x][1][0] != last.get(n, ""):
							changes += 1
						last[n] = steps[m.now.x][1][0]
		print("%s: %d films, %d movements, %d changes of picture" % [file, films._films.size(), played, changes])
		_say(changes > 0 or not played, "%s: nothing changes" % file)
		figure.free()
	print(preload("res://port/verdict.gd").line("figure_films_check", _seen, _bad, "pictures"))
	OS.kill(OS.get_process_id())
