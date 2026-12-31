extends SceneTree
## Before a window outside the screen: whatever slides in and out comes back to the same place, also after ten times; every size of the window is borne at every moment; and so are a controller
## that is pulled out, a look at another program and the faster game. hunt.gd and window_wander.gd do the same by chance, here each thing is done for certain.
##   --rendering-driver opengl3 --position 4000,4000 --resolution 640x480 --fixed-fps 60 -s port/window_check.gd -- [again] [sizes] [pages] [held] [shakes] [pictures=FOLDER]

const Wander := preload("window_wander.gd")
const CASES := ["again", "sizes", "pages", "held", "shakes"]
const FOE := 1020                  # creature of the fight
const FIGHT_IN := 0x142            # and its room
const TIMES := 10                  # so often each thing is done
const MANY_HP := 9000              # of all fighters, so that it goes on
const FIRST_FILM := 600            # rounds of the first film until it is looked at
const SHAPES := [Vector2i(640, 480), Vector2i(1280, 720), Vector2i(1280, 540), Vector2i(1280, 360), Vector2i(1280, 800), Vector2i(1000, 800), Vector2i(480, 640), Vector2i(320, 240)]
const LONG := 3000                 # rounds he waits for something at most

var data := ""
var p: PortByHand
var watch: PortWindowWatch
var wrong := 0
var folder := ""                   # for pictures


## Begins; the rest has to wait for pictures.
func _initialize() -> void:
	_go()


## One line of the result.
func _say(good: bool, what: String) -> void:
	wrong += int(not good)
	print("%s  %s" % ["right" if good else "WRONG", what])


## New errors count, with the thing that was done.
func _hear(what: String) -> void:
	for e: Array in watch.errors():
		_say(false, "%s: %s%s" % [what, e[0], e[1]])


## All cases, or those that are named.
func _go() -> void:
	data = ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	PortField.silent = true
	PortSave.folder = "user://window_check"
	PortSettings.kept_in = "user://window_check_settings.json"
	DirAccess.make_dir_recursive_absolute(PortSave.folder)
	await process_frame
	watch = PortWindowWatch.of(self)
	p = PortByHand.of(self, PortHands.STICK)
	var args := OS.get_cmdline_user_args()
	for a in args:
		if a.begins_with("pictures="):
			folder = a.get_slice("=", 1)
	for c: String in CASES:
		if c in args or not (CASES.any(func(x: String) -> bool: return x in args)):
			await call("_" + c)
	_hear("at the end")
	print("window_check: %d WRONG" % wrong)
	OS.kill(OS.get_process_id())


## Everything of the case before goes.
func _clear() -> void:
	p.hands.rest()
	for n in root.get_children():
		if n is PortField or n is PortTitle:
			n.queue_free()
	await process_frame
	await process_frame


## A fight with a full party that knows everything; it has begun and the leader is free.
func _fight() -> PortField:
	await _clear()
	var f := PortField.new()
	root.add_child(f)
	f.fights = true
	f.set_meta("pages", true)
	f.start(data, Mods.new("", true), "a3", 1)
	f.hand_out()
	Wander.knows_all(f)
	f.people.days.back = f.people.room
	f.people.days.fight = {room = FIGHT_IN, by = -1, makes_room = false, against = [], music = 0, surprise = false, order = []}
	for i in 2:
		f.people.days.against(FOE, i, PackedInt64Array([160 + i, 20, 1]))
	f.people.days.fighting = true
	await _until(func() -> bool: return f.fight != null and _free(f))
	_heals(f)
	await p.round_(60)
	return f


## Everybody is as good as new, so that nobody falls and nothing blinks.
func _heals(f: PortField) -> void:
	if f.fight:
		for o in f.fight.fighters:
			o.values.record["hp_limit"] = MANY_HP
			o.values.record["hp_most"] = MANY_HP
			o.values.bonus["hp"] = 0
			o.values.record["hp"] = o.values.most_hp()


