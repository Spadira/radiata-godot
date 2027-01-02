extends SceneTree
## Does every sign at a fighter (signs.gd) come, stay as long as it should and go again? Each of the nine ailments, the full gauge, healing, the flash of a just guard, coming back to life, the words of a link and its box;
## an ailment also ends with a defeat and with the fight, and a volty film hides all.
##   Godot --rendering-driver opengl3 --path godot -s port/signs_check.gd [-- FOLDER]      with FOLDER a picture of each is saved there; --headless works too, without looking at pixels

const WITHOUT_END := 200           # rounds: longer than any opening movement; whatever is still there then lasts
const LONGEST := 400               # rounds in which everything that ends must be gone, its last sparks too

var field: PortField               # the game
var fight: PortFight               # its fight
var _wrong := 0                    # what failed
var _folder := ""                  # for pictures


## Begins with the next picture.
func _init() -> void:
	_go.call_deferred()


## Makes a fight in the wood, stops it, and moves only the signs.
func _go() -> void:
	var args := OS.get_cmdline_user_args()
	_folder = args[0] if args else ""
	var data := ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	PortField.silent = true
	field = PortField.new()
	root.add_child(field)
	field.fights = true
	field.start(data, Mods.new("", true), "12", 1)
	field.state.clock = 12 * 216000
	field.hand_out()
	field.people.days.back = field.people.room
	field.people.days.fight = {room = 0x12, by = -1, makes_room = false, against = [], music = 0, surprise = false, rules = PortFightEnd.WILD, order = []}
	field.people.days.against(1022, 0, PackedInt64Array([160, 20, 1]))
	field.people.days.fighting = true
	for i in 900:
		await physics_frame
		if field.fight and i > 200:
			break
	fight = field.fight
	if not fight:
		print("signs_check: 1 WRONG: no fight")
		quit(1)
		return
	field.set_physics_process(false)
	var jack := fight.led.actor as PortFighter
	var foe: PortFighter = fight.fighters.filter(func(f: PortFight.Fighter) -> bool: return f.side != 0)[0].actor
	for a: PortFighter in [jack, foe]:
		a.effects.ailment = 0
		for which in range(PortSigns.PARALYZED, PortSigns.CURSED + 1):
			var what := "ailment %d of %d" % [which, a.id]
			a.effects.ailment = which
			_rounds(1)
			_say(_has(a, which), what + " is seen")
			_say(fight.signs.heard.size() == 1, what + " is heard")
			_rounds(30)
			await _picture("ill_%d_%d" % [a.id, which])
			_rounds(WITHOUT_END)
			_say(_has(a, which), what + " stays while it lasts")
			var clouded := fight.signs.blinded
			_say(clouded == (a == jack and which == PortSigns.BLIND and fight.signs.shows()), what + (" clouds the player's sight" if clouded else " leaves the sight clear"))
			a.effects.ailment = 0
			_rounds(1)
			_say(not _has(a, which) and fight.signs.heard.size() == 1, what + " ends, with its noise")
			_say(not fight.signs.blinded, what + " no longer clouds the sight")
			var to_go := _until_gone()
			_say(to_go < LONGEST, what + " is gone after %d rounds" % to_go)
			_rounds(30)
			_say(not a.paint or a.paint.over(0).values().all(func(v: float) -> bool: return v == 0), what + " leaves no colour behind")
	jack.effects.ailment = PortSigns.PETRIFIED               # two at once and one after the other
	_rounds(31)
	var arms: PortWeapons = fight.led.arms
	_say(not arms or _stone(arms, jack) == 1, "his weapon turns to stone with him")
	jack.effects.ailment = PortSigns.POISONED
	_rounds(1)
	_say(_has(jack, PortSigns.POISONED) and not _has(jack, PortSigns.PETRIFIED), "one ailment takes the place of another")
	foe.effects.ailment = PortSigns.CONFUSED
	_rounds(5)
	foe.defeated = true
	_rounds(1)
	_say(not _has(foe, PortSigns.CONFUSED), "who falls has no sign any more")
	foe.defeated = false
	foe.effects.ailment = PortSigns.FROZEN
	_rounds(31)
	foe.defeated = true
	foe.effects.ailment = PortEffects.DEFEATED
	_rounds(31)
	_say(not foe.paint or foe.paint.over(0).values().all(func(v: float) -> bool: return v == 0), "who falls frozen loses the colour of ice where he lies")
	foe.defeated = false
	foe.effects.ailment = 0
	jack.effects.ailment = 0
	_rounds(31)
	_say(not arms or _stone(arms, jack) == 0, "and the weapon is as before")
	await _men_fall(jack)
	_until_gone()
	foe.gauge = 100
	jack.gauge = 100
	_rounds(WITHOUT_END)
	print("  the opponent %s use a volty attack" % ("can" if foe.can_volty() else "cannot"))
	_say(_has(foe, "full") == foe.can_volty(), "a full gauge is seen at who can use it")
	_say(not _has(jack, "full"), "not at Jack")
	await _picture("full")
	foe.gauge = 0
	_say(_until_gone() <= 21, "it fades within 20 rounds")
	for once: String in ["guarded", "back", "healed", "cured", "boxed"]:
		jack.signs_due.append(once)
		_rounds(1)
		_say(fight.signs.all.size() == 1, "%s is seen" % once)
		_rounds(10)
		await _picture(once)
		var left := _until_gone()
		_say(left < LONGEST, "%s is gone after %d rounds" % [once, left + 11])
	await _blindness(jack)
	_arrow_and_square(jack)
	_brought_along(jack)
	_figures_heard(jack)
	_stone_and_ice(jack)
	_box(jack)
	jack.effects.ailment = PortSigns.CURSED
	_rounds(50)
	fight.close()
	_rounds(1)
	_say(_has(jack, PortSigns.CURSED), "a curse outlasts the fight, and so does its sign")
	jack.effects.ailment = PortSigns.CONFUSED
	_rounds(50)
	fight.close()
	_rounds(1)
	_say(not _has(jack, PortSigns.CONFUSED), "confusion ends with the fight, and its sign")
	print("signs_check: %d WRONG" % _wrong)
	PortStock.clear()  # Standalone checks bypass main._exit_tree().
	quit(int(_wrong > 0))


