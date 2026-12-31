class_name PortFilm
extends PortPeople
## The film of a volty attack: a script of kind 2 in the file of the one who strikes shows doubles of him and his target on a black stage, with cameras and figures of its own; docs/_volty.md.
## Fight_BeginVolty, Fight_WaitVolty and Fight_AfterVolty of the game. The script machine and the camera are those of the story, the rules are those of PortBlast: the blows come from the script
## beside the movement of the double and meet the real fighter. The film goes on to its end, whatever becomes of him; no button ends it.

const KIND := 2                    # scripts of a person that he runs himself
const PLAN := "20"                 # the part of his file they stand in when he fights
const TAKES := 0x1299              # flag: the attack has been shown, now it costs the gauge
const WINDOWS_OPEN := 0x1f41       # flag of a running fight: only then do the scripts beside movements make their figures
const THINGS := 3000               # figures from here to FIRST_FIGURE are weapons and shields: stiff, a script hangs copies of them on somebody
const FIRST_FIGURE := 4000         # figures from here on are effects: a PortMark or their particles alone show them
const FIRST_COPY := 10             # number of the first double
const MADE := 0x11                 # variable: what a command has made, or what a blow took
const GIVEN_BACK := 0xffff         # upper half of the word for a file: the script does not need it any more
const NUMBERS := 14                # window with the numbers over the fighters
const SUM := 27                    # window with the sum of damage
const READS := 12                  # rounds the reading of one order takes at least; a script waits twice. Measured: 72 rounds from the pose to the title
const LONGEST := 3600              # rounds; whatever happens, it is over then (the longest takes 1600)
const FLIP := Basis(Vector3(1, 0, 0), Vector3(0, -1, 0), Vector3(0, 0, -1))      # from the axes of the game to those of Godot and back

## What a figure or double needs beside what PortActor knows.
class Extra:
	var of: PortFight.Fighter      # whose double it is, null = a figure
	var arms: PortWeapons          # what a double holds
	var thrown: PortThrow          # a double can be thrown
	var file := ""                 # number of a figure
	var mark: PortMark             # shows it
	var sparks: PortMarkSparks     # does it alone when it has no shape
	var root := Transform3D.IDENTITY      # where that one is
	var wind: PortWindTube         # that it blows on hair
	var seen := false              # it was there in the round before
	var jumped := false            # it was put somewhere in this round
	var turns: Array = []          # looks as somebody or a part of him does: [who, part, turned by, rounds left, below 0 = for ever]; empty = no

var blast: PortBlast               # the attack it shows
var fight: PortFight  # in which it happens
var back := false                  # the fight has the picture again; only the last fade still runs
var slow := 1.0                    # speed of the whole game, by command 1d
var _field: PortField  # shows the room, the camera and the dark
var _share := 0.0                  # of a round that is left over while the game is slower
var _extras := {}                  # who -> Extra
var _spent := {}                   # file -> marks that are free again
var _ordered := 0                  # round of the last such order
var _awaited: Array[String] = []   # figures the script has ordered that are not made yet
var _list: Array = []              # of command d2
var _walker_was := Callable()      # who looked up actors before
var _eye_was := Vector3.ZERO       # the camera in the round before, for a slower game
var _target_was := Vector3.ZERO    # and what it looked at
var _rounds := 0                   # since it began
var _own_paint := false            # the colours of the room were made by the film


## The film for this attack, begun; null = it is not converted, then the fight only plays the movement (blast.gd).
static func of(field: PortField, b: PortBlast) -> PortFilm:
	var number := number_of(b.by)
	var f := PortFilm.new()
	f._field = field
	f.blast = b
	f.fight = field.fight
	f._take_over()
	if not number or not f.words_of(KIND, number, b.by.id):
		f.free()
		return null
	field.fight.add_child(f)
	f._begin_script(null, number)
	return f


## Which of his scripts shows the attack: it stands with attack 12 of what he holds; 0 = none.
static func number_of(who: PortFighter) -> int:
	return int(who.blows.attacks.get(str(PortVolty.BLAST), {}).get("ma", 0)) if who.blows else 0


