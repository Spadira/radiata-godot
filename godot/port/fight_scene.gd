class_name PortFightScene
extends PortPeople
## The scene script that runs beside a fight (data/battle/scenes.json, tools/export_fight_scenes.py): the game over, and the three lessons of the story
## (Jarvis, Ganz, links), which are fights without rules that only their script ends. Fighters are its people; what it brings itself are ordinary figures.
## Script commands 0a, 52, d0, d6 as they work in a fight; Fight_AfterScene for the game over.

const USUAL := 1                   # scene of every fight that names none
const READY := 0x213  # two flags the scripts wait for
const GAME_OVER := 10              # its script
const RAILS := 3                   # the camera runs on the rails of the room
const STAR := 4                    # its script 2 lets a star in the room break by the HP of person 162
const LESSONS := [5, 6, 7]  # scenes: Jarvis, Ganz, links
const LETTERS := 4175              # the figure with the big words; it has a view of its own, whatever the camera does
const EASES := 8.0                 # rounds a change to standing or walking takes for who is told so, where it has no time of its own (Motion_BlendTime)
const NOBODY := 0                  # what leads somebody, or minds for him: nothing at all, else 1 the player, 2 his battle script
const WINDOWS := [PortFightShow.LEAD_WINDOW, PortFightShow.PARTY_WINDOW, PortFightShow.NUMBERS_WINDOW, PortFightShow.NOTES_WINDOW]
const NOT_YET := {}                # scene -> {script: what it needs and is not here}; such a topic of a lesson is passed over

var fight: PortFight  # the fight it runs beside
var number_of := USUAL  # which scene
var over := false                  # it goes back to the field
var _field: PortField  # gets the end of the fight told
var _minds := {}                   # fighter -> {brain, mind, silent (his orders stand still), script}
var _orbit := {}                   # the camera round the one who is led: angle, speed, far, high, above
var _letters: PortMark              # hangs before the camera
var _old := TextureRect.new()      # the picture before, while the new one comes
var _old_for := 0.0  # rounds until it has gone


## null = nothing of it is converted.
static func beside(field: PortField, of: PortFight, scene_number: int) -> PortFightScene:
	var path := field.data.path_join("battle/scenes.json")
	if not FileAccess.file_exists(path):
		return null
	var all: Dictionary = PortKnown.json(path)
	if not all.has(str(scene_number)):
		return null
	var s := PortFightScene.new()
	s.number_of = scene_number
	s._of_scene = all[str(scene_number)]
	s.scene = scene_number
	s._begin(field, of)
	return s


## Shares what the field has (messages, sound, pictures, state) and takes in all fighters as people of its scene.
func _begin(field: PortField, of: PortFight) -> void:
	_field = field
	fight = of
	var from := field.people
	message.free()
	sound.free()
	message = from.message
	sound = from.sound
	show = from.show
	busts = from.busts
	data = from.data
	mods = from.mods
	state = from.state
	scripts.state = state
	scripts.stage = self
	led.id = 1                                           # his files are asked for by it
	days = from.days
	bodies = from.bodies
	wild = PortWild.open(self)
	names = from.names
	show_figures = from.show_figures
	ground = field.ground
	motion = field.motion
	air = field.air
	room = from.room
	leader = field.jack
	if number_of in LESSONS:                             # its script makes it bright
		dark = 1
		_dark_to = 1
	for f in fight.fighters:
		_take_in(f)
	if number_of in LESSONS and fight.led:               # until its script says so, nobody leads him: no page opens during the first speech
		_settle(fight.led)
	fight.signs.colours_elsewhere = true
	var layer := CanvasLayer.new()
	layer.layer = 4
	add_child(layer)
	_old.set_anchors_preset(Control.PRESET_FULL_RECT)
	_old.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_old.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_old.visible = false
	layer.add_child(_old)


