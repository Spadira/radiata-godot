extends "res://port/story_check.gd"
## What the guides of radiata-decomp (docs/quests.csv, mainline.csv, recruiting.csv) say of the order of things, asked of the game itself:
## FIGHTS=1 -s port/guides_check.gd -- - 0 [PART ..]      (without FIGHTS=1 part unhurt is wrong; all parts take a quarter of an hour)   PART = letter, choice, guild, hour, door, unhurt, shops; none = all. The first two words keep the place of those of story_check.
## Every line of TABLE names what is on before, what is done, and what has to be so afterwards. Scenes are begun as the game begins them; only the choice (516, 650) and the fights are entered straight.

const DIRECTOR := 2                # plan of person 265 that watches the days in the guild
const HOUR := PortState.HOUR
const JOBS := 0x1d4c               # state of job 1, two flags for each: 1 offered or taken, 2 done, 3 failed
const LETTER := 31                 # the Written Request of job 10
const NUMBER := 19                 # variable: the job he has
const EVERY := [1, 2, 3, 4, 7, 10, 12, 13, 14, 15, 17, 18]      # those that can be open at the choice

## [part, what, flags on, hour, what is done, what follows]. Done: "enter ROOM", "wait HOURS". Follows: scene that begins ("" = none), or {flag: value}.
const TABLE := [
	["letter", "513.9 and job 10 are over: Nocturne speaks to Jack", [0x11da, 0x12a8], 12, "enter 307", "432.1"],
	["letter", "without job 10 he does not", [0x11da], 12, "enter 307", ""],
	["letter", "nor without 513.9", [0x12a8], 12, "enter 307", ""],
	["letter", "the letter to the ball comes when Jack is out by day", [0x7c7], 12, "wait 1", {0x7c8: 1}],
	["letter", "it waits while a side story runs, as after an Okay to Nocturne", [0x7c7, 0x1197], 12, "wait 1", {0x7c8: 0}],
	["letter", "and at night", [0x7c7], 22, "wait 1", {0x7c8: 0}],
	["letter", "at home with the letter there: Leonard comes", [0x7c8], 12, "enter 2f2", "512.1"],
	["hour", "two jobs are done: from 7:00 on Thanos calls the squad", [0x116a], 6, "wait 2", {0x116b: 1}],
	["hour", "after 15:00 he does not", [0x116a], 14, "wait 2", {0x116b: 0}],
	["hour", "the next morning he does again", [0x116a], 14, "wait 18", {0x116b: 1}],
	["hour", "not before both jobs are done", [0x116a, 0x125b], 8, "wait 1", {0x116b: 0}],
]

## What scene 516.4 (words 495 to 871) takes from each shopkeeper and what it gives him then, numbers of things. It is the same on both sides.
const GOODS := {
	112: [[81, 97, 101, 114, 122, 141, 142, 155, 319, 320], [82, 90, 102, 110, 123, 137, 160, 143, 323, 324]],
	116: [[114, 119, 102, 141, 136, 123, 320, 321], [118, 109, 121, 134, 139, 326, 327]],
	130: [[97, 92, 82, 155, 156, 160, 321, 322], [94, 89, 88, 148, 154, 149, 327, 332]],
	115: [[617, 618, 619, 620, 625], [617, 618, 619, 620, 625, 628]],
	124: [[823, 824, 825, 826, 827, 828, 852, 868], [823, 824, 825, 826, 827, 828, 829, 830, 852, 868]],
	165: [[81, 97, 95], [90, 100, 110, 117, 137, 140, 160, 158, 324, 331]],
	195: [[823, 824, 832, 834, 833, 859, 861, 867], [823, 824, 825, 826, 827, 828, 830, 841, 842, 867, 862, 868]],
	212: [[823, 824, 827, 829, 832, 838, 852, 858, 856, 866, 584, 586], [827, 829, 832, 833, 834, 835, 836, 837, 838, 839, 840, 866, 856]],
	214: [[], [92, 102, 136, 143, 163, 144, 322, 323, 89, 88, 110, 134, 154, 327, 332]],
	224: [[], [848, 850, 856]],
	131: [[], [737]],
	304: [[823, 832, 833, 834, 838, 866, 867], [826, 830, 841, 842, 853, 868, 866, 867, 781]],
}

var _wrong := 0                    # lines that are not as they should be
var _cases := 0                    # and how many were tried


## One result.
func _is(what: String, here: Variant, there: Variant) -> void:
	_cases += 1
	_wrong += int(here != there)
	print("%s  %s: %s%s" % ["right" if here == there else "WRONG", what, here, "" if here == there else ", should be %s" % [there]])


