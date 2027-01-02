class_name PortMark
extends Node3D
## A figure that only shows something: the mark on the ground under the target, the spark of a hit. It has movements as a person has, and its parts change their colour and turn to the camera.
## Figure_Create, Object_FaceCamera and RandomSpin_Update of the game; battle/marks.json of tools/export_fight_show.py. Its particles: mark_sparks.gd.

const NEARLY := 0.4                # drawn that much smaller and nearer, so nothing of the room gets before them; what is nearer than about half a metre is left out (surface.gdshaderinc)
const AWAY := 3.2                  # the camera for flat things stands that far before them (Camera_Flat)
const FLASHES := "Plane16"         # so the sheet is called that fills the picture for a flash behind five titles of volty attacks
const HIGH := 4.48                 # and what it sees there from top to bottom: a hundred points are a metre

static var _all := {}  # file -> movements of the parts and what turns to the camera
static var _dyes := {}  # battle/mark_tones.json: file -> movement -> red, green, blue
## file -> parts that keep their own size, however large what they hang on is made: the ends of the line of a link, the stalk of the stone, the sheet of the curse (their entries in the model files,
## Scene_PlaceObject). Of all figures of effects these are the ones in which something is made larger above such a part.
const KEEP_SIZE := {"2229": ["PosDummy01", "PosDummy02"], "2003": ["stalk01"], "2007": ["DummyPlane01"]}
static var _seen_too := {}  # file -> movement -> parts that are seen though it does not name them, each [its name, names of those whose opacity counts for it too ..]
static var _looked := Basis.IDENTITY   # how the camera of the last picture was turned

var at := Vector3.ZERO             # as the game counts
var heading := 0.0  # radians
var lean := Vector3.ZERO           # round x and z
var large := Vector3.ONE  # scale
var swells: Array = []             # [name of a part, how large it is now (one number or three)]: the ball of a spell that grows (shown.gd), the stone round a petrified one; [] = none
var puts := {}                     # name of a part -> where in the room it is, as the game counts: corners of the box of a link
var puts_before := {}              # the same in the round before, for those that move
var turned := {}                   # name of a part -> how it is turned for good, a Basis in place of what its movement says
const SHEETS := ["miracle_shadow01", "flash01"]      # parts that lie over the whole picture behind the big words
const BROADEST := 16 / 9.0         # width to height they were made for; in a broader window they are stretched
var drifts := {}                   # name of a part -> how far its picture is shifted, in widths and heights: which name of a link is seen
var tilt := Basis.IDENTITY         # turned with a part of somebody instead of by heading and lean
var holds := false                 # at the end of its movement it stays, and its sources go on, until it is told something else
var bare := false                 # no movement was begun: all its parts are seen as its file has them
var clear := 1.0  # how solid it is, 0 to 1
var tone := Vector3.ONE            # on top of its own colours
var own_tone := Vector3.ONE        # the own colour somebody has given all its parts: a movement that names a colour for a part has taken it back (Cmd32_ActorColour, colour 0 of a mesh)
var strength := 1.0                # opacity on top of its own ones; above 1 = brighter than it is made
var _tones := {}  # movement -> colour its script gives the whole figure, its particles too; it stays until another movement gives one
var _dyed := Vector3.ONE  # that of the movement that runs
var over := false  # its movement has ended
var file := ""  # figure and clothes, such as "2171"
var _was := Vector3.INF  # place in the round before
var _before := INF                 # time of its movement in the round before
var _figure: Person  # what is seen
var seen_at: Array[Transform3D] = []      # where its parts are in the room in this picture; [] = it is seen in a view of its own, where no lamp of the room reaches
var lit: Array = []                # its meshes that lamps can reach, made ready while a lamp is on (PortRoomLamps.made_ready); [] = looked up when the first light falls on it
var _moves: PortMoves
var _names: Array = []  # of its nodes
var _turn := {}                    # node -> what it turns to the camera: 1 round x, 2 round y, 4 round z
var _data := ""                     # folder of the game's data
var _set := ""                      # its set of movements
var _parts := {}                   # movement -> node -> solid, colour, clear -> PortTrack
var _always := {}                  # node -> colour, clear -> PortTrack: what goes round and round beside every movement, and wins over it
var _always_long := 0.0            # rounds until it begins again
var _age := 0.0                    # rounds since the figure was made
var _noises := {}  # movement -> noises with their time
var _begun := -1                   # go_along: which movement of the actor it was in the round before
var _time_was := 0.0               # and its time then
var _u := 1.0  # where between the last two rounds it is seen, 0 to 1
var _spin := {}  # node -> a turn of its own
var _own: PortOwn  # what runs round and round beside every movement and wins over it (part 6 of its file, laid over by Actor_LoadModel): pictures that flow, rings that turn; also its tints. null = none
var _stands := false  # the world stands in this round
var _first: PortNodeLook           # how it looked before its first use; null = it is not used again
var _bands: Array[PortBand] = []     # trails its script has begun (command 37)
var _kept := {}                    # part -> "solid", "clear", "colour" -> what the movements before have left it with: a movement only changes what it names (Player_Next puts nothing back)
var _number_was := -1              # the movement of the round before, for the figure of a film
var _sparks: PortMarkSparks  # its particles and sliding pictures; null = none
var _laid := false                 # another movement of its own is laid over it (look_so)
var _own_first: PortOwn            # what it had before that