## Makes a fighter one of the people the script can name; Jack (1) is the leader. Notes who leads him: 1 the player, 2 his battle script, 0 nobody.
## The player's own only leads from the start in a usual fight, where the script of the opening has seen to it (187.1.0); a lesson gives him later.
func _take_in(f: PortFight.Fighter) -> void:
	var a := f.actor as PortFighter
	if f.id == 1:
		leader = a
	else:
		var one := One.new()
		one.id = f.id | f.copy << 16
		one.guest = true
		one.room = room
		one.ends = -1
		one.actor = a
		ones[one.id] = one
	_minds[f] = {brain = (NOBODY if number_of in LESSONS else 1) if f == fight.led else 2 if a.brain else NOBODY, mind = 1, silent = false, script = a.brain}


## Starts one of its scripts. false = there is none of that number.
func play(number: int) -> bool:
	state.set_flag(READY, 1, 2)                          # everybody is there; the script puts it back to 0 when they may begin
	return scripts.start(1, number, 0) != null           # nobody's own: the first script of the room begins it, and that is nobody's (Room_Begin, Cmd04_Start)


## The fighter of a number as scripts have it: the person below, the copy in the upper half. null = he does not fight.
func fighter(who: int) -> PortFight.Fighter:
	for f in fight.fighters:
		if f.id == who & 0xffff and f.copy == who >> 16:
			return f
	return null


## One round, after that of the fight.
func step() -> void:
	_give_experience()
	_go_dark()
	scripts.step()
	if fight.held_by:
		shot.step(func(_who: int, _off: Vector3, _turns: bool) -> Vector3: return Vector3.INF)      # a script that moves it lets it follow nobody
		fight.look()
	show.music_plays = sound.playing >= 0
	show.step()
	busts.step(message, _walker, fight.eye, fight.target)
	if state.flags[0xda]:
		state.flags[0xda] = 0
		clear_stage()
	for f: Array in message.faces():
		var w := _walker(f[0]) as PortActor
		if w and w.face:
			match f[1]:
				0: w.face.express(f[2])
				1: w.face.lids(f[2])
				2: w.face.mouth(f[2])
	for f in fight.fighters:                             # also those the scene has not ordered: Jack takes on the colour of ropes, too
		var who := f.actor as PortFighter
		if who.fading() and not who.vanishes() and not who.returning:      # those fade by themselves (fighter.gd)
			who.step_fades()
	for one: One in ones.values():
		if not one.actor:                                # ordered, not there yet
			continue
		if one.actor is PortFighter:
			if one.leaves and _may_go(one):
				one.leaves = []
				one.actor.shown = false
			continue
		one.actor.step_fades()
		if one.leaves and _may_go(one):
			_leave(one)
			ones.erase(one.id)
			continue
		one.actor.live()
		beside_moves.step(one.id, one.actor)
		if not one.actor:                                # its own script has sent it away
			continue
		if one.id & 0xffff == LETTERS and _letters and one.actor.order:      # as its actor moves
			var n := one.actor.moves.now % PortMoves.SET
			if _letters._moves.now != n:
				_letters.play(n)
			else:
				_letters.step(one.actor.again != 0)
		one.actor.note()
	if _old_for:
		_old.modulate.a -= 1 / _old_for
		if _old.modulate.a <= 0:
			_old.visible = false
			_old_for = 0
	_turn_round()


## Its camera: at a fixed distance and height, slowly round him.
func _turn_round() -> void:
	if not _orbit or not fight.led:
		return
	_orbit.angle += _orbit.speed
	fight.camera.let_go()
	fight.target = fight.led.actor.at + Vector3(0, _orbit.above, 0)
	fight.eye = fight.target + Vector3(sin(_orbit.angle) * _orbit.far, _orbit.high, cos(_orbit.angle) * _orbit.far)


## Between two rounds: its own figures, and the big words, seen through the lens for flat things and laid close before the camera of the room. u: 0 = the round before, 1 = this one.
func show_between(u: float) -> void:
	for one: One in ones.values():
		if one.actor and not one.actor is PortFighter:
			one.actor.show_between(u)
			if one.actor.figure:
				one.actor.dye(one.actor.figure)
				if one.actor.clear < 0.01:
					one.actor.figure.visible = false
	if _letters:                                         # so near that nothing of the room gets before them
		_letters.show_before(PortMark.flat_room(_field.camera))