## Has other threads read all this fighter's film needs: his scripts, the movements, the figures, the noises. false = the lists are still being read, ask again.
## orders: gets one Callable for each figure, for the caller to call in turn; all figures at once take the processor from the fight.
static func read_ahead(field: PortField, f: PortFight.Fighter, orders: Array[Callable]) -> bool:
	var number := number_of(f.actor)
	var lists := [field.data.path_join("battle/films.json"), field.data.path_join("battle/marks_films.json"), field.data.path_join("battle/marks_more.json")]
	for path: String in lists:
		PortKnown.order_one(path)
	if not number or lists.any(func(path: String) -> bool: return FileAccess.file_exists(path) and not PortKnown.have(path)):
		return not number
	PortKnown.order_one(field.data.path_join("scripts/people/%d.json" % f.id))
	var file := PortFight._own_file(f, field.data)
	var own := "%d_%d_%d" % [file_of(f.id), PortBlast.KIND, f.moves]
	PortMoves.order(field.data, file, [own])
	PortKnown.order_one(field.data.path_join("battle/moves/%s.json" % own))
	if field.people.show_figures:
		field.people.sound.ready_set("b%d" % f.id)
	var all: Dictionary = PortKnown.json(lists[0])["films"].get("%d_%d" % [f.id, number], {})
	for who: String in all:
		var figure := figure_of(field.data, int(who), 1)
		if figure:
			var sets := [figure.get_slice("_", 0)]
			for s: Array in all[who]:
				sets.append("%s_%d_%d" % [sets[0], s[0], s[1]])
			if field.people.show_figures:
				orders.append(func() -> void: PortStock.order_person(field.data, figure, field.mods))
			orders.append(func() -> void:
				PortMoves.order(field.data, figure, sets)
				for s: String in sets.slice(1):
					PortKnown.order_one(field.data.path_join("battle/moves/%s.json" % s)))
	return true


## Shares what the field has, and takes in all fighters as people the script can name.
func _take_over() -> void:
	var from := _field.people
	message.free()
	sound.free()
	message = from.message
	sound = from.sound
	show = from.show
	busts = from.busts
	data = from.data
	mods = from.mods
	state = from.state
	days = from.days
	bodies = from.bodies
	wild = from.wild
	names = from.names
	show_figures = from.show_figures
	ground = _field.ground
	motion = _field.motion
	air = _field.air
	room = from.room
	parts = from.parts
	paint = from.paint
	_tree = from._tree
	scripts.state = state
	scripts.stage = self
	for f in fight.fighters:
		if f.id == 1:
			leader = f.actor as PortJack
		else:
			var one := One.new()
			one.id = f.id | f.copy << 16
			one.guest = true
			one.actor = f.actor
			ones[one.id] = one


## Starts the script. From here on the fighters are away and the camera is that of the film, which begins where that of the fight stood. (The first argument is only there because PortPeople has it.)
func _begin_script(_one: One, number := 0) -> void:
	_walker_was = PortActor.walker
	PortActor.walker = _walker
	state.set_flag(WINDOWS_OPEN, 1, 1)
	state.set_flag(TAKES, 1, 0)
	shot.on = true
	shot.eye = fight.eye
	shot.target = fight.target
	shot.numbers[PortShot.ANGLE] = deg_to_rad(PortFight.VIEW)
	_eye_was = shot.eye
	_target_was = shot.target
	show.close_sign()                                    # command 11 hides every window
	scripts.start(KIND, number, blast.by.id | blast.by.copy << 16)
	_hide_the_fight(true)


## The fighters, what flies about and the bars go or come back (command 11).
func _hide_the_fight(on: bool) -> void:
	for f in fight.fighters:
		if f.actor.figure and on:
			f.actor.figure.visible = false
		if f.arms:
			f.arms.visible = not on
	for all: Node3D in [fight.missiles, fight.shown, fight.lines, fight.signs]:      # what flies, what attacks only show, the lines of a link, signs at the fighters
		if all:
			all.visible = not on
	_field.people.steps.tread.visible = not on
	if _field.fight_show:
		_field.fight_show.make_way(on)