## file: number of the figure. null = it is not known or has no body; then only its particles are seen, by those who ask for them.
static func open(data: String, mods: Mods, file: String) -> PortMark:
	if not _all and FileAccess.file_exists(data.path_join("battle/marks.json")):
		_all = PortKnown.json(data.path_join("battle/marks.json")).duplicate()
		if FileAccess.file_exists(data.path_join("battle/missile_marks.json")):          # the figures attacks send off, tools/export_missiles.py
			_all.merge(PortKnown.json(data.path_join("battle/missile_marks.json")))
		if FileAccess.file_exists(data.path_join("battle/miracles.json")):               # the figures of miracles, tools/export_miracles.py
			_all.merge(PortKnown.json(data.path_join("battle/miracles.json"))["marks"])
		if FileAccess.file_exists(data.path_join("battle/films.json")):                  # those of the volty attacks, tools/export_volty_films.py
			_all.merge(PortKnown.json(data.path_join("battle/films.json"))["marks"])
		if FileAccess.file_exists(data.path_join("battle/signs.json")):                  # signs at a fighter, tools/export_signs.py
			_all.merge(PortKnown.json(data.path_join("battle/signs.json"))["marks"])
		if FileAccess.file_exists(data.path_join("battle/shown.json")):                  # those attacks only show, tools/export_shown.py
			_all.merge(PortKnown.json(data.path_join("battle/shown.json"))["marks"])
	if not _seen_too:
		var seen := PortKnown.tried(data.path_join("battle/mark_seen.json"))            # tools/export_mark_seen.py
		_seen_too = PortKnown.json(seen) if FileAccess.file_exists(seen) else {none = {}}
	var more := PortKnown.tried(data.path_join("battle/mark_%s.json" % file))      # of tools/export_fight_scenes.py
	if not _all.has(file) and FileAccess.file_exists(more):
		_all[file] = JSON.parse_string(FileAccess.get_file_as_string(more))
	if not _all.has(file) or not FileAccess.file_exists(data.path_join("persons/%s/person.gltf" % file)):      # a figure without a body: only its sparks are seen
		return null
	if not _dyes:
		var path := data.path_join("battle/mark_tones.json")                             # tools/export_used_things.py
		_dyes = PortKnown.json(path) if FileAccess.file_exists(path) else {none = {}}
	var figure := Person.open(data, file, mods)
	if not figure:
		return null
	var m := PortMark.new()
	m.file = file
	for n: String in _dyes.get(file, {}):
		var c: Array = _dyes[file][n]
		m._tones[int(n)] = Vector3(c[0], c[1], c[2])
	m._figure = figure
	m.add_child(m._figure)
	if PortRoomLamps.reach(file):
		m.add_to_group(PortRoomLamps.MARKS)
	m._names = m._figure.info["nodes"]
	m._data = data
	m._set = _all[file].get("set", file + "_5_1")
	for k: String in _all[file]["turn"]:
		m._turn[int(k)] = int(_all[file]["turn"][k])
	m._stand_up()
	for n: String in _all[file]["moves"]:
		var one: Dictionary = _all[file]["moves"][n]
		m._noises[int(n)] = one["noises"]
		var parts := {}
		for node: String in one["parts"]:
			var tracks := {}
			for what: String in one["parts"][node]:
				tracks[what] = PortTrack.open(one["parts"][node][what])
			parts[m._names.find(node)] = tracks
		for node: Array in _seen_too.get(file, {}).get(n, []):       # it does not name them, but nothing hides them; behind the name those they hang on that may
			parts[m._names.find(node[0])] = {under = node.slice(1).map(func(x: String) -> int: return m._names.find(x))} if node.size() > 1 else {}
		m._parts[int(n)] = parts
	m._own = PortOwn.open(data, file, m._figure)
	m._sparks = PortMarkSparks.open(data, mods, file)
	if m._sparks:
		m.add_child(m._sparks)
	PortGlow.add_figure(data, file, m._figure, m._sparks.particles if m._sparks else null)
	var always: Variant = _all[file].get("always")
	if always:
		m._always_long = always["length"]
		for node: String in always["parts"]:
			var tracks := {}
			for what: String in always["parts"][node]:
				tracks[what] = PortTrack.open(always["parts"][node][what])
			m._always[m._names.find(node)] = tracks
	if PortRoomLamps.shines and PortRoomLamps.reach(file):
		m.lit = PortRoomLamps.made_ready(m._figure)
	return m