## Can the leader do what he wants?
func _free(f: PortField) -> bool:
	return f.fight and f.fight.led and not f.page and not f.fight.blast and not f.fight.thing and not is_instance_valid(f.zoom) and (f.fight.led.actor as PortFighter).state() in [1, 2]


## Waits for it. false = it did not come.
func _until(what: Callable, most := LONG) -> bool:
	for i in most:
		if what.call():
			return true
		await p.round_()
	return false


## Where the bars of the fight lie when they stand still: movement they are built by and piece -> place and scale. Pieces that come and go by themselves are only in it while they are seen.
func _bars(f: PortField) -> Dictionary:
	var out := {}
	if not await _until(func() -> bool: return f.fight and f.fight_show._bars.all(func(b: PortFightShow.Bar) -> bool: return PortWindowWatch.rests(b.thing)), 900):
		return out
	for b in f.fight_show._bars:
		var at := PortWindowWatch.lies(b.thing)
		for n: int in at:
			out["%d.%d" % [b.thing.built, n]] = at[n]
	return out


## Two sets of places: what is in both but lies elsewhere.
static func _moved(a: Dictionary, b: Dictionary) -> Array:
	return a.keys().filter(func(k: String) -> bool: return b.has(k) and b[k] != a[k]).map(func(k: String) -> String: return "%s %s, was %s" % [k, b[k], a[k]])


## Opens and closes, begins and ends each thing of a fight, once, twice and ten times.
func _again() -> void:
	var f := await _fight()
	var first := await _bars(f)
	_say(first.size() > 10, "the bars lie still at first: %d pieces" % first.size())
	var things := {
		"pause menu": func() -> bool: return await _page(f, "triangle"),
		"menu of the fight": func() -> bool: return await _page(f, "L1"),
		"pause": func() -> bool: return await _page(f, "start"),
		"page of links": func() -> bool: return await _links_page(f),
		"a link": func() -> bool: return await _link(f),
		"volty attack": func() -> bool: return await _volty(f),
		"the next one leads": func() -> bool: return await _leads(f),
		"volty attack of whoever leads": func() -> bool:
			await _leads(f)
			for i in 4:                                      # not everybody has one
				if PortBlast.has(f.fight.led.actor):
					break
				await _leads(f)
			var who := f.fight.led.id
			var came := await _volty(f)
			print("  %d %s" % [who, "has his film" if came else "has none"])
			return came,
	}
	for what: String in things:
		var done := 0
		for n in TIMES:
			_heals(f)
			await _until(func() -> bool: return _free(f), 900)
			done += int(await things[what].call())
			_hear(what)
			if n in [0, 1, TIMES - 1]:
				var now := await _bars(f)
				var off := _moved(first, now)
				_say(now.size() > 10 and not off, "%s, %d times: the bars are where they were %s" % [what, n + 1, off.slice(0, 4)])
			if not f.fight:
				break
		_say(done >= TIMES / 2, "%s: done %d times" % [what, done])
		if not f.fight:
			f = await _fight()
	for w in watch.places:
		var seen: Dictionary = watch.places[w]
		if seen.size() > 2 and not "digits" in w:
			print("  places of %s: %s" % [w, seen])


## A page opens with this button and goes again.
func _page(f: PortField, b: String) -> bool:
	await p.tap(b)
	var came: bool = f.page != null
	await p.round_(30)
	for i in 8:
		if not f.page:
			break
		await p.tap("start" if f.page is PortPause else "circle")
	return came


## The page of links comes and goes by itself.
func _links_page(f: PortField) -> bool:
	await p.tap("left")
	var came := f.link_choice.up > 0
	await _until(func() -> bool: return f.link_choice.up <= 0, 300)
	return came