## One round of the fight. true = the film is over and everything is as before.
func go_on() -> bool:
	_rounds += 1
	_share += slow
	if _share >= 1:
		_share -= 1
		_eye_was = shot.eye
		_target_was = shot.target
		_round()
	if slow == 1:
		_share = 0
	if scripts.running(KIND, -1) and _rounds < LONGEST:
		return false
	_end()
	return true


## One round of the film: scripts, then everybody on the stage, then camera, colours and the dark.
func _round() -> void:
	_make_ordered()
	scripts.step()
	if state.flag(TAKES):                                # Fight_WaitVolty
		state.set_flag(TAKES, 1, 0)
		blast.pay()
	for one: One in ones.values():
		if ones.has(one.id) and _extras.has(one.id):
			_live(one)
	for one: One in ones.values():                       # what came meanwhile is seen at once
		if _extras.has(one.id) and not _extras[one.id].seen:
			_stand(one)
	shot.step(func(who: int, off: Vector3, turns: bool) -> Vector3:
		var w := _walker(who)
		return w.at + (off.rotated(Vector3.UP, w.heading) if turns else off) if w else Vector3.INF)
	if paint:
		paint.step()
	show.music_plays = sound.playing >= 0
	show.step()
	_go_dark()
	var there := _field.people
	there.dark_as(self)
	there.paint = paint
	there.whole = whole


## One round of a figure or double: colours, whether it goes, movement and way, the script beside the movement, throw, turn.
func _live(one: One) -> void:
	var a := one.actor
	var x: Extra = _extras[one.id]
	a.step_fades()
	if one.leaves and _may_go(one):
		_leave(one)
		ones.erase(one.id)
		return
	a.live()
	beside_moves.step(one.id, a)
	if not ones.has(one.id):                             # its own script has sent it away
		return
	if x.thrown and x.thrown.moves():
		_fly(a, x.thrown)
	if x.turns:
		_turn_as(a, x)
	a.look_on()
	_stand(one)


## Works out where all parts are now, for the picture and for whoever goes with them.
func _stand(one: One) -> void:
	var a := one.actor
	var x: Extra = _extras[one.id]
	if a.hung_on and not _hold(a):
		a._is = []
		x.seen = false
		return
	a.note(x.jumped or not x.seen)
	if x.wind:
		x.wind.step(a.moves.now % PortMoves.SET, maxf(a.moves.time, 0), a._is[0])
	if x.mark:
		x.mark.go_along(a, x.jumped or not x.seen)
	elif x.sparks:
		x.root = a._is[0]
		var places := {}
		for n: int in x.sparks.nodes():                  # nothing is known of its nodes but where they stand in the file
			places[n] = x.root * x.sparks.in_figure(n)
		x.sparks.step(a.moves.now % PortMoves.SET, a.moves.time, places, a.shown and not a.moves.ended)
	if x.arms:
		x.arms.step(a)
	x.seen = true
	x.jumped = false


## A double that was thrown. The stage has its ground at height 0 (Throw_Update, for actors whose heights do not count from the ground of the room).
func _fly(a: PortActor, t: PortThrow) -> void:
	var flew := t.flies()
	var before := t.state
	a.at += t.step(maxf(-a.at.y, 0) if flew else 0.0)
	if flew:
		a.at.y = minf(a.at.y, 0)
	if t.state != before:
		a.hurry = t.hurry(maxf(-a.at.y, 0))


## Turned as somebody else, or as a part of him, and by some angles more (command 2d, ways 1 with 8). Turner_Update.
func _turn_as(a: PortActor, x: Extra) -> void:
	var o := _walker(x.turns[0]) as PortActor
	if not o:
		x.turns = []
		return
	var n := o.moves.numbered(x.turns[1]) if x.turns[1] else -1
	var as_he := o._is[n].basis.orthonormalized() if n >= 0 and n < o._is.size() else Basis.from_euler(Vector3(o.lean.x, -o.heading, o.lean.z))
	var by: Vector3 = x.turns[2]
	var e := (as_he * Basis.from_euler(Vector3(by.x, -by.y, by.z))).get_euler()
	a.heading = -e.y
	a.lean = Vector3(e.x, 0, e.z)
	if x.turns[3] > 0:
		x.turns[3] -= 1
		if not x.turns[3]:
			x.turns = []


