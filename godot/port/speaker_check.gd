extends SceneTree
## Lines said by a copy of somebody, "2#101": exactly that figure moves its mouth and has the live picture, the one with number 0 stays as he is, and the name is the person's (Message_Start, Actor_Find).
##   godot --headless -s port/speaker_check.gd        The first three scenes are played up to the last of these lines, the button is pressed now and then; -- 506:10 660:3 takes others, one by one.

const ROUNDS := 20000              # for a scene, at most
const EVERY := 25                  # rounds between two presses
const ENOUGH := 100                # rounds of the last line, then the scene is left
const PROLOGUE := 8000.0           # a scene with this number in it ends at once the first time: only what the developers put before it has been done
## scene, its lines that name a copy, who says them; nobody else may have his mouth moved in them
const SCENES := [
	[501, 16, [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12], [0x650002, 0x6400b0, 1]],
	[605, 2, [1, 2, 3, 4, 5], [0x10002]],
	[514, 3, [8, 10, 11, 16], [0x10003]],
	[506, 10, [12, 14, 19], [0x10001]],
	[660, 3, [37, 39, 41, 42, 46, 47, 48], [0x100a2]],
	[760, 1, [0, 2], [0x10001]],
]

const LONG := "Heavy Guardsman"    # the longest name that stands over a line
var wrong := 0


## Begins; the rest has to wait for pictures.
func _initialize() -> void:
	_go()


## One line, OK or WRONG.
func _say(right: bool, what: String) -> void:
	wrong += int(not right)
	print("OK     " if right else "WRONG  ", what)


## Numbers of figures to read: person, or person#copy.
func _names(all: Array) -> String:
	return ", ".join(all.map(func(n: int) -> String: return "%d#%d" % [n & 0xffff, n >> 16] if n >> 16 else str(n)))


## The rules without a scene, then the scenes: the first three, or those named behind the "--".
func _go() -> void:
	await process_frame
	var data := ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	PortField.silent = true
	_rules()
	_pages()
	_buttons(data)
	_sides()
	var field := PortField.new()
	root.add_child(field)
	field.fights = false
	field.set_physics_process(false)
	field.set_process(false)
	if not field.start(data, Mods.new("", false), "a3", 1):
		quit(1)
		return
	_letters(field.people)
	_empty(field.people)
	_plates(field.people)
	var asked := OS.get_cmdline_user_args()
	for one: Array in SCENES.filter(func(x: Array) -> bool: return "%d:%d" % [x[0], x[1]] in asked) if asked else SCENES.slice(0, 3):
		await _scene(field, one)
	print("%d WRONG" % wrong)
	OS.kill(OS.get_process_id())


## Whom a line means, without any data.
func _rules() -> void:
	var m := PortMessage.new()
	root.add_child(m)
	var out := []
	for n in range(1, 6):
		m.start(0, [[0x650002, 2, 0x70000, 0x10000 | PortScripts.LEADER, PortScripts.LEADER], [{who = n, text = "?", wait = -1, key = true}]], func(who: int) -> String: return "person %d" % (who & 0xffff), 0x30014)
		out.append(m.speaker())
	_say(out == [0x650002, 2, 0x30014, 0x10001, 1], "speakers of a line: a copy, number 0, the script's own with his copy, a copy of the leader, the leader: %s" % _names(out))
	m.free()


## Pages on which nobody speaks, somebody only thinks, or the one who speaks has no figure, without any data.
func _pages() -> void:
	var m := PortMessage.new()
	root.add_child(m)
	m.is_there = func(who: int) -> bool: return who == 2
	var name_of := func(who: int) -> String: return "person %d" % who
	var page := {text = "?", wait = -1, key = true}
	var out := []
	for more: Dictionary in [{who = 0}, {who = 1}, {who = 1, shut = true}, {who = 2}]:
		m.start(0, [[2, 3], [page.merged(more)]], name_of, 0)
		out.append([m.speaker(), m.thought(), m._name.text])
	_say(out == [[0, false, ""], [2, false, "person 2"], [2, true, "person 2"], [3, false, ""]], "nobody speaks, he speaks, he thinks, he has no figure and so no name: %s" % [out])
	m.free()