## Its movements, before the first of them begins.
func _stand_up() -> void:
	_moves = PortMoves.open(_data, file)
	_moves.add(_data, 0, _set)
	_keep_upright()


## Notes how it looks before its first use, for as_new().
func remember() -> void:
	_first = PortNodeLook.of(self)


## Can as_new() undo everything? Yes, if it was noted: also what films and sliding pictures wrote into materials of its own (node_look.gd), and those begin anew with _own.
func reusable() -> bool:
	return _first != null


## As it was built: for its next use somewhere else, by anybody. mark_store_check.gd holds it against a new one.
func as_new() -> void:
	end_trails()
	begin_new()
	_begun = -1
	_time_was = 0.0
	_stands = false
	_u = 1.0
	at = Vector3.ZERO
	_stand_up()
	_figure.stands_again()
	_first.put_back()
	PortRoomLamps.forget(lit)
	seen_at.clear()
	if _sparks:
		_sparks.as_new()
	if _own:
		_own = PortOwn.open(_data, file, _figure)


## Begins movement n; glide: rounds from the pose before.
func play(n: int, glide := 0.0) -> void:
	_keep(_number(), _moves.time)
	bare = false
	_moves.begin(n, glide)
	_dyed = _tones.get(n, _dyed)
	_before = INF
	_moves.pose()
	if _sparks and (over or not visible):                      # it was gone in between
		_sparks.begin()
	over = false


## How whoever makes it wants it to look (battle/looks.json): a colour of its own, one that is multiplied with it, and a movement of its own that is laid over the one that runs, once
## (Player_StartSecond); most of those only colour it. laid: all such movements of this file.
func look_so(look: Dictionary, laid: Dictionary) -> void:
	if look.has("own"):
		own_tone = Vector3(look["own"][0], look["own"][1], look["own"][2])
	if look.has("extra"):
		tone = Vector3(look["extra"][0], look["extra"][1], look["extra"][2])
		strength = look["extra"][3]
	var over_: Array = laid.get(str(int(look.get("over", 0))), [])
	if over_:
		if not _laid:
			_own_first = _own
			_own = PortOwn.over_all(_own, _figure)
			_laid = true
		_own.change(over_, true)