# ---- who is on the stage

## Makes a figure for the script. Only people come here that are no doubles, and effects.
func _make(one: One) -> bool:
	if one.id & 0xffff < THINGS:
		return super(one)
	var file := figure_of(data, one.id, maxi(one.wears, 1))
	var a := PortActor.new()
	a.id = one.id
	var stiff := one.id & 0xffff < FIRST_FIGURE
	a.moves = PortMoves.open(data, file) if file and not stiff else PortMoves.empty()
	a.on_ground = false
	a.bumps = false
	a.walls = false
	one.actor = a
	var x := Extra.new()
	x.file = file if file else str(file_of(one.id))
	x.wind = PortWindTube.open(data, x.file)
	_extras[one.id] = x
	if stiff:
		a.figure = Person.open(data, file, mods) if show_figures and file else null
		if a.figure:
			a.figure.visible = false
			add_child(a.figure)
		return true
	if show_figures:
		var shows: Node3D = _spent[x.file].pop_back() if _spent.get(x.file) else _new_mark(x.file)
		x.mark = shows as PortMark
		x.sparks = shows as PortMarkSparks
		if x.mark:
			x.mark.begin_anew()
		elif x.sparks:
			x.sparks.begin()
	return true


## Reads a figure; null = there is nothing to see of it, as of the one that only carries the target.
func _new_mark(file: String) -> Node3D:
	var m: Node3D = PortMark.open(data, mods, file)
	if not m:
		m = PortMarkSparks.open(data, mods, file)
	if m:
		m.visible = false
		add_child(m)
	return m


## Figures the script has ordered are made before they are needed, one a round, when another thread has read them.
func _make_ordered() -> void:
	if not _awaited:
		return
	var file: String = _awaited.pop_front()
	if not _spent.get(file):
		var m := _new_mark(file)
		if m:
			_spent.get_or_add(file, []).append(m)


## A script waits for what it has ordered, and at least as long as the disc of the original takes: the pose lasts until then, and what its own script shows would come too late.
func loading() -> bool:
	return not _awaited.is_empty() or _rounds - _ordered < READS


## A double of a fighter: his figure, his movements for the fight and the attack, what he holds (command d3, Actor copies). It stands where he does and is not seen until the script shows it. Returns its number, -1 = he does not fight.
func _double(who: int) -> int:
	var f := _fighter(who)
	if not f:
		return -1
	var id := who & 0xffff | FIRST_COPY << 16
	while ones.has(id):
		id += 1 << 16
	var was := f.actor as PortFighter
	var file := PortFight._own_file(f, data)
	var a := PortActor.new()
	a.id = id
	a.copy_of = was
	a.paint = PortPaint.of_copy(was.paint)
	a.seen = was.seen
	a.moves = PortMoves.open(data, file)
	var sets := file_of(f.id)
	if f.moves:
		a.moves.add(data, 0, "%d_3_%d" % [sets, f.moves])
		a.moves.add(data, PortBlast.PLACE, "%d_%d_%d" % [sets, PortBlast.KIND, f.moves])
	if show_figures:
		a.figure = Person.open(data, file, mods)
		if a.figure:
			a.figure.visible = false
			add_child(a.figure)
	a.own = PortOwn.open(data, file, a.figure)
	a.sparkle(data, file, mods)
	if a.sparks:
		a.sparks.copied(was.sparks)
	a.parts = PortParts.open(data, file, a.figure)
	a.face = PortFace.open(data, file, a.moves, a.figure)
	a.ground = ground
	a.at = was.at
	a.heading = was.heading
	a.usual(1)
	var one := One.new()
	one.id = id
	one.guest = true
	one.room = room
	one.ends = -1
	one.actor = a
	ones[id] = one
	var x := Extra.new()
	x.of = f
	x.thrown = PortThrow.new()
	x.thrown.weight = was.push.weight
	x.thrown.drag = was.push.drag
	if a.figure:
		x.arms = PortWeapons.open(data, mods, f.values.worn, a.moves)
		x.arms.visible = false
		add_child(x.arms)
		if x.arms.weapon:                                # it is somebody too, so that scripts can speak of it
			var thing := One.new()
			thing.actor = x.arms.weapon
			thing.id = thing.actor.id | FIRST_COPY << 16
			while ones.has(thing.id):
				thing.id += 1 << 16
			thing.actor.id = thing.id
			thing.room = room
			thing.ends = -1
			ones[thing.id] = thing
	_extras[id] = x
	return id