## All parts, or those asked for.
func _go() -> void:
	var asked := OS.get_cmdline_user_args().slice(2)
	await process_frame
	var data := ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	field = PortField.new()
	root.add_child(field)
	field.start(data, Mods.new(data.path_join("../mods"), false), "a3", 1)
	_quiet()
	for line: Array in TABLE:
		if not asked or line[0] in asked:
			await _line(line)
	if not asked or "letter" in asked:
		await _closed_by_the_ball()
	if not asked or "choice" in asked:
		await _choice()
	if not asked or "guild" in asked:
		await _nothing_given_up()
	if not asked or "door" in asked:
		await _bridge()
	if not asked or "unhurt" in asked:
		await _unhurt()
	if not asked or "shops" in asked:
		await _shops()
	print(preload("res://port/verdict.gd").line("guides_check", _cases, _wrong))
	OS.kill(OS.get_process_id())


## A game in the middle of the story in which only these flags are on, outside in the town, at this hour.
func _fresh(on: Array, hour := 12) -> void:
	await process_frame
	began = Time.get_ticks_msec()
	time = 600000
	field.people.scripts.runs.clear()
	field.people.scene_over()
	field.new_game()
	field.people.scripts.runs.clear()
	field.people.scene_over()
	field.state.flags.fill(0)
	field.state.party.assign([[1, false]])
	field.state.set_flag(0x3f5, 0, 1)                    # he is in the guild
	for n: int in on:
		field.state.set_flag(n, 0, 1)
	field.state.clock = 40 * PortState.DAY + hour * HOUR
	field.people.days.new_day()
	field.people.begin_day()
	field.people.ones[PortDays.EVENT].weight = 0
	field.people.give_plan(field.people.ones[PortDays.EVENT], DIRECTOR, 5)
	field.enter("1f5", 1)


## The scene that runs, "" = none.
func _scene() -> String:
	var run := field.people.scripts.running(1, -1)
	return "%d.%d" % [field.people.scene, run.number] if run else ""


## One line of the table.
func _line(line: Array) -> void:
	await _fresh(line[2], line[3])
	_rounds(60)
	if line[4].begins_with("enter "):
		field.enter(line[4].get_slice(" ", 1), 1)
		_rounds(300)
	else:
		for quarter in 4 * int(line[4].get_slice(" ", 1)):
			field.state.clock += HOUR / 4
			_rounds(12)
	if line[5] is String:
		_is(line[1], _scene(), line[5])
		return
	for n: int in line[5]:
		_is("%s (flag %x)" % [line[1], n], field.state.flags[n], line[5][n])


## 512.1 to 512.3 are played: after them Nocturne has nothing to say.
func _closed_by_the_ball() -> void:
	await _fresh([0x7c8, 0x11da, 0x12a8])
	field.enter("2f2", 1)
	_rounds(300)
	await _play()
	_is("the ball has begun: Nocturne's letter is over for good (flag 11da)", field.state.flags[0x11da], 0)
	field.people.scripts.runs.clear()
	field.people.scene_over()
	field.state.flags[0] = 0
	field.enter("307", 1)
	_rounds(300)
	_is("and entering the club begins nothing", _scene(), "")


## Every job open, one of them in hand, and the two ways of the choice: which ones are over then.
func _choice() -> void:
	for c: Array in [
			["the humans", 1, [[516, 2]], 2, {2: 3}],
			["the humans", 1, [[516, 2]], 17, {2: 0}],
			["the next day among the humans", 1, [[650, 1]], 17, {17: 3}],
			["the next day among the humans", 1, [[650, 1]], 4, {17: 0}],
			["the others", 2, [[516, 4]], 10, {}]]:
		await _fresh([])
		side = c[1]
		for n: int in EVERY:
			field.state.set_flag(JOBS + 2 * (n - 1), 1, 1)
		field.state.vars[NUMBER] = c[3]
		field.state.set_flag(0x327, 0, 1)
		field.state.things.get_or_add(1, {})[LETTER] = 1
		for scene: Array in c[2]:
			field.people.play_scene(scene[0], scene[1], false)
			await _alone(scene[0], scene[1])
		var now := {}
		for n: int in EVERY:
			var how := field.state.flag(JOBS + 2 * (n - 1), 1)
			if how != 1:
				now[n] = how
		if c[1] == 2:
			_is("%s, with job 10 in hand: Ursula's letter is taken away and flag 327 is off" % c[0], [int(field.state.things.get(1, {}).get(LETTER, 0)), field.state.flags[0x327]], [0, 0])
			_is("       its number stays, though nobody takes a report", field.state.vars[NUMBER], c[3])
			continue
		_is("%s, with job %d in hand: only these are over" % [c[0], c[3]], now, c[4])
		_is("       what he has in hand", field.state.vars[NUMBER], 0 if c[3] in c[4] else c[3])


## Plays this script of a scene to its end, and not what follows it. Gives the rounds in which the player could have opened the menu, and so saved.
func _alone(scene: int, number: int) -> int:
	var free := 0
	for i in 60000:
		if not field.people.scripts.running(1, number) or field.people.scene != scene:
			break
		if i % 5 == 0:
			field._talk = true
			_choose()
		if field.people.show and field.people.show.film and field.people.show.film_at > 2:
			field.people.show.end_film()
		_step()
		free += int(field.may_open_menu())
		if i % 60 == 0 or field._busy:
			await process_frame
	return free