## Without that look again.
func _look_as_made() -> void:
	own_tone = Vector3.ONE
	strength = 1.0
	if _laid:
		_own = _own_first
		_own_first = null
		_laid = false


## No movement at all, until the next one begins: every part is seen. Only for figures none of whose parts the file itself hides.
func unmoved() -> void:
	bare = true
	_moves.rest()
	_moves.pose()


## How large a part is as the figure's file has it.
func made_large(name_: String) -> Vector3:
	var i := _names.find(name_)
	return _moves.made_size(i) if i >= 0 else Vector3.ONE


## The values of the source of particles at node n, to be changed until the figure begins anew; {} = there is none.
func source(n: int) -> Dictionary:
	return _sparks.particles.sources[n].row if _sparks and _sparks.particles and _sparks.particles.sources.has(n) else {}


## The particles of node n are born so many times as large as its movement says. Only for sources whose size the movement does say.
func stretch(n: int, by: float) -> void:
	if _sparks:
		_sparks.stretched[n] = by


## The four parts called for it get a turn of their own, so that no two sparks look alike.
func spin() -> void:
	for n in range(1, 5):
		var i := _names.find("RandomRotate%02d" % n)
		if i >= 0:
			_spin[i] = randf() * TAU


## Its movement stands at this time: a figure that shows a number by it. What runs beside every movement goes on.
func stand_at(time: float) -> void:
	_was = at
	_before = _moves.time
	_moves.time = time
	_moves.pose()
	if _own:
		_own.step(_moves)


## [set, number, loudness] each of what is to be heard in this round.
func step(again := false) -> Array:
	_stands = false
	var before := _moves.time
	_was = at
	_before = before
	_moves.step()
	_age += 1
	if _moves.ended:
		if again:
			_moves.time = 0
			_before = 0
			_moves.ended = false
		elif holds:
			_moves.time -= _moves.over()
		elif not _sparks or not _sparks.alive():                 # it stays until its last particle is gone (Figure_Create)
			over = true
		else:
			_moves.time -= _moves.over()                          # meanwhile it stands at the end of its movement
	_moves.pose()
	if _own:
		_own.step(_moves)
	_swell()
	if _sparks:
		_moves.size[0] = large
		_sparks.step(_number(), _moves.time, _sources(), holds or not _moves.ended)
	_trails_on()
	return _noises.get(_number(), []).filter(func(n: Array) -> bool: return n[0] < _moves.time and n[0] >= before).map(func(n: Array) -> Array: return n.slice(1))


## The movement that runs, as its file counts; an actor may have it in another place of his sets. -1 = none.
func _number() -> int:
	return -1 if bare else _moves.now % PortMoves.SET


## One round of a figure that is an actor of a script (film.gd): place, movement, size and colours are his, only the picture is made here. Comes behind his note().
## jumped: he was not there in the round before.
func go_along(a: PortActor, jumped: bool) -> void:
	_stands = false
	if jumped:
		_was = Vector3.INF
		_before = INF
	else:
		_was = at
		_before = _time_was if _begun == a.moves.begun else INF
	if _begun != a.moves.begun:
		_keep(_number_was, _time_was)
	_begun = a.moves.begun
	_time_was = a.moves.time
	_moves = a.moves
	_number_was = _number()
	_keep_upright()
	var here := a._is[0]
	at = Vector3(here.origin.x, -here.origin.y, -here.origin.z) * 100
	var turned := here.basis.orthonormalized().get_euler()
	heading = -turned.y
	lean = Vector3(turned.x, 0, turned.z)
	clear = a.clear
	if a.paint:
		large = a.paint.sizes.get(0, Vector3.ONE)
		var c := a.paint.tone(-1)
		tone = Vector3(c.x, c.y, c.z)
	_age += 1
	if _own:
		_own.step(_moves)
	if _sparks:
		_moves.size[0] = large
		_sparks.step(_number(), _moves.time, _sources(), holds or not _moves.ended)
	_trails_on()