## The fighter of a number, or of the number of his double; null = he does not fight.
func _fighter(who: int) -> PortFight.Fighter:
	if _extras.has(who):
		return _extras[who].of
	for f in fight.fighters:
		if f.id == who & 0xffff and f.copy == who >> 16:
			return f
	return null


## It leaves the stage; what shows a figure is kept for the next one of its kind. Fighters stay.
func _leave(one: One, _with_all := false) -> void:
	var x: Extra = _extras.get(one.id)
	if not x:
		return
	beside_moves.leave(one.id)
	for m: Node3D in [x.mark, x.sparks]:
		if m:
			m.visible = false
			_spent.get_or_add(x.file, []).append(m)
	if x.arms:
		if x.arms.weapon:
			ones.erase(x.arms.weapon.id)
			One.changes += 1                             # it still has its actor
		x.arms.queue_free()
	if one.actor and one.actor.figure:
		one.actor.figure.queue_free()
	one.actor = null
	_extras.erase(one.id)


## Are its particles still seen?
func sparkles(who: int) -> bool:
	var x: Extra = _extras.get(who)
	return x != null and (x.mark and x.mark.sparkles() or x.sparks and x.sparks.alive())


## The weapon a double holds, as a figure of the stage, so that scripts can colour it, copy it and let it sound; nothing for shields and third things, no film asks for them. 0 = he has none.
func worn_figure(who: int, which: int) -> int:
	var x: Extra = _extras.get(who)
	return x.arms.weapon.id if which == 0 and x and x.arms and x.arms.weapon else 0


## Is he here and seen?
func has_model(who: int) -> bool:
	var w := _walker(who) as PortActor
	return w != null and w.shown


## The scripts of a film stand in the part of a file for fights. Script 1 there only orders ahead what the gear of a double needs; that is read when it is needed.
func words_of(kind: int, number: int, who: int) -> Array:
	if kind != KIND or number == 1:
		return []
	var n := who & 0xffff
	if not _own.has(n):
		var path := data.path_join("scripts/people/%d.json" % n)
		_own[n] = PortKnown.json(path) if FileAccess.file_exists(path) else {}
	return _own[n].get(PLAN, {}).get(str(KIND), {}).get(str(number), [])


## A value of somebody; 3a (hex): can he be thrown? The original says which class of weight he is, 0 = none; the scripts only ask for 0.
func value(who: int, which: int) -> int:
	var f := _fighter(who)
	if f and which == 0x3a:
		return int((f.actor as PortFighter).push.weight > 0)
	return super(who, which)


# ---- commands