## The night of the choice (516.2, which starts 516.4) on either side: what every shopkeeper has before and after.
func _shops() -> void:
	for way in [1, 2]:
		await _fresh([])
		side = way
		var before := {}
		for who: int in field.state.things:
			before[who] = field.state.things[who].keys()
		field.people.play_scene(516, 2, false)
		var free := await _alone(516, 2)
		var name: String = ["the humans", "the others"][way - 1]
		_is("%s: rounds in which he could save or walk away during the choice" % name, free, 0)
		for who: int in GOODS:
			var want: Array = before.get(who, []).filter(func(n: int) -> bool: return not n in GOODS[who][0])
			for n: int in GOODS[who][1]:
				if not n in want:
					want.append(n)
			want.sort()
			var had: Array = before.get(who, [])
			had.sort()
			var has: Array = field.state.things.get(who, {}).keys()
			has.sort()
			_is("%s, keeper %d: %s becomes" % [name, who, had], has, want)
		var others := field.state.things.keys().filter(func(who: int) -> bool: return who > 111 and not who in GOODS and before.get(who, []) != field.state.things[who].keys())
		_is("%s: other people from 112 on whose goods changed" % name, others, [])


## With a job in hand the page shows its sheet and nothing else: no button gives the job up.
func _nothing_given_up() -> void:
	await _fresh([])
	field.set_meta("pages", true)
	for n: int in EVERY:
		field.state.set_flag(JOBS + 2 * (n - 1), 1, 1)
	field.state.vars[NUMBER] = 4
	for order: Array in [["yes"], ["no", "yes"], ["down", "yes", "yes"], ["no", "no", "down", "yes"], ["R1", "up", "L1", "no", "start", "map", "yes"]]:
		var got := []
		field._show_page(PortJobPage.open(field), func(a: Variant) -> void: got.append(a))
		for i in 6000:
			if not field.page or field.page._left_of < 0:
				break
			await process_frame
		for button: String in order:
			if field.page:
				field.page.act(button)
				await process_frame
		_is("the page with a job in hand, after %s" % ", ".join(order), [field.state.vars[NUMBER], field.state.flag(JOBS + 6, 1), field.page == null], [4, 1, true])
		if field.page:
			field.page.queue_free()
			field.page = null
	field.remove_meta("pages")


## Door 5 of the bridge room.
func _bridge() -> void:
	for on in [0, 1]:
		await _fresh([0x3fa] if on else [])
		field.enter("8", 1)
		_rounds(30)
		_is("mark 3fa is %d: door 5 of room 8 leads to room" % on, field.door_now(5)[2], "4" if on else "7")


## Who loses no HP in his scene: the fight is ordered by the scene itself.
func _unhurt() -> void:
	for c: Array in [[652, 2, 10], [753, 2, 10], [755, 3, 262]]:
		await _fresh([])
		field.people.play_scene(c[0], c[1], false)
		for i in 60000:
			if field.fight and field.fight.fighters:
				break
			if i % 5 == 0:
				field._talk = true
				_choose()
			_step()
			if i % 60 == 0 or field._busy:
				await process_frame
		var who: Array = field.fight.fighters.filter(func(f: PortFight.Fighter) -> bool: return f.id == c[2]) if field.fight else []
		if not who:
			_is("%d.%d: %d is in the fight" % c, false, true)
			continue
		var f: PortFight.Fighter = who[0]
		var had: int = f.values.record["hp"]
		var others: Array = field.fight.fighters.filter(func(o: PortFight.Fighter) -> bool: return o.side != f.side)
		_is("%d.%d: %d cannot be hurt" % c, (f.actor as PortFighter).unhurt, true)
		for i in 3600:
			if not field.fight:
				break
			for o: PortFight.Fighter in others:              # they have to last, and the computer leads all of them
				o.values.record["hp"] = maxi(int(o.values.record["hp"]), 1000)
			_fights(i)
			_step()
			if i % 60 == 0:
				await process_frame
		_is("       after a minute of fighting he has all his HP", int(f.values.record["hp"]), had)
		_is("       and the fight comes to an end", await _until_over(others), true)


## Plays on until this fight and its pages are over, for the next part needs a field without one: he who cannot be hurt ends it with his blast, and when that comes is up to chance.
func _until_over(others: Array) -> bool:
	for i in 36000:
		if not field.fight and not field.showing:
			return true
		for o: PortFight.Fighter in others:
			if field.fight:
				o.values.record["hp"] = maxi(int(o.values.record["hp"]), 1000)
		if i % 5 == 0:
			field._talk = true
		_fights(i)
		_step()
		if i % 60 == 0:
			await process_frame
	return false