## A link begins and is ended.
func _link(f: PortField) -> bool:
	var me := f.fight.led.actor as PortFighter
	me.volty.points = PortVolty.FULL
	await p.tap("left")
	await p.tap("left")
	var came := me.link != null or f.fight.links.leads(me) > 0
	await p.round_(100)
	await p.tap("left")
	await p.tap("left")
	await p.round_(60)
	return came


## L2 or R2: somebody else leads.
func _leads(f: PortField) -> bool:
	var was := f.fight.led
	await p.tap("R2")
	await p.round_(20)
	return f.fight and f.fight.led != was


## Square and cross together: the film runs to its end.
func _volty(f: PortField) -> bool:
	(f.fight.led.actor as PortFighter).volty.points = PortVolty.FULL
	var came := false
	for i in 20:                                         # a blow he takes gets in between
		(f.fight.led.actor as PortFighter).volty.points = PortVolty.FULL
		p.hands.button("square", true)
		p.hands.button("cross", true)
		came = await _until(func() -> bool: return f.fight and f.fight.blast != null, 20)
		p.hands.button("square", false)
		p.hands.button("cross", false)
		if came or not f.fight:
			break
		await p.round_(20)
	await _until(func() -> bool: return not f.fight or not f.fight.blast)
	return came


## Brings the game to one of the moments; null = it did not come to it.
func _moment(which: String) -> PortField:
	match which:
		"film", "talk":
			await _clear()
			PortTitle.open(root, data, Mods.new("", true))
			await p.round_(60)
			for i in 10:
				if not p.page() is PortQuestion:
					break
				await p.tap("cross")
			for i in 20:                                     # the first press may only end the coming in of the title
				if p.field():
					break
				if p.page() is PortSettings:                     # they stand before the game, their last line begins it
					await p.tap("up")
					await p.tap("cross")
				else:
					await p.picks(p.page(), 1)
				await p.round_(30)
			if which == "film":
				await _until(func() -> bool: return p.field() and p.field().people.show and p.field().people.show.film > 0)
				await p.round_(FIRST_FILM)
			else:
				while p.rounds % 100000 < 99000 and not p.ends and not (p.field() and p.field().people.message.up):
					await p.goes_on()
			print("%s: %s" % [which, p.where()])
			return p.field()
		"free", "menu", "map", "door":
			await _clear()
			var f := PortField.new()
			root.add_child(f)
			f.fights = true
			f.set_meta("pages", true)
			f.start(data, Mods.new("", true), "a3", 1)
			f.hand_out()
			Wander.knows_all(f)
			await p.round_(60)
			if which == "menu":
				await p.tap("triangle")
			elif which == "map":
				await p.tap("R1")
			elif which == "door":
				f.people._go_dark()
				await p.round_(8)
			return f
	var g := await _fight()
	var me := g.fight.led.actor as PortFighter
	match which:
		"volty":
			me.volty.points = PortVolty.FULL
			p.hands.button("square", true)
			p.hands.button("cross", true)
			await _until(func() -> bool: return g.fight.blast != null, 100)
			p.hands.button("square", false)
			p.hands.button("cross", false)
			await p.round_(120)
			return g if g.fight.blast else null
		"link":
			me.volty.points = PortVolty.FULL
			await p.tap("left")
			await p.tap("left")
			await p.round_(20)
			return g if g.fight.links.leads(me) else null
		"links":
			await p.tap("left")
		"fight menu":
			await p.tap("L1")
		"fight pause":
			await p.tap("triangle")
		"result":
			for o in g.fight.fighters:
				if o.side:
					o.values.record["hp"] = 1
			await _until(func() -> bool:
				_pushes(g)
				return g.showing != null)
			await p.round_(120)
			return g if g.showing else null
	return g


## Whoever is left of the others loses his HP by the blows of the party.
func _pushes(g: PortField) -> void:
	if g.fight:
		for o in g.fight.fighters:
			if o.side:
				o.values.record["hp"] = mini(int(o.values.record["hp"]), 1)