## A trail between two of its parts from now on (Trail_BeginOnNodes). words: what follows the names in the command. false = a part or its picture is missing.
func trail(data: String, mods: Mods, number: int, from: String, to: String, words: PackedInt64Array, at := 0.0, solid: Variant = null) -> bool:
	var t := PortBand.open(data, mods, words) if from in _names and to in _names else null
	if not t:
		return false
	t.number = number
	t.waits = at
	t.a = _names.find(from)
	t.b = _names.find(to)
	add_child(t)
	_bands.append(t)
	if solid != null:                                    # Cmd32_ActorColour, opacity of the whole part
		_kept.get_or_add(t.a, {})["solid"] = float(solid)
	return true


## Another movement begins: what was to begin later in the last one does not come any more.
func drop_waiting() -> void:
	for t: PortBand in _bands.duplicate():
		if t.waits > 0:
			_bands.erase(t)
			t.queue_free()


## Its trails get the places of their parts in this round.
func _trails_on() -> void:
	if not _bands:
		return
	var places := _matrices(at)
	for t in _bands:
		if t.waits <= _moves.time:
			t.waits = 0.0
			t.step(places, _solid(t.a))


## Takes away the trails with this number, -1 = all.
func end_trails(number := -1) -> void:
	for t: PortBand in _bands.duplicate():
		if number < 0 or t.number == number:
			_bands.erase(t)
			t.queue_free()


## A movement ends at this time: its parts keep how they look now, also in the middle of a glide.
func _keep(number: int, time: float) -> void:
	var rows: Dictionary = _parts.get(number, {})
	for i: int in rows:
		for what: String in ["solid", "clear", "colour"]:
			if rows[i].has(what):
				_kept.get_or_add(i, {})[what] = _value(i, rows[i][what], what, maxf(time, 0), time)


## What a track says at a time. In a glide it goes from what the part had to the first key, as places and turns do (Motion_GlideFromHere 00229b90). clock: that of the movement, below 0 in a glide.
func _value(i: int, t: PortTrack, what: String, time: float, clock: float) -> Variant:
	if clock >= 0 or _moves._glide <= 0:
		return t.place(time) if what == "colour" else t.number(time)
	var u := clampf(1 + clock / _moves._glide, 0, 1)
	var had: Dictionary = _kept.get(i, {})
	return t.place_in(had.get(what, Vector3.ONE), u) if what == "colour" else t.number_in(had.get(what, 1.0), u)


## A value of part i: what the movement says now, else what those before have left, else the usual one.
func _look(i: int, one: Dictionary, what: String, time: float, usual: float) -> float:
	return _value(i, one[what], what, time, _moves.time) if one.has(what) else float(_kept.get(i, {}).get(what, usual))


## The same for its colour.
func _colour_of(i: int, one: Dictionary, time: float) -> Vector3:
	return _value(i, one["colour"], "colour", time, _moves.time) if one.has("colour") else _kept.get(i, {}).get("colour", Vector3.ONE)


## How solid the running movement makes part i, 0 to 1; what it does not name is as its own script has made it, and else not seen.
func _solid(i: int) -> float:
	var one: Dictionary = _parts.get(_number(), {}).get(i, {})
	var time := maxf(_moves.time, 0)
	return _look(i, one, "solid", time, 0.0) * _look(i, one, "clear", time, 1.0) * clear


## It is taken again for another actor: nothing of the last one is left.
func begin_anew() -> void:
	tone = Vector3.ONE
	_look_as_made()
	large = Vector3.ONE
	clear = 1.0
	_age = 0
	_kept = {}
	_begun = -1
	_number_was = -1
	end_trails()
	if _sparks:
		_sparks.begin()