## Fight_AfterScene for a defeat: only the player's own fighter stays, at the place where he began; what flies and what was called is taken away.
func clear_stage() -> void:
	fight.missiles.clear()
	for f in fight.fighters:
		if f != fight.led:
			f.actor.shown = false
		else:
			fight.put_back(f)


## Is he there and to be seen?
func has_model(who: int) -> bool:
	var w := _walker(who) as PortActor
	return w.shown if w else false


## A value of somebody for the scripts; for fighters some are read from the fight: 0 HP, 1 most HP, a and b their counters, 3e state, 3f volty, 46 order at hand, c ailment.
func value(who: int, which: int) -> int:
	var f := fighter(who)
	if not f:
		return super(who, which)
	var a := f.actor as PortFighter
	match which:
		0x0c: return a.effects.ailment
		0: return int(f.values.record["hp"])
		1: return f.values.most_hp()
		0x0a: return a.counted[1]
		0x0b: return a.counted[0]
		0x3e: return f.variant                              # which of the creatures with this number he is (ActorValue_Variant)
		0x3f: return a.volty.now()
		0x46: return int(a.orders.at_hand()[0]) if a.orders and a.orders.at_hand() else 0
		0x47: return a.link.number if a.link and a.link.taken_in else 0      # ActorValue_GroupLink: the link he is in, from when all have come
	return super(who, which)


## The same for writing. HP stays between 1 and his most, so no script defeats anybody by it.
func set_value(who: int, which: int, x: int) -> void:
	var f := fighter(who)
	match which if f else -1:
		0: f.values.record["hp"] = clampi(x, 1, f.values.most_hp())
		0x0a: (f.actor as PortFighter).counted[1] = x
		0x0b: (f.actor as PortFighter).counted[0] = x
		0x3f: (f.actor as PortFighter).volty.set_to(x)
		_: super(who, which, x)


## Command `op` of a script in a fight. What is not listed here works as in the field (PortPeople.command). false = this one is not known at all.
func command(op: int, bits: int, a: PackedInt64Array, r: PortScripts.Run) -> bool:
	match op:
		0x0a:
			over = over or bits & 63 == 1
			to_title = to_title or bits & 63 == 5
			return true
		0x1b:
			if int(a[0]) == 5 << 16 | 21:                    # the page of commands: it is never busy
				state.vars[18] = 0
				return true
			if int(a[0]) & 0xffff in WINDOWS:
				if not _field.fight_show or not _field.fight_show.window_order(int(a[0]) & 0xffff, int(a[0]) >> 16):
					lack("window %d order %d" % [int(a[0]) & 0xffff, int(a[0]) >> 16])
				return true
		0x52:
			return _place_camera(bits, a)
		0x51:
			if bits & 15 == 0 and not fight.held_by:
				_hold_camera()
			elif bits & 15 == 1 and fight.held_by:
				_let_camera_go()
			return true
		0x54 when fight.held_by:                         # it goes where the script wants
			pass
		0x50, 0x54, 0x55, 0x56, 0x59:                      # the camera of the fight stays
			lack("camera")
			return true
		0x67:
			if bits >> 4 == 1:
				_keep_picture(int(a[0]) & 0xffff)
				return true
		0xd0:
			_lead(bits, a, r)
			return true
		0xd6:
			_order(bits, a, r)
			return true
		0x20:
			var x := _whom(bits, a, r)
			if x[0] & 0xffff == LETTERS and ones.has(x[0]):  # the big words come once
				state.vars[17] = x[0]
				return true
	var done := super(op, bits, a, r)
	if op == 0x20:
		var one := _one(state.vars[17])                    # the copy it has become
		if one and one.id & 0xffff == LETTERS and one.actor:
			_letters = PortMark.open(data, mods, "2171") if show_figures else null
			if _letters:                                 # in place of the figure: its parts change how solid they are
				add_child(_letters)
				_letters.heading = PI
				one.actor.figure.queue_free()
				one.actor.figure = null
	return done


## Nobody leads the camera any more: it stays where the fight had it, until the script moves it.
func _hold_camera() -> void:
	shot = PortShot.new()
	shot.on = true
	shot.eye = fight.eye
	shot.target = fight.target
	fight.held_by = shot