## The three men over a confused head come loose at the end, rise a little, fall and lie on the ground before they have faded.
func _men_fall(jack: PortFighter) -> void:
	_until_gone()
	jack.effects.ailment = PortSigns.CONFUSED
	_rounds(50)
	jack.effects.ailment = 0
	_rounds(1)
	var loose: PortLoosePieces = fight.signs.all[0].loose if fight.signs.all else null
	if not loose:
		_say(not fight.signs.shows(), "nothing comes loose")
		return
	var first: Array = loose.lying()
	_rounds(5)
	await _picture("men_5")
	var then: Array = loose.lying()
	_say(first[1].size() == 3 and range(3).all(func(i: int) -> bool: return then[1][i].y < first[1][i].y), "three men fly up")
	_rounds(10)
	await _picture("men_15")
	_rounds(13)
	await _picture("men_28")
	var last: Array = loose.lying()
	_say(last[0] == 3, "all three lie on the ground: %s" % [last])
	_say(_until_gone() < LONGEST, "and are gone")


## Who leads is blind: the picture gets coarse within 60 rounds, clears at once when he is cured, and breaks into pieces that are gone soon; another one's blindness does nothing to it.
func _blindness(jack: PortFighter) -> void:
	var sheet := PortBlindSight.new()
	jack.effects.ailment = PortSigns.BLIND
	_rounds(1)
	_say(fight.signs.blinded, "the one who is led is blind: the picture gets coarse")
	for i in 59:
		sheet.step(fight.signs.blinded, false)
	var nearly: float = (sheet.material as ShaderMaterial).get_shader_parameter("amount")
	sheet.step(fight.signs.blinded, true)
	_say(nearly < 1 and is_equal_approx(nearly, (sheet.material as ShaderMaterial).get_shader_parameter("amount")), "not wholly after 59 rounds, and not more while the world stands")
	sheet.step(fight.signs.blinded, false)
	_say(sheet.visible and is_equal_approx((sheet.material as ShaderMaterial).get_shader_parameter("amount"), 1), "wholly after 60")
	jack.effects.ailment = 0
	_rounds(1)
	sheet.step(fight.signs.blinded, false)
	_say(not fight.signs.blinded and not sheet.visible, "cured: it is clear at once")
	_say(fight.signs.all.any(func(s: PortSigns.Sign) -> bool: return s.breaks), "and pieces fly")
	_rounds(8)
	await _picture("breaks")
	_say(_until_gone() < 120, "which are gone within two seconds")
	sheet.free()
	jack.effects.ailment = PortSigns.BLIND
	jack.effects.lasted = 100
	fight.signs.heard.clear()
	_rounds(3)
	_say(fight.signs.blinded and fight.signs.heard.is_empty(), "brought along into the fight: coarse, without a sound")
	var band: PortMark = fight.signs._held[jack][PortSigns.BLIND].mark
	_say(not band or _parts_seen(band) == 0, "and the band before his own eyes is not seen")
	jack.effects.ailment = 0
	jack.effects.lasted = 0
	_until_gone()
	fight.led = null
	var by := jack.by_hand
	jack.by_hand = false
	jack.effects.ailment = PortSigns.BLIND
	_rounds(5)
	_say(not fight.signs.blinded, "somebody who is not led by hand leaves the picture clear")
	jack.effects.ailment = 0
	_until_gone()
	jack.by_hand = by
	fight.led = fight.fighters.filter(func(f: PortFight.Fighter) -> bool: return f.actor == jack)[0]