## Command `op` as it works in a film; what is not listed works as in the field. false = it is not known.
func command(op: int, bits: int, a: PackedInt64Array, r: PortScripts.Run) -> bool:
	if bits & 1 and a and int(a[0]) & 0xffff == 0x26de and op in [0x20, 0x32] and not worn_figure(r.who, 0):      # who has no weapon has none to copy or to fade
		return true
	match op:
		0x11:                                            # Cmd11_ScreenState: with bit 0 all comes back that was put away
			if bits & 1 and int(a[0]) & 0x40:
				_give_back()
			return true
		0x1b:
			return _window(int(a[0]) & 0xffff, int(a[0]) >> 16, a, r)
		0x1d:                                            # Cmd1d_Speed
			slow = PortScripts.real(int(a[0]))
			return true
		0x20:
			if bits >> 6 == 2:
				_order_ahead(bits, a, r)
				return true
		0x2a:
			if bits >> 4 == 7:
				_lay_throw(bits, a, r)
				return true
		0x2d:
			if _looks_as(bits, a, r):
				return true
		0x30:
			var x := _whom(bits, a, r)
			if _extras.has(x[0]) and x[1] and int(x[1][0]) & 0xffff == 0:
				_extras[x[0]].jumped = true
		0x37:
			if _trail(bits, a, r):
				return true
		0x50:
			if bits & 3 == 2:                            # the camera of fights
				shot.numbers[PortShot.ANGLE] = deg_to_rad(PortFight.VIEW)
				return true
		0x52:
			if bits & 3 == 2 and not shot.ring:          # the camera of fights leads from here on (people.gd does the rest)
				shot.ring = PortShotRing.around(shot.eye, shot.target, 0, shot.limits)
		0x68:                                            # the after-image of a fight is put back at the end of the blow: not built (docs/known-faults.md)
			if bits & 1:                                 # but how much of the new picture counts is: a trail over the whole picture
				return super(op, 1, a, r)
			return true
		0x7a:
			sound.mute(bits & 1 == 0)
			return true
		0xa0:
			return _order(bits & 63, a, r)
		0xd2:
			_make_list(bits, a, r)
			return true
		0xd3:
			state.vars[MADE] = _double(_whom(bits, a, r)[0])
			return true
		0xd4:
			_gap(bits, a, r)
			return true
	var done := super(op, bits, a, r)
	if op == 0x54 and bits & 1 < 2 or op == 0x56 and bits >> 4 < 2:      # a way of its own ends the circle
		shot.ring = null
	return done


## Cmd37_Effect: begins (order 1) or takes away (order 2) a trail between two parts of a figure. false = it is about something else, or the figure cannot have one.
func _trail(bits: int, a: PackedInt64Array, r: PortScripts.Run) -> bool:
	var x := _whom(bits, a, r)
	var w: PackedInt64Array = x[1]
	var one: Extra = _extras.get(x[0])
	if not w or int(w[0]) >> 16 & 255 != 1 or not one or not one.mark is PortMark:
		return false
	var number := int(w[0]) & 0xffff
	match int(w[0]) >> 24 & 255:
		1:
			var names := []
			var k := 1
			for n in 2:                                  # how each part is named: in the command, or by who began the script
				match bits >> (1 + n * 2) & 3:
					1:
						names.append(_name(w.slice(k)))
						k += 4
					2: names.append(r.part)
					_: names.append(one.mark._names[0])
			return bits & 0x20 != 0 and one.mark.trail(data, mods, number, names[0], names[1], w.slice(k))
		2:
			one.mark.end_trails(number)
			return true
	return false


## Orders to the windows of a fight: numbers over a double and the sum of damage. The others only leave and come back with the film (_hide_the_fight).
func _window(window: int, order: int, a: PackedInt64Array, r: PortScripts.Run) -> bool:
	var shows := _field.fight_show
	if not shows:
		return true
	if window == NUMBERS and order == 7:                 # the word: 1 somebody is named, 2 the number is a variable; byte 1 the colour, upper half the number
		var w := int(a[1])
		var over := _walker(scripts.actor(int(a[2]) if w & 1 else 0, r)) as PortActor
		if over:
			shows.number(over, scripts.read(w >> 16, r) if w & 2 else w >> 16, w >> 8 & 255)
	elif window == SUM and order == 7:
		var w := int(a[1])
		shows.add_to_sum(scripts.read(w >> 16, r) if w & 1 else w >> 16, w >> 8 & 255)
	elif window == SUM and order == 2:
		shows.end_sum()
	return true


## Command 20 with bit 7: files are ordered ahead, or given back.
func _order_ahead(bits: int, a: PackedInt64Array, r: PortScripts.Run) -> void:
	var x := _whom(bits, a, r)
	var w: PackedInt64Array = x[1]
	if not show_figures or x[0] & 0xffff < FIRST_FIGURE or w.size() < 2 or int(w[1]) >> 16 & 0xffff == GIVEN_BACK:
		return
	_ordered = _rounds
	var file := figure_of(data, x[0], 1)
	if not file:
		file = str(file_of(x[0]))
	if not _spent.get(file) and not file in _awaited:
		if FileAccess.file_exists(data.path_join("persons/%s/person.gltf" % file)):        # some are only lights
			PortStock.order_person(data, file, mods)
		_awaited.append(file)


