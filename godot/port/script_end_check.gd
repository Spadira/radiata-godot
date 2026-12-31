extends SceneTree
## How scripts end from outside, what a mark in them does, the number by chance that is kept, and what goes with an ailment outside of fights.
## Points 436 to 439, 441 and 442 of docs/differences.md (Script_Stop 002c5da0, Cmdf0_Label 002dd280, Plan_SetPercent 00389cd0, Script_GetVar 002c7390, EffectOf_Ailment_Start 002e98f0, Ability_Choose 003fa1a0).
## Run: --headless -s port/script_end_check.gd

const ROOM := "18a"                # its script 40 has a wait behind the mark of its last part, and that part puts flag 0 back
const DOOR := 40
const FRIEND := 0x5                # somebody who can walk along
const BLIND := 8                   # ailment
const POISONED := 6
const MORE_HP := 5                 # ability that raises the most HP
const ALL_MORE := 39               # and one that raises everything a little
const LEVELS := 0x708              # flags: level of each ability, three bits

var wrong := 0                     # faults
var f: PortField


## The tree has to stand first; then _go().
func _init() -> void:
	_go.call_deferred()


## A new game without anybody's scripts, moved by hand; then every case.
func _go() -> void:
	PortField.silent = true
	PortSettings.kept_in = "user://script_end_settings.json"
	var data := ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	PortTitle.open(root, data, Mods.new(data.path_join("../mods"), false))._new_game()
	for c in root.get_children():
		if c is PortField:
			f = c
	f.set_physics_process(false)
	f.set_process(false)
	f.people.show_figures = false
	f.people.scripts.runs.clear()
	f.people.scene_over()
	f.enter(ROOM, 1)
	f.people.scripts.runs.clear()
	_last_part()
	_marks()
	_question_waits()
	_by_chance()
	_ailments()
	_abilities()
	print("%d WRONG" % wrong)
	OS.kill(OS.get_process_id())


## A line of the answer: right, or WRONG and counted.
func _say(good: bool, text: String) -> void:
	wrong += int(not good)
	print("%s  %s" % ["right" if good else "WRONG", text])


## Where the first mark of this kind stands in a script, -1 = it has none.
func _place(r: PortScripts.Run, kind: int) -> int:
	for l in r.labels():
		if int(r.words[l]) >> 28 & 7 == kind:
			return int(l)
	return -1


## A script that is stopped does its last part once: when it has not come there yet; not when it waits behind the mark already.
func _last_part() -> void:
	var s := f.people.scripts
	var words: Array = f.people.scripts_of_room(ROOM.hex_to_int())[str(DOOR)]
	for passed: bool in [false, true]:
		var r := PortScripts.open(words, 3, DOOR, 1)
		if passed:                                       # it runs over the mark and holds at the wait behind it
			r.pc = _place(r, 7)
			for i in 10:
				if r.pc and not r.waits:
					s.run(r)
		var waited := r.waits.size() > 0
		f.state.flags[0] = 1
		s.stop(r)
		_say(r.pc == 0 and waited == passed and f.state.flags[0] == int(passed), "script %d of room %s stopped %s its last part: that part %s" % [DOOR, ROOM, "in" if passed else "before", "is not done again" if f.state.flags[0] else "is done"])


## A mark of kind 2 in somebody's script sets his own clock to that share of this part of his day.
func _marks() -> void:
	var p := f.people
	for one: PortPeople.One in p.ones.values():
		one.number = 1                                   # a new game begins with other plans for most
		for number in range(1, 40):
			var words: Array = p.words_of(4, number, one.id)
			if not words:
				continue
			var r := PortScripts.open(words, 4, number, one.id)
			var at := _place(r, 2)
			if at < 0:
				continue
			var share := int(r.words[at]) >> 8 & 0xfffff
			if share == 0:
				continue
			one.begins = 36000
			one.ends = 72000
			one.clock = 40000
			p.scripts._mark(int(r.words[at]), r)
			_say(one.clock == 36000 + share * 36000 / 10000, "a mark at %.1f percent in script %d of person %d: his clock %d" % [share / 100.0, number, one.id, one.clock])
			return
	_say(false, "nobody with a mark of kind 2 was found")