const MOMENTS := ["free", "door", "menu", "map", "film", "talk", "fight", "links", "link", "fight menu", "fight pause", "volty", "result"]


## Each moment in each shape of the window: no error, and everything flat covers the window. With pictures for the eye.
func _sizes() -> void:
	for m: String in MOMENTS:
		root.size = SHAPES[0]
		var f := await _moment(m)
		_hear("%s begins" % m)
		_say(f != null, "sizes: \"%s\" is there" % m)
		if not f:
			continue
		for to: Vector2i in SHAPES + [SHAPES[0]]:
			root.size = to
			await p.round_(10)
			await process_frame
			await process_frame
			var all := root.get_visible_rect().size
			var bad := PortWindowWatch.flats(root).filter(func(x: PortFlat) -> bool: return x.is_visible_in_tree() and not (x.size * x.get_global_transform_with_canvas().get_scale()).is_equal_approx(all))
			_say(not bad, "%s at %s: every flat picture covers the window %s %s" % [m, to, all, bad.map(func(x: PortFlat) -> String: return "%s %s" % [PortWindowWatch.owner_of(x), x.size])])
			_hear("%s at %s" % [m, to])
			if folder:
				root.get_texture().get_image().save_png(folder.path_join("%s_%dx%d.png" % [m.replace(" ", "_"), to.x, to.y]))
	root.size = SHAPES[0]


const PAGES := ["Status", "Items", "Links", "Friends", "Settings", "Save", "Load", "Quit"]


## The pages behind the lines of the menu, and those behind a page, each in each shape of the window.
func _pages() -> void:
	for what: String in PAGES + ["Status, person", "Settings, controls"]:
		root.size = SHAPES[0]
		var f := await _moment("menu")
		var menu := f.page
		await p.picks(menu, PortByHand.line_of(menu, what.get_slice(",", 0)))
		await p.round_(30)
		if what == "Status, person":
			await p.tap("cross")
		elif what == "Settings, controls":
			(menu.above as PortSettings).over(PortControls.new())
		await p.round_(60)
		_say(f.page == menu and (menu.above != null or what == "Status"), "pages: \"%s\" is open: %s" % [what, p.where().left(90)])
		for to: Vector2i in SHAPES:
			root.size = to
			await p.round_(10)
			await process_frame
			await process_frame
			var all := root.get_visible_rect().size
			var bad := PortWindowWatch.flats(root).filter(func(x: PortFlat) -> bool: return x.is_visible_in_tree() and not (x.size * x.get_global_transform_with_canvas().get_scale()).is_equal_approx(all))
			_say(not bad, "%s at %s: every flat picture covers the window" % [what, to])
			_hear("%s at %s" % [what, to])
			if folder:
				root.get_texture().get_image().save_png(folder.path_join("page_%s_%dx%d.png" % [what.replace(", ", "_"), to.x, to.y]))
	root.size = SHAPES[0]


## In each moment, with turbo running all the time: controller out and in, another program in front, and F6 held while that happens. Afterwards the game goes on and nothing hangs.
func _held() -> void:
	for m: String in MOMENTS:
		var f := await _moment(m)
		if not f:
			_say(false, "held: \"%s\" is there" % m)
			continue
		PortTurbo.turn(true)
		await p.round_(20)
		await Wander.pad_out(p, 30)
		p.hands.button("cross", true)
		p.hands.button("L2", true)
		await p.round_(3)
		await Wander.pad_out(p, 30)
		_say(not PortPad.down("cross") and not PortPad.down("L2") and not PortPad._half, "%s: what was held when the controller was pulled out counts as let go" % m)
		await Wander.look_away(p, 30)
		PortTurbo.turn(false)
		var e := InputEventKey.new()
		e.physical_keycode = KEY_F6
		e.pressed = true
		Input.parse_input_event(e)
		await p.round_(3)
		var ran := PortTurbo.on
		f._turbo_since -= 1000                               # held for a second
		await Wander.look_away(p, 30)
		_say((ran or not is_instance_valid(f) or f.page != null) and not PortTurbo.on, "%s: turbo by a held F6 ends when another program comes to the front, for nobody tells that the key was let go" % m)
		var up := e.duplicate() as InputEventKey
		up.pressed = false
		Input.parse_input_event(up)
		await p.round_(3)
		PortTurbo.turn(false)
		_hear("%s, held" % m)
		var since := p.rounds
		var ends := p.ends.size()
		while p.rounds < since + 6000 and p.ends.size() == ends and is_instance_valid(f) and not (f.fight == null and f.may_open_menu()):
			_pushes(f)
			await p.goes_on()
			if m in ["film", "talk"] and p.rounds > since + 3000:
				break
		_say(p.ends.size() == ends, "%s: afterwards the game goes on; %s" % [m, p.where()])
		_hear("%s, afterwards" % m)