## Is its movement still on the way to its end? One that it does not have is over.
func runs() -> bool:
	return _moves.has(_moves.now) and not _moves.ended


## Has it particles that are still seen?
func sparkles() -> bool:
	return _sparks != null and _sparks.alive()


## In a view of its own before the camera, whatever that looks at: `before` is where its room begins.
func show_before(before: Transform3D) -> void:
	_moves.size[0] = large
	_paint(_matrices(at), before)


## The world stands in this round: the pictures in between do too.
func rest() -> void:
	_stands = true
	_was = at
	_before = _moves.time


## Where the room of flat things begins, for show_before and show_between: seen through their own lens (Camera_Flat) and laid so close before the camera of the room that nothing gets before them.
static func flat_room(eye: Camera3D) -> Transform3D:
	var size := eye.get_viewport().get_visible_rect().size
	var wide := tan(deg_to_rad(eye.fov) / 2) * AWAY / (HIGH / 2)      # the camera of the room has another lens
	if eye.keep_aspect == Camera3D.KEEP_WIDTH:
		wide *= size.y / size.x
	return eye.global_transform * Transform3D(Basis.from_scale(Vector3(wide, wide / PortFraming.tall(eye), 1) * NEARLY), Vector3(0, 0, -AWAY * NEARLY))


## Is it one of the big words that have a view of their own, whatever the camera does? The titles of the volty attacks all have a part of this name, no other figure has.
func is_title() -> bool:
	return _moves.numbered("logoback") >= 0


## The sheets behind such a title are made to fill a picture of 4:3, 6 units broad; one of 16:9 sees 8. The original stretches the whole title over a wide picture;
## here the letters keep their shape and only these sheets are stretched, so no edge of them is seen.
func _stretched(places: Array[Transform3D]) -> void:
	var view := get_viewport().get_visible_rect().size
	var broad := Transform3D(Basis.from_scale(Vector3(maxf(view.x / view.y / (4.0 / 3), 1), 1, 1)))
	for i in places.size():
		if str(_names[i]).begins_with("logoback") or _names[i] == FLASHES:
			places[i] = broad * places[i]


## between the last two rounds. eye: how the camera is turned; before: where its room begins (flat_room), if it has a view of its own
func show_between(u: float, eye: Basis, before := Transform3D.IDENTITY) -> void:
	var here := at if not _was.is_finite() or _was.distance_to(at) > 100 else _was.lerp(at, u)
	var now := _moves.time
	if _before < now and u < 1:
		_moves.time = lerpf(_before, now, u)
		_moves.pose()
	_u = 1.0 if _stands else u
	if _own:
		_own.lay(_moves, _own.between(_u))
	_swell()
	_moves.size[0] = large
	_looked = eye
	var places := _matrices(here)
	var shifts := {}
	if _sparks:
		if _sparks.particles:
			_sparks.particles.show_between(1.0 if _stands else u)
			_sparks.particles.transform = before
		shifts = _sparks.shifts(_number(), _moves.time)
		for i: int in shifts:
			_figure.slides(i, shifts[i], &"drift")
	for n: String in drifts:
		_figure.slides(_names.find(n), drifts[n], &"drift")
	_paint(places, before, shifts)               # after the pictures of the movement have slid: what always runs has the last word
	_moves.time = now


## Gives the part that grows its size of now.
func _swell() -> void:
	var i := _names.find(swells[0]) if swells else -1
	if i >= 0:
		_moves.size[i] = swells[1] if swells[1] is Vector3 else Vector3.ONE * float(swells[1])


## The whole figure turned with a part of somebody else, about its own place.
func _hung(here: Vector3) -> Transform3D:
	if tilt == Basis.IDENTITY:
		return Transform3D.IDENTITY
	var o := Vector3(here.x, -here.y, -here.z) * 0.01
	return Transform3D(tilt, o - tilt * o)