## Command 2a, way 7: a throw is laid ready, seen from where he looks; bit 2 begins it at once. Every throw of the original's films bounces once, as PortThrow does. Throw_SetWay.
func _lay_throw(bits: int, a: PackedInt64Array, r: PortScripts.Run) -> void:
	var x := _whom(bits, a, r)
	var t: PortThrow = _extras[x[0]].thrown if _extras.has(x[0]) else null
	if t:
		var actor := _walker(x[0]) as PortActor
		t.lay(_three(x[1], 1), actor.heading)
		if int(x[1][0]) & 4:
			t.begin()


## Command 2d when somebody is to look the same way as somebody else (way 9): of a figure all three angles count. false = another way, or the order ends it.
func _looks_as(bits: int, a: PackedInt64Array, r: PortScripts.Run) -> bool:
	var x := _whom(bits, a, r)
	var w: PackedInt64Array = x[1]
	if not _extras.has(x[0]) or not w:
		return false
	var how := int(w[0])
	_extras[x[0]].turns = []
	if how & 15 != 9 or how & 0x200 or how >> 16 & 0xffff == 0:
		return false
	var k := 1
	var by := Vector3.ZERO
	for i in 3:
		if how >> i + 6 & 1:
			by[i] = _real(w, k)
			k += 1
	if how & 0x1000:                                     # how fast; at once is meant everywhere
		k += 2
	var part := ""
	if bits >> 2 & 3 == 1:
		part = _name(w.slice(k))
		k += 4
	if how & 0x400:
		k += 3
	var whom := scripts.actor(int(w[k]) if bits & 2 and k < w.size() else 0, r)
	_extras[x[0]].turns = [whom, part, by, -1 if how >> 16 & 0xffff == 0xffff else how >> 16 & 0xffff]
	_turn_as(_walker(x[0]) as PortActor, _extras[x[0]])
	return true


## Command a0, orders to the script's own actor: 1 the throw laid ready begins, with the moments of the movement at which he leaves the ground, is highest, lands and lands again;
## 11 with bit 1a (hex): blow n of attack 12 meets somebody at once, and what it took goes into variable 11. Whoever is no fighter does not listen to the others. Cmda0_ActorOrder.
func _order(what: int, a: PackedInt64Array, r: PortScripts.Run) -> bool:
	if what == 1:
		var x: Extra = _extras.get(r.who)
		if x and x.thrown:
			var actor := _walker(r.who) as PortActor
			var times := []
			for k in range(1, a.size()):
				times.append(PortScripts.real(int(a[k])))
			x.thrown.begin(times, actor.moves.time)
			actor.hurry = x.thrown.hurry(maxf(-actor.at.y, 0))
	elif what == 11 and int(a[0]) & 0x4000000:
		var k := 1
		var by := r.who
		if int(a[0]) & 0x1000000:
			by = scripts.actor(int(a[k]), r)
			k += 1
		var on := scripts.actor(int(a[k]), r) if int(a[0]) & 0x2000000 else r.who
		if _walker(by) == blast.by and _walker(on) == blast.on:
			state.vars[MADE] = blast.strike(int(a[0]) & 255)
	return true


## Command d2: way 0 makes a list of fighters (3 the target of his blows, 4 the one he has in mind: here the same; 1 his own side, 2 the others) and says how many there are, way 1 names the n-th.
## Cmdd2_FighterList.
func _make_list(bits: int, a: PackedInt64Array, r: PortScripts.Run) -> void:
	var w: PackedInt64Array = _whom(bits, a, r)[1]
	var into := int(w[0]) >> 16
	var n := int(w[0]) & 0xffff
	match bits >> 2 & 63:
		0:
			_list = []
			for f in fight.fighters:
				var one := f.actor as PortFighter
				if one == blast.on if n in [3, 4] else one.shown and not one.defeated and (f.side == blast.by.side) == (n == 1):
					_list.append(f.id | f.copy << 16)
			scripts.write(into, _list.size(), r)
		1:
			if n < _list.size():
				scripts.write(into, _list[n], r)