## Signs of buttons in a text: one letter each for the pace, the name of the button in hand for the eye; and the lesson of the fights has them.
func _buttons(data: String) -> void:
	var text := "a %sb" % char(PortTextWords.FIRST_SIGN)
	for by_pad: bool in [true, false]:
		var called := PortControls.short("circle", by_pad)
		_say(PortTextWords.named(text, by_pad) == "a %sb" % called and PortTextWords.letters_named(text, 2, by_pad) == 2 and PortTextWords.letters_named(text, 3, by_pad) == 2 + called.length(), "the sign of the circle is written as %s" % called)
	var lessons: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(data.path_join("battle/scenes.json")))
	var found := {}
	var ours := {}                                       # words of the lessons that are others on the keyboard
	var bad := []                                        # texts that still speak of a button there, or whose letters are counted wrongly
	var stack: Array = [lessons]
	while stack:
		var x: Variant = stack.pop_back()
		if x is String:
			for by_pad: bool in [true, false]:
				var all := PortTextWords.named(x, by_pad)
				var counts := range(x.length() + 1).map(func(n: int) -> int: return PortTextWords.letters_named(x, n, by_pad))
				if counts[-1] != all.length() or range(x.length()).any(func(n: int) -> bool: return counts[n + 1] < counts[n]) or not by_pad and " button" in all:
					bad.append(all)
				if not by_pad and PortTextWords.has_signs(x):
					print("  keys: " + all.replace("\n", " / "))
			for w: String in PortTextWords.BY_KEYS:
				if w in x:
					ours[w] = true
			for l: String in x:
				if PortTextWords.button(l):
					found[PortTextWords.button(l)] = true
		elif x is Dictionary or x is Array:
			stack.append_array(x.values() if x is Dictionary else x)
	_say(found.size() == 6, "buttons the lessons name: %s" % ", ".join(found.keys()))
	_say(ours.size() == PortTextWords.BY_KEYS.size() and not bad, "with the keyboard the lessons speak of keys: %d of %d places, wrong: %s" % [ours.size(), PortTextWords.BY_KEYS.size(), bad])


## Larger and coloured letters in the middle of a line, a line elsewhere, and a text on paper without answers.
func _letters(p: PortPeople) -> void:
	var m := p.message
	var look := m._look
	if not look:
		_say(false, "the game's own speech is not there")
		return
	var page := {who = 0, text = "ab cd\nef", wait = -1, key = true, looks = [[1, 2.0, 2.0, 0], [3, 0, 0, 0x800000ff]], low = [156, 200], high = 64}
	m.start(0, [[], [page]], Callable(), 0)
	look.letters(4)
	var at := look._lines.map(func(x: PortFlat.Piece) -> Array: return [x.text, x.seen, snappedf(x.scale.x, 0.01), roundf(x.at.y + 32 * x.scale.y)])
	_say(str(at) == str([["a", 4, 0.7, 156.0], ["b ", 3, 2.0, 156.0], ["cd", 1, 0.7, 156.0], ["ef", 0, 0.7, 200.0]]), "larger letters are a piece of their own, all on one edge: %s" % [at])
	_say(look._lines[2].colours[0] == PortFlat.Thing.tone(0x800000ff) and look._lines[3].colours[0] == look._lines[2].colours[0] and look._lines[1].colours[0] == PortFlat.Thing.tone(PortSpeech.SAYS), "a colour lasts until the next one")
	p.message.close()
	p._ask({"5": [[], [{who = 0, text = "a note\nof two lines", wait = -1, key = true}]]}, 5, 0x10400)
	_say(look._paper != null and look._pen == null and m.up, "a note stands on paper, with nothing to choose")
	m.step(true)
	var deaf := m.up
	for i in 30:
		m.step(false)
	m.step(true)
	for i in PortMessage.PAPER_GOES:                     # the paper slides out first
		m.step(false)
	_say(deaf and not m.up, "the cross takes it away, but not at once")


## A page without letters: the name stands there for its time, a button ends it at once, and what waits one after the other is waited for.
func _empty(p: PortPeople) -> void:
	var m := p.message
	var rounds := func(page: Dictionary, press: int) -> int:
		m.start(0, [[1], [page]], func(_n: int) -> String: return "Jack", 1)
		var n := 0
		while m.up and n < 200:
			n += 1
			m.step(n == press)
		return n
	var page := {who = 1, text = "", wait = 60, key = true}
	m.start(0, [[1], [page]], func(_n: int) -> String: return "Jack", 1)
	_say(m.up and m._name.text == "Jack" and m._look != null and m._look.visible, "a line without letters shows the name")
	m.close()
	var all := [rounds.call(page, 0), rounds.call(page, 5), rounds.call({who = 1, text = "", wait = 10, key = false, rests = [[0, 20, false, false]]}, 0), rounds.call({who = 1, text = "", wait = 0, key = false}, 0)]
	_say(all[0] in [60, 61] and all[1] == 5 and all[2] in [30, 31, 32] and all[3] <= 2, "rounds of it: 60, until the button in round 5, 20 and 10, none: %s" % [all])