## [place of a part, that of what it hangs on], in the room as the game counts; [] = there is no such part.
func part_and_parent(name_: String) -> Array[Vector3]:
	var i := _names.find(name_)
	if i <= 0:
		return []
	var now := _moves.matrices(at, heading, lean, _hung(at), large)
	return [PortBlows._back(now[i].origin), PortBlows._back(now[_moves.parent[i]].origin)]


## Parts that have a place of their own in the room are put there under whatever they hang on. here: of the figure.
func _put(here: Vector3) -> void:
	if not puts:
		return
	var now := _moves.matrices(here, heading, lean, _hung(here), large)
	for n: String in puts:
		var i := _names.find(n)
		if i > 0:
			var p: Vector3 = puts[n] if not puts_before.has(n) else puts_before[n].lerp(puts[n], _u)
			var o := now[_moves.parent[i]].affine_inverse() * (Vector3(p.x, -p.y, -p.z) * 0.01) * 100
			_moves.place[i] = Vector3(o.x, -o.y, -o.z)


## As good as new, for its next use somewhere else. The original makes a figure of its own each time (Figure_Create, Ailment_Show): nothing of the last use may be seen.
func begin_new() -> void:
	visible = true
	over = false
	holds = false
	bare = false
	clear = 1.0
	tone = Vector3.ONE
	_look_as_made()
	large = Vector3.ONE
	lean = Vector3.ZERO
	heading = 0.0
	tilt = Basis.IDENTITY
	puts = {}
	puts_before = {}
	turned = {}
	swells = []
	drifts = {}
	_kept = {}
	end_trails()
	_was = Vector3.INF
	_before = INF
	_moves.rest()                                        # its parts as the file has them: what the next movement does not name would keep the size and turn of the last one
	_keep_upright()
	_moves.time = 0
	_moves.ended = false
	_moves.speed = 1.0
	_dyed = Vector3.ONE
	_spin.clear()
	_age = 0
	PortFigureOrder.made_again(_figure._turns)
	if _own:
		_own.at(0)                                       # what turns by itself begins anew too
	if _sparks:
		_sparks.begin()


## Tells the movements which parts keep their size, and which the axes of the room: those a part hangs on that turns to the camera, if they hang on something themselves (CounterTurn_AddModel).
func _keep_upright() -> void:
	for n: String in KEEP_SIZE.get(file, []):
		_moves.own_size[_names.find(n)] = true
	for i: int in _turn:
		var on := _moves.parent[i] if i < _moves.parent.size() else -1
		if on >= 0 and _moves.parent[on] >= 0:
			_moves.upright[on] = true


## Where all parts are in the room when the figure stands at `here` (centimetres of the game), with those turned that heed the camera.
## Object_FaceCamera gives such a part the angles of the camera as its OWN turn, and what hangs on it goes along. Most hang on a part that keeps
## the axes of the room (PortMoves.upright), so they look straight at the camera; one that hangs on the root is turned further by the heading of the figure.
func _matrices(here: Vector3) -> Array[Transform3D]:
	_put(here)
	var before := {}                       # node -> its turn by the movement, put back afterwards
	for i: int in _turn.keys() + _spin.keys():
		if i >= _moves.turn.size() or before.has(i):
			continue
		before[i] = _moves.turn[i]
		var t := _moves.turn[i]
		var own := Basis(Quaternion(-t.x, t.y, t.z, t.w).normalized()).get_euler()
		own.z += _spin.get(i, 0.0)
		var bits: int = _turn.get(i, 0)
		var q := Basis.from_euler(PortFacing.towards(own, _looked.get_euler(), bits) if bits else own).get_rotation_quaternion()
		_moves.turn[i] = Quaternion(-q.x, q.y, q.z, q.w)
	for n: String in turned:
		var i := _names.find(n)
		if i > 0:
			if not before.has(i):
				before[i] = _moves.turn[i]
			var q: Quaternion = turned[n].get_rotation_quaternion()
			_moves.turn[i] = Quaternion(-q.x, q.y, q.z, q.w)
	var out := _moves.matrices(here, heading, lean, _hung(here), large)
	for i: int in before:
		_moves.turn[i] = before[i]
	return out