## The sparks of an Arrow Link at a wall stay until they are told to go; the camera of a Square Link stands while they whirl and follows again within 60 rounds.
func _arrow_and_square(jack: PortFighter) -> void:
	var link := PortLinks.Link.new()
	fight.signs.tell(["sparks", link, jack])
	_rounds(WITHOUT_END)
	_say(not fight.signs.shows() or fight.signs.all.size() == 1, "sparks fly as long as he runs against the wall")
	fight.signs.tell(["sparks end", link, jack])
	_say(_until_gone() < 60, "and end when he is off it")
	fight.camera.stand()
	var was := Vector3(100, 0, 0)
	for i in 50:
		was = fight.camera.target_of(Vector3.ZERO, was)
	_say(was.x == 100, "the target of the camera stands during the whirl")
	fight.signs.tell(["whirl end", link, jack])
	for i in 60:
		was = fight.camera.target_of(Vector3.ZERO, was)
	_say(is_equal_approx(fight.camera.stays, PortFightCamera.KEEPS) and was.length() < 1, "60 rounds after it he is followed again")


## Paralyzed or bound since before the fight: no movement is ordered for the figure, so all its parts are seen as they are made (1363); the last sparks come from the middle of his body (1362).
func _brought_along(jack: PortFighter) -> void:
	if not fight.signs.shows():
		return
	for x: Array in [[PortSigns.PARALYZED, 5], [PortSigns.BOUND, 4]]:
		jack.effects.ailment = x[0]
		jack.effects.lasted = 100
		_rounds(3)
		var s: PortSigns.Sign = fight.signs._held[jack][x[0]]
		_say(_parts_seen(s.mark) == x[1], "ailment %d brought along: %d of %d parts are seen" % [x[0], _parts_seen(s.mark), x[1]])
		jack.effects.ailment = 0
		jack.effects.lasted = 0
		_rounds(1)
		_say(not s.mark.bare and s.mark._moves.now % PortMoves.SET == 2, "its end is a movement again")
		_say(s.how.at == PortSigns.MIDDLE, "and comes from the middle of his body")
		_until_gone()


## The figures of the signs order noises beside their movements (1360), and the ring of a barrier comes again and again with its noise (1361).
func _figures_heard(jack: PortFighter) -> void:
	if not fight.signs.shows():
		return
	var noises := fight.missiles.noises
	for x: Array in [["healed", 1], ["cured", 1], ["back", 1], ["guarded", 1], ["guarded", 1]]:
		var before: int = noises.done.get(PortFigureNoises.NOISE, 0)
		jack.signs_due.append(x[0])
		_rounds(1)
		_until_gone()
		_say(noises.done.get(PortFigureNoises.NOISE, 0) - before == x[1], "%s: its figure is heard %d times" % [x[0], noises.done.get(PortFigureNoises.NOISE, 0) - before])
	var began: int = noises.done.get(PortFigureNoises.NOISE, 0)
	fight.signs._hold(jack, "barrier")
	var ring: PortMark = fight.signs._held[jack]["barrier"].mark
	var again := 0
	for i in 200:
		var was := ring._moves.time
		fight.signs._go_on(fight.signs.all.duplicate())
		again += int(ring._moves.time < was)
	_say(again >= 2 and noises.done.get(PortFigureNoises.NOISE, 0) - began == again + 1, "the barrier: its ring came again %d times, heard %d times" % [again, noises.done.get(PortFigureNoises.NOISE, 0) - began])
	fight.signs._let_go(jack, "barrier", false)
	_until_gone()