## Command d4: how far apart the middles of two must be so that their bodies are so far apart, into the script's own place. Actor_Gap 203bed90.
func _gap(bits: int, a: PackedInt64Array, r: PortScripts.Run) -> void:
	var k := 0
	var both: Array[PortFighter] = []
	for i in 2:
		var who := r.who
		if bits >> i & 1:
			who = scripts.actor(int(a[k]), r)
			k += 1
		var f := _fighter(who)
		if f:
			both.append(f.actor as PortFighter)
	r.place = Vector3(0, 0, PortScripts.real(int(a[k])) + (_halves(both[0], both[1]) if both.size() == 2 else 0.0))


## What two bodies take up of the way between their middles: up to the point of each that can be struck and lies nearest to the other (Target_Gap 203bebf0).
func _halves(one: PortFighter, other: PortFighter) -> float:
	var p := _middle_of(one)
	var q := _middle_of(other)
	var s: Vector3 = one.blows.nearest(one, PortBlows.IS_HIT, q)[0] if one.blows else one.at
	var t: Vector3 = other.blows.nearest(other, PortBlows.IS_HIT, p)[0] if other.blows else other.at
	return Vector2(p.x - q.x, p.z - q.z).length() - Vector2(s.x - t.x, s.z - t.z).length()


## The middle of somebody's body, half as high as he is (Target_Middle 2038c290).
func _middle_of(who: PortFighter) -> Vector3:
	var s: Dictionary = bodies.of(who.id)
	return PortBodies._middle(s, who.at, who.heading) - Vector3(0, s["high"] / 2.0, 0) if s.has("high") else who.at


# ---- the end

## The fight has its picture again: room, camera, people, bars. What is still left of the film only brightens it.
func _give_back() -> void:
	if back:
		return
	back = true
	whole = true
	_field.people.whole = true
	shot.on = false
	_field._jumped = true
	_hide_the_fight(false)


## Fight_AfterVolty: whatever the script has left behind goes, and what it has changed is as before.
func _end() -> void:
	_give_back()
	for one: One in ones.values():
		_leave(one)
	state.set_flag(WINDOWS_OPEN, 1, 0)
	PortActor.walker = _walker_was
	sound.mute(false)
	if air:
		air.fade(Vector3.ZERO, -1)
		air.fade(Vector3.ZERO, -1, true)
	if _field.fight_show:
		_field.fight_show.end_sum()
	_field.people.dark = 0
	show.ghost.set_to(0)
	queue_free()


# ---- the picture

## How far between the last two rounds the film is now. u: the same of the fight; when the game is slower its rounds are longer.
func _between(u: float) -> float:
	return u if slow == 1 else clampf(_share - slow * (1 - u), 0, 1)


## Where the camera stands in this round of the fight, and what it looks at, as the game counts.
func camera_now() -> Array[Vector3]:
	if slow == 1 or shot.jumped:
		return [shot.eye + shot.shift[0], shot.target + shot.shift[1]]
	return [_eye_was.lerp(shot.eye, _share) + shot.shift[0], _target_was.lerp(shot.target, _share) + shot.shift[1]]


## Everybody on the stage between two rounds of the fight.
func show_between(u: float) -> void:
	var v := _between(u)
	var eye := _field.camera.global_basis
	var flat := PortMark.flat_room(_field.camera)
	for id: int in _extras:
		var a: PortActor = ones[id].actor
		var x: Extra = _extras[id]
		var there := a.shown and x.seen
		if a.figure and id & 0xffff >= THINGS:               # a copy of a weapon has no bones: it stands as what it hangs on
			a.figure.visible = there and not a._is.is_empty() and a.clear >= 0.01
			if a.figure.visible:
				a.figure.transform = a._was[0].interpolate_with(a._is[0], v)
				a.dye(a.figure)
		elif a.figure:
			a.show_between(v)
			a.dye(a.figure)
			if a.clear < 0.01:
				a.figure.visible = false
		if x.arms:
			x.arms.show_with(a, v)
		if x.mark:
			x.mark.visible = there
			if there:
				if x.mark.is_title():
					x.mark.show_between(v, Basis.IDENTITY, flat)
				else:
					x.mark.show_between(v, eye)
		if x.sparks:
			x.sparks.visible = there
			if there and x.sparks.particles:
				x.sparks.particles.show_between(v)