## The camera of the fight leads again, from the same side and as far off as before (command 51 kind 1 with bit 7), and is behind its man at once.
func _let_camera_go() -> void:
	shot.on = false
	fight.held_by = null
	fight.camera.let_go()
	fight.look()
	_field.people.shot.jumped = true


## Command d5 in a fight (Cmdd5_Effect): by whom and on whom, each the one who runs the script if it is not named, then the value.
## No script of a fight ends one (bit 7).
func _effect(bits: int, a: PackedInt64Array, r: PortScripts.Run) -> void:
	var k := 1
	var whom := [r.who, r.who]
	for i in 2:
		if bits >> i & 1 and k < a.size():
			whom[i] = scripts.actor(int(a[k]), r)
			k += 1
	var by := fighter(whom[0])
	var on := fighter(whom[1])
	if not on or bits & 0x80:
		super(bits, a, r)
	else:
		(on.actor as PortFighter).effects.ordered(int(a[0]) & 0xffff, int(a[k]) if k < a.size() else 0, by.actor as PortFighter if by else null)


## Round the one who is led: w0 says which numbers follow, 1 angle, 2 seen from where he looks, 4 distance, 8 height; then three for the turning.
func _place_camera(bits: int, a: PackedInt64Array) -> bool:
	if bits & 3 != 2 or not fight.led:
		lack("camera")
		return true
	var how := int(a[0])
	var k := 1
	var x := {}
	for b: int in [1, 4, 8]:
		if how & b and k < a.size():
			x[b] = PortScripts.real(int(a[k]))
			k += 1
	if number_of == USUAL:
		if not _orbit:
			_orbit = {angle = 0.0, speed = 0.0, far = 200.0, high = -800.0, above = -20.0, limit = PI}
		if x.has(1) and how >> 16 == 0xffff:
			_orbit.speed = clampf(x[1], -_orbit.limit, _orbit.limit)
		elif x.has(1):
			_orbit.angle = x[1] + (fight.led.actor.heading if how & 2 else 0.0)
		_orbit.far = x.get(4, _orbit.far)
		_orbit.high = x.get(8, _orbit.high)
		if bits & 16 and k < a.size():
			_orbit.limit = absf(PortScripts.real(int(a[k])))
	elif x.has(1):
		var to: float = x[1] + (fight.led.actor.heading if how & 2 else 0.0)
		if how >> 16:
			fight._goal = to
			fight._aims = true
		else:
			fight.angle = fposmod(to, TAU)
	return true


## The picture as it is now goes slowly, and shows what has changed behind it.
func _keep_picture(rounds: int) -> void:
	if DisplayServer.get_name() == "headless":
		return
	_old.texture = PortKeptPicture.of(get_viewport(), _old)
	_old.modulate.a = 1
	_old.visible = true
	_old_for = maxf(rounds, 1)


## Command d0: exchanges the parts of a fighter, or makes one of somebody. Here count what leads him (byte 0) and what minds for him (byte 2).
func _lead(bits: int, a: PackedInt64Array, r: PortScripts.Run) -> void:
	var x := _whom(bits, a, r)
	var w: PackedInt64Array = x[1]
	if w.size() < 2:
		lack("too few words")
		return
	var f := fighter(x[0])
	if not f:
		f = _enlist(x[0], int(w[2]) if bits & 16 and w.size() > 2 else 1)
		if not f:
			lack("nobody to enlist")
			return
	elif bits & 16 and w.size() > 2:                     # another side, or he leads it now
		var him := f.actor as PortFighter
		f.side = int(w[2]) & 15
		f.leads = int(w[2]) >> 4 & 15 != 0
		him.side = f.side
		him.leads = f.leads
		PortVolty.share(fight.everybody)
	var brain := int(w[0]) & 255
	var mind := int(w[0]) >> 16 & 255
	var m: Dictionary = _minds[f]
	if brain != 255:
		m.brain = brain
		m.silent = false
		var number := int(w[1]) >> 24 & 255
		if brain == 2:
			m.script = fight.brain_for(f, number)
	if mind != 255:
		m.mind = mind
	_settle(f)