## The stone is turned as he is and stands round the middle of his body, and the face on the ice grows less than the ice (1364).
func _stone_and_ice(jack: PortFighter) -> void:
	if not fight.signs.shows():
		return
	var was := jack.heading
	jack.heading = 1.0
	jack.effects.ailment = PortSigns.PETRIFIED
	_rounds(3)
	var stone: PortMark = fight.signs._held[jack][PortSigns.PETRIFIED].mark
	_say(stone.turned.has(PortSigns.STONE) and is_equal_approx(absf(angle_difference(stone.turned[PortSigns.STONE].get_euler().y, 0)), 1), "the stone is turned as he is")
	jack.effects.ailment = 0
	_until_gone()
	jack.effects.ailment = PortSigns.FROZEN
	_rounds(3)
	var ice: PortMark = fight.signs._held[jack][PortSigns.FROZEN].mark
	var by: float = fight.signs.measure(jack)[0]
	_say(ice.swells[0] == PortSigns.ICE_FACE and (ice.swells[1] * by).is_equal_approx(ice.made_large(PortSigns.ICE_FACE) * (1 + (by - 1) * 0.8)), "the face on the ice grows by 0.8 of what he is larger")
	jack.effects.ailment = 0
	_until_gone()
	jack.heading = was


## A box of four: whoever stands in it is inside only when its members go round him in the order of their places, as the original asks (1365).
func _box(jack: PortFighter) -> void:
	var link := PortLinks.Link.new()
	for p: Vector3 in [Vector3(-100, 0, -100), Vector3(100, 0, -100), Vector3(-100, 0, 100), Vector3(100, 0, 100)]:
		var one := PortFighter.new()
		one.at = p
		link.members[link.members.find(null)] = one
	var foe := PortFighter.new()
	(link.members[0] as PortFighter).target = foe
	var one_way := PortSigns.inside(link)
	var second: PortFighter = link.members[1]
	link.members[1] = link.members[2]
	link.members[2] = second
	_say(one_way != PortSigns.inside(link), "inside the box only one way round")
	foe.at = Vector3(300, 0, 0)
	_say(not PortSigns.inside(link), "beside it nobody is inside")
	(link.members[0] as PortFighter).target = null


## How many parts of a figure are seen now.
func _parts_seen(m: PortMark) -> int:
	m.show_between(1.0, Basis.IDENTITY)
	return m._figure._meshes.values().filter(func(x: Node3D) -> bool: return x.is_visible_in_tree()).size() if m.is_visible_in_tree() else 0


## So many rounds of the signs alone. The noises are those of the last one.
func _rounds(n: int) -> void:
	for i in n:
		fight.signs.step()


## Rounds until nothing is seen any more.
func _until_gone() -> int:
	var n := 0
	while fight.signs.all and n < LONGEST:
		_rounds(1)
		n += 1
	return n


## Does he have that sign, and is its figure there?
func _has(f: PortFighter, kind: Variant) -> bool:
	return fight.signs._held.get(f, {}).has(kind) and (not fight.signs.shows() or fight.signs._held[f][kind].mark != null and not fight.signs._held[f][kind].mark.over)


## Tells what does not hold.
func _say(good: bool, what: String) -> void:
	if not good:
		_wrong += 1
	if what:
		print(("  " if good else "WRONG ") + what)


## The game as it looks now.
func _picture(called: String) -> void:
	if not _folder or DisplayServer.get_name() == "headless":
		return
	for i in 2:
		await process_frame
	fight.show_between(1.0)
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(_folder.path_join(called + ".png"))


## How far what he holds has gone over into other colours, 0 to 1.
func _stone(arms: PortWeapons, who: PortFighter) -> float:
	arms.show_with(who, 1)
	var most := 0.0
	for o: Node in arms.find_children("*", "Node3D", true, false):
		most = maxf(most, o.get_meta("gone", 0.0))
	return most