## A question of somebody's script may stand as long as the player likes: he is not let go meanwhile (Jack_Update 00387e90 asks only flags 0 and 63); without one a forgotten hold ends.
func _question_waits() -> void:
	var said := []
	for up: bool in [true, false]:
		f._alone = 0
		f.state.flags[0x63] = 1
		f.people.message.up = up
		for i in PortField.MOST_HELD + 10:
			f._who_leads()
		said.append(f.state.flags[0x63])
	f.people.message.up = false
	f.state.flags[0x63] = 0
	f._who_leads()
	_say(said == [1, 0], "held through two minutes of a question, let go without one: %s, should be [1, 0]" % [said])


## Variable 0: the number that was drawn before, so that a loaded game goes on with it; a script may write it.
func _by_chance() -> void:
	var s := f.people.scripts
	var r := PortScripts.open([0, 0, 0], 1, 0, 1)
	var kept := f.state.vars[0]
	var first := s.read(0, r)
	var second := f.state.vars[0]
	_say(kept != 0 and first == kept and s.read(0, r) == second and second != first, "variable 0 gives the kept number %d, then %d" % [first, second])
	s.write(0, 77, r)
	_say(s.read(0, r) == 77, "and what a script has written there")


## Who is blind has neither evasion nor luck, until he is cured; in a fight the effects take that off, not the record. Who leaves the party is well again.
func _ailments() -> void:
	var state := f.state
	var r := PortRecords.of(state, f.data, 1)
	r["ailment"] = 0
	PortBonus.renew(state, f.data, 1)
	var well := [PortRecords.value(state, f.data, 1, 3), PortRecords.value(state, f.data, 1, 7)]
	r["ailment"] = BLIND
	PortBonus.renew(state, f.data, 1)
	var blind := [PortRecords.value(state, f.data, 1, 3), PortRecords.value(state, f.data, 1, 7)]
	PortBonus.renew(state, f.data, 1, true)
	var fighting := [PortRecords.value(state, f.data, 1, 3), PortRecords.value(state, f.data, 1, 7)]
	PortBonus.renew(state, f.data, 1)
	PortUse._do(state, f.data, 1, 19, 0)                 # what cures every ailment
	var cured := [PortRecords.value(state, f.data, 1, 3), PortRecords.value(state, f.data, 1, 7)]
	_say(well[1] > 0 and blind == [0, 0] and fighting == well and cured == well, "evasion and luck: well %s, blind %s, in the record of a fight %s, cured %s" % [well, blind, fighting, cured])
	f.people.days.party(FRIEND, 1, false)
	PortRecords.of(state, f.data, FRIEND)["ailment"] = POISONED
	f.people.days.party(FRIEND, 0, false)
	_say(int(PortRecords.of(state, f.data, FRIEND)["ailment"]) == 0, "who leaves the party is no longer poisoned")


## From one ability to another the HP are cut to the most without either.
func _abilities() -> void:
	var state := f.state
	var r := PortRecords.of(state, f.data, 1)
	for n: int in [MORE_HP, ALL_MORE]:
		state.set_flag(LEVELS + 3 * (n - 1), 2, 5)
	r["hp_limit"] = 9999
	r["ability"] = 0
	PortBonus.renew(state, f.data, 1)
	var bare := PortRecords.most_hp(r)
	PortCombo.choose(state, f.data, MORE_HP)
	var most := PortRecords.most_hp(r)
	r["hp"] = most
	PortCombo.choose(state, f.data, ALL_MORE)
	_say(most > bare and int(r["hp"]) == bare and PortRecords.most_hp(r) > bare, "HP %d of %d with ability %d, then %d of %d with ability %d" % [most, most, MORE_HP, int(r["hp"]), PortRecords.most_hp(r), ALL_MORE])