## Vibration: a pause and the halt of a blow hold it and give back what was left; another program in front and a missing controller only silence it while its time runs on.
func _shakes() -> void:
	var f := await _moment("free")
	PortPad.by_pad = true
	PortPad.shake(180, 128, true)
	_say(PortPad.motors and PortPad.motors[0] == 1.0 and absf(PortPad.motors[1] - 0.5) < 0.01 and PortPad.motors[2] > 2.9, "vibration: three seconds begin %s" % [PortPad.motors])
	await p.tap("start")
	var left := PortPad._shake_left
	_say(f.page is PortPause and not PortPad.motors and left > 0, "vibration: a pause stops it, %d ms are left" % left)
	OS.delay_msec(500)
	await p.tap("start")
	_say(not f.page and PortPad.motors and absf(PortPad.motors[2] * 1000 - left) < 20, "vibration: behind the pause it goes on for as long %s" % [PortPad.motors])
	root.propagate_notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	var silent := PortPad.motors.is_empty()
	PortPad.shake(180, 128)
	silent = silent and PortPad.motors.is_empty()
	OS.delay_msec(500)
	root.propagate_notification(Node.NOTIFICATION_APPLICATION_FOCUS_IN)
	_say(silent and PortPad.motors and PortPad.motors[2] < 2.6, "vibration: nothing while another program is in front, then the rest of its time %s" % [PortPad.motors])
	await Wander.pad_out(p, 5)
	_say(PortPad.motors and PortPad.motors[2] < 2.6, "vibration: a controller that comes back takes part in the rest %s" % [PortPad.motors])
	PortPad.still()
	OS.delay_msec(30)
	await p.tap("start")
	await p.tap("start")
	_say(PortPad.motors.is_empty(), "vibration: a pause does not bring back one that was ended")
	f = await _fight()
	PortPad.by_pad = true
	PortPad.shake(180, 128)
	f.fight.still = 6
	await p.round_(2)
	var held := PortPad.motors.is_empty() and PortPad._shake_left > 0
	await _until(func() -> bool: return f.fight.still <= 0, 30)
	await p.round_()
	_say(held and not PortPad.motors.is_empty(), "vibration: the halt of a blow holds it, then it goes on %s" % [PortPad.motors])
	PortPad.still()
	PortPad.by_pad = true
	var began := false
	await _volty_begins(f)
	for i in LONG:
		if not f.fight or not f.fight.blast:
			break
		began = began or not PortPad.motors.is_empty()
		await p.round_()
	_say(began, "vibration: the film of a volty attack orders one")
	_hear("vibration")


## Square and cross until the film runs.
func _volty_begins(f: PortField) -> void:
	for i in 20:
		(f.fight.led.actor as PortFighter).volty.points = PortVolty.FULL
		p.hands.button("square", true)
		p.hands.button("cross", true)
		var came := await _until(func() -> bool: return f.fight and f.fight.blast != null, 20)
		p.hands.button("square", false)
		p.hands.button("cross", false)
		if came:
			return
		await p.round_(20)