## The strip of a name stays for the next page of the same one, another one opens while the old one goes, and after the end it goes by itself.
func _plates(p: PortPeople) -> void:
	var look := p.message._look
	for i in 20:                                         # what the pages before have left
		look._plates_step()
	look.speaks = 5
	look.name_left = true
	look.say("A", "x")
	for i in 40:
		look.step()
	var one := look._plate
	_say(one.strip.size.x == 256 and one.strip.scale.x == 1 and is_equal_approx(one.name.colours[0].a, 1), "the strip is open and the name there after 40 rounds")
	look.say("A", "y")
	_say(look._plate == one and one.strip.size.x == 256, "the next page of the same one keeps it")
	look.speaks = 6
	look.say("A", "y")
	look.step()
	_say(look._plate != one and look._plate.strip.size.x < 26 and one.gone == 1 and one in look._going, "somebody else with that name gets a new one while the old one goes")
	for i in 6:
		look.step()
	_say(look._going.is_empty() and look._names.pieces.size() == 2, "the old one is gone after 7 rounds")
	one = look._plate
	look.close()
	look._plates_step()
	look.say("A", "z")
	look.step()
	_say(look._plate == one and one.gone < 0 and look._going.is_empty(), "wanted again while it goes it stays")
	look.close()
	for i in 8:
		look._process(1 / 60.0)
	_say(not look.visible and look._plate == null and look._names.pieces.is_empty(), "after the end it goes by itself")
	for x: Array in [[true, "A", -300.0, 256], [false, "A", 44.0, 256], [true, LONG, -300.0, 0], [false, LONG, 0.0, 0]]:      # at the left; name; where the strip begins and how wide it is, 0 = by the name
		var wide: int = x[3] if x[3] else int(look.flat.wide(LONG, PortSpeech.LETTERS.x)) + 60
		var from: float = x[2] if x[2] else 300.0 - wide
		look.name_left = x[0]
		look.say(x[1], "x")
		var half := []
		for i in 12:
			look.step()
			if i == 5:
				half = [look._plate.strip.at.x, look._plate.strip.size.x]
		var strip := look._plate.strip
		_say(half == [from, 128.0], "%s at the %s: after 6 rounds the left half of its strip is there: %s" % [x[1], "left" if x[0] else "right", half])
		_say(strip.at.x == from and is_equal_approx(strip.size.x * strip.scale.x, wide), "and in the end it is %d wide from %d on" % [wide, from])
		look.close()
		for i in 8:
			look._process(1 / 60.0)


## Sides of the pictures of several speakers, places counted from the middle, below 0 = at the right.
func _sides() -> void:
	_say(PortBusts.sides([5.0]) == [0] and PortBusts.sides([-5.0]) == [1] and PortBusts.sides([0.0]) == [0], "one speaker: the side where he stands")
	_say(PortBusts.sides([-5.0, 5.0]) == [1, 0] and PortBusts.sides([3.0, 5.0]) == [1, 0], "two speakers: one on each side, even if both stand on the same")
	_say(PortBusts.sides([-5.0, 4.0, 5.0]) == [1, 0, 0], "three speakers: the third goes with whom he is nearer to")


## Plays one scene: whose mouth is told to move and whose live picture is up while one of the lines stands there. Pictures are made only with a screen.
func _scene(field: PortField, one: Array) -> void:
	field.state.flags.fill(0)
	field.people.scripts.runs.clear()
	field.people.scene_over()
	field.enter("a3", 1)
	field.people.play_scene(one[0], one[1])
	var again: bool = field.people._of_scene.get(str(one[1]), {}).get("", []).has(PROLOGUE)
	var talked := {}
	var lines := {}
	var all := {}
	var pictures := {}
	var missing := {}
	var badly := []
	for i in ROUNDS:
		if not field.people.scripts.running(1, -1):
			if not again:
				break
			again = false
			field.people.message.close()
			field.state.flags.fill(0)
			field._physics_process(1.0 / 60)
			field.people.play_scene(one[0], one[1], false)
		field._talk = i % EVERY == 0
		field._physics_process(1.0 / 60)
		if field._busy or i % 60 == 0:
			await process_frame
		var m := field.people.message
		if not m.up:
			continue
		all["%d.%d" % [m.of_scene, m.line]] = true
		if m.of_scene != one[1] or not m.line in one[2]:
			continue
		lines[m.line] = lines.get(m.line, 0) + 1
		if lines.size() == one[2].size() and lines[m.line] > ENOUGH:
			break
		var who := m.speaker()
		if not field.people._walker(who):
			missing[who] = true
		if m._name.text and m._name.text != field.people.names.get(str(PortPeople.file_of(who)), ""):
			badly.append([_names([who]), m._name.text])
		for p: PortPeople.One in field.people.ones.values():
			if p.actor and p.actor.face and p.actor.face.talks:
				talked[p.id] = true
		if field.jack.face and field.jack.face.talks:
			talked[1] = true
		for b: PortBusts.Bust in field.people.busts._all:
			if b and b.leaves < 0:
				pictures[b.who] = true
	var place := "%d:%d" % [one[0], one[1]]
	var right: bool = one[3].all(func(n: int) -> bool: return talked.has(n)) and talked.keys().all(func(n: int) -> bool: return n in one[3])
	_say(right, "%s in %d of %d lines the mouths move of: %s (wanted %s)" % [place, lines.size(), one[2].size(), _names(talked.keys()), _names(one[3])])
	_say(not badly, "%s a copy has the name of its person %s" % [place, badly.slice(0, 3)])
	print("       live pictures of: %s; speakers without a figure: %s%s" % [_names(pictures.keys()), _names(missing.keys()), "" if lines else "; lines seen: %s" % [all.keys()]])