## Somebody the script has brought becomes a fighter where he stands.
func _enlist(who: int, bits: int) -> PortFight.Fighter:
	var one := _one(who)
	if not one or not one.actor:
		return null
	var was := one.actor
	var f := fight.enlist(data, mods, {who = who & 0xffff, copy = who >> 16, words = [0, 0, bits]}, show_figures)
	if not f:
		return null
	var now := f.actor as PortFighter
	now.at = was.at
	now.heading = was.heading
	now.shown = was.shown
	now.clear = was.clear
	now.paint = was.paint
	if was.figure:
		was.figure.queue_free()
	one.actor = now
	_minds[f] = {brain = NOBODY, mind = 1, silent = false, script = null}
	_settle(f)
	return f


## Message 1 is what a brain may not do: the buttons of the player, for a script everything. 4 gives a command, 5 says which hits count, 6 an order is done.
## 2 silences him. 3: he glides into standing and walking instead of beginning it at once (Mind_SetSlowStand). 7 (a link begins) is left out: no script asks for it.
func _order(bits: int, words: PackedInt64Array, r: PortScripts.Run) -> void:
	var x := _whom(bits, words, r)
	var w: PackedInt64Array = x[1]
	var f := fighter(x[0])
	if not f or w.size() < 2:
		lack("no fighter")
		return
	if not int(w[0]) & 0xffff in range(1, 7):
		lack("message %d" % (int(w[0]) & 0xffff))
	var a := f.actor as PortFighter
	match int(w[0]) & 0xffff:
		4:
			if w.size() > 3:
				var to := fighter(scripts.actor(int(w[2]), r))
				var about := fighter(scripts.actor(int(w[3]), r))
				a.orders.start(int(w[1]), to.actor if to else null, about.actor if about else null, fight.everybody)
		2:
			a.silence = int(w[1])
		3:
			a.moves.eases = {PortFighter.STAND: EASES, PortFighter.SET_OUT: EASES} if int(w[1]) else {}
		5:
			a.counts_only = int(w[1])
		6:
			a.orders.done(PortScripts.signed(int(w[1])))
	if int(w[0]) & 0xffff != 1:
		return
	if _minds[f].brain == 1:
		_minds[f].forbidden = int(w[1])
	else:
		_minds[f].silent = int(w[1]) != 0
		if _minds[f].silent:
			a._goes = {}                                 # nor does he go on with the way he was on; else he walks for ever and a script waits for his standstill
	_settle(f)


## Puts into the fighter what the notes in _minds say: his script, whether the player moves him, and what he may not do.
func _settle(f: PortFight.Fighter) -> void:
	var m: Dictionary = _minds[f]
	var a := f.actor as PortFighter
	var by_script: bool = m.mind == NOBODY                # without a brain, but with a mind, he only ends what he has begun
	a.brain = m.script if m.brain == 2 and not m.silent and not by_script else null
	if f == fight.led:
		fight.forbidden = m.get("forbidden", 0) if m.brain == 1 else 0xffff
	if by_script and not fight.scripted.has(f):
		a._drop_all()
		a.usual(1)
		fight.scripted[f] = true
	elif not by_script and fight.scripted.has(f):
		a.let_go()
		fight.scripted.erase(f)


## 1 movement: of a fighter all that he does by himself, too.
func busy(who: int, what: int) -> bool:
	var f := fighter(who)
	if f and what & 1 and not fight.scripted.has(f):
		var a := f.actor as PortFighter
		if a.striking or a.hurt or a.dodging or a.plan:
			return true
	return super(who, what)


## A lesson the port cannot give yet is passed over with a word.
func words_of(kind: int, number: int, who: int) -> Array:
	var missed: Dictionary = NOT_YET.get(number_of, {})
	if kind == 1 and missed.has(number):
		hint = "This lesson needs %s, which are not moved over yet." % missed[number]
		return []
	if kind == 1:                                        # its own file: PortPeople gives none while a fight is on, because there it would be the story's
		return _of_scene.get(str(number), {}).get("", [])
	return super(kind, number, who)