## node with a source of particles -> where it is in the room now. What hangs on a part that turns to the camera turns with it.
func _sources() -> Dictionary:
	var out := {}
	var places := _matrices(at)
	for n: int in _sparks.nodes():
		out[n] = places[n]
	return out


## Places the figure and colours its parts by the movement; what the movement does not name is not seen. moved: nodes whose picture the movement lets drift.
func _paint(places: Array[Transform3D], before: Transform3D, moved := {}) -> void:
	if is_title() and is_inside_tree():
		_stretched(places)
	elif before != Transform3D.IDENTITY and is_inside_tree():      # in the room of flat things
		var by := get_viewport().get_visible_rect().size.aspect() / BROADEST
		for n: String in SHEETS if by > 1 else []:
			var i := _names.find(n)
			if i >= 0:
				places[i] = places[i] * Transform3D(Basis.from_scale(Vector3(by, 1, 1)), Vector3.ZERO)
	if before == Transform3D.IDENTITY and not is_title():
		seen_at = places.duplicate()
	else:
		seen_at.clear()
	for i in places.size():
		places[i] = before * places[i]
	_figure.stand(places)
	if _moves.strengths:
		_moves.show_faces(_figure, null)
	var tints := PackedByteArray()
	tints.resize(places.size() * 4)
	var time := maxf(_moves.time, 0)
	var always := _own.look(_moves, _u, _parts.get(_number(), {}), moved) if _own else {}
	var rows: Dictionary = _parts.get(_number(), {})
	if bare:
		for i: int in _figure._meshes:
			rows[i] = {}
	var more := _kept.keys().filter(func(i: int) -> bool: return _kept[i].has("solid") and not rows.has(i))
	if more:                                                 # one before has made them solid, and this one does not name them
		rows = rows.duplicate()
		for i: int in more:
			rows[i] = {}
	for i: int in rows:                                      # what no movement so far has named is not seen, but for those of mark_seen.json
		var one: Dictionary = rows[i]
		if i < 0:
			continue
		var here: Dictionary = always.get(i, {})
		var c := _colour_of(i, one, time)
		c = here.get("colour", PortPartSlides.put(PortPartSlides.of(_data, _set, str(_number()), str(_names[i])), time, _figure, i, c)) * tone * _dyed
		if not here.has("colour") and not one.has("colour") and not _kept.get(i, {}).has("colour"):
			c *= own_tone
		var opacity: float = PortPaint.there(here.get("solid", _look(i, one, "solid", time, 1.0))) * here.get("clear", _look(i, one, "clear", time, 1.0)) * clear
		if _always.has(i):
			opacity = PortPaint.there(_look(i, one, "solid", time, 1.0)) * _always[i]["clear"].number(fmod(_age, _always_long)) * clear
		for k: int in one.get("under", []):
			opacity *= PortPaint.there(_look(k, rows.get(k, {}), "solid", time, 1.0))
		opacity *= strength
		if _own:
			var w := _own.tinted(i, Vector4(c.x, c.y, c.z, opacity))
			c = Vector3(w.x, w.y, w.z)
			opacity = w.w
		for k in 3:
			tints[i * 4 + k] = clampi(int(c[k] * 64), 0, 255)
		tints[i * 4 + 3] = clampi(int(opacity * 64), 0, 255)
	if _sparks and _sparks.particles:                         # a colour or opacity of the whole figure is also that of its particles (ObjectFade_ColourOfNode)
		var all := tone * _dyed * own_tone
		_sparks.particles.colour(Color(all.x, all.y, all.z, clear * strength))
	for i: int in _figure._meshes:
		Room.tint(_figure._meshes[i], tints, i)
