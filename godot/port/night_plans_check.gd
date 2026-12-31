extends "res://port/honest_check.gd"
## Who keeps the plan a scene has ordered for him when a night follows: -s port/night_plans_check.gd -- [SCENE:SCRIPT, ..]
## The original drops everybody's plan at night but for one that is ordered and not off the disc yet; that one keeps number, weight and giver, and only a heavier one of his night script takes its place
## (Person_DropPlan, Person_SetPlan). Each scene is played to its end, and every order and every night in it is noted: the rounds between them, and what the night has made of the order.

## scene:script -> [who is ordered a plan, does he keep it, the side of the story it is played on (flag 305)]
const SCENES := {
	"425:2": [[137, 138, 139], true, 2], "603:1": [[15, 81, 286], true, 2], "654:2": [[265], true, 1],
	"410:3": [[12], true, 1], "419:8": [[93, 96], true, 1], "423:1": [[112, 169, 171], true, 1], "423:3": [[169], true, 1], "423:5": [[112, 169, 170, 171], true, 1], "424:7": [[201], true, 1],
	"426:6": [[186, 195], true, 1], "509:2": [[56, 64], true, 1], "603:7": [[15, 81, 286], true, 1],
	"508:1": [[28, 265], false, 0], "508:6": [[265], false, 1], "508:7": [[265], false, 1], "508:8": [[265], false, 1], "514:1": [[265], false, 1], "515:1": [[265], false, 1], "516:3": [[265], false, 1],
	"654:1": [[265], false, 1], "759:1": [[265], false, 2]}
const LONG := 24000                # rounds one scene may take

var wrong := 0
var _cases := 0                    # and how many were tried
var most := 0                      # rounds between order and night, the most of those who keep it
var least := LONG                  # and the least of those who do not


## The scenes that were asked for, or all.
func _go() -> void:
	await process_frame
	time = 1 << 40
	var asked := OS.get_cmdline_user_args()
	for which: String in asked[0].split(",") if asked else SCENES.keys():
		await _scene(which)
	print("rounds between order and night: at most %d where the plan stays, at least %d where it goes, the limit is %d" % [most, least, PortPeople.LOADS])
	print(preload("res://port/verdict.gd").line("night_plans_check", _cases, wrong))
	OS.kill(OS.get_process_id())


## The days of the game, noting before and after each night what plans some people have. A night without the going to bed is over within one round, so nobody could look in between.
class Listening extends PortDays:
	var whom := []                    # these people
	var nights := []                  # [person -> [plan, weight, giver] before, the same afterwards, who was ordered a plan in this very round], one for each night


	## Takes the place of the days of a running game.
	func take_over(old: PortDays) -> void:
		for v: Dictionary in old.get_property_list():
			if v.usage & PROPERTY_USAGE_SCRIPT_VARIABLE:
				set(v.name, old.get(v.name))


	## What each has now.
	func plans() -> Dictionary:
		var now := {}
		for who: int in whom:
			var one: PortPeople.One = people.ones[who]
			now[who] = [one.number, one.weight, one.giver]
		return now


	## Notes and passes on.
	func new_day() -> void:
		var was := plans()
		var at_once := whom.filter(func(who: int) -> bool: return people.ones[who].number and people.ones[who].loads == PortPeople.LOADS)
		super()
		for who: int in at_once:
			people.ones[who].loads = 0
		nights.append([was, plans(), at_once])


## Plays one scene in a game of its own.
func _scene(which: String) -> void:
	if is_instance_valid(field):
		field.free()
	field = PortField.new()
	root.add_child(field)
	field.people.show_figures = false
	field.set_physics_process(false)
	field.set_process(false)
	field.start(ProjectSettings.globalize_path("res://").path_join("../data"), Mods.new("", false), "a3", 1)
	field.people.message.sound = null
	field.new_game()
	field.hand_out()
	field.state.clock = 40 * PortState.DAY + 12 * PortState.HOUR
	field.state.set_flag(0x305, 2, SCENES[which][2])
	var days := Listening.new()
	days.take_over(field.people.days)
	days.whom = SCENES[which][0]
	field.people.days = days
	var file := int(which.get_slice(":", 0))
	var number := int(which.get_slice(":", 1))
	field.people.play_scene(file, number, false)
	var ordered := {}                 # person -> the round of the newest order since the last night
	var seen := 0
	var found := 0
	var ends := false
	for i in LONG:
		if i % 5 == 0:
			field._talk = true
			_choose()
		if i % 6 == 0 and field.people.plate and field.people.plate.up and not field.people.message.up:      # who has joined or left
			field._kick = true
		field._physics_process(1.0 / 60)
		if i % 60 == 0:
			await process_frame
		if days.nights.size() > seen:
			for who: int in days.nights[-1][2]:
				ordered[who] = ordered.get(who, i)
			for who: int in ordered:
				found += 1
				_judge(which, who, i - ordered[who], days.nights[-1])
			ordered.clear()
			seen = days.nights.size()
		for who: int in days.whom:
			var one: PortPeople.One = field.people.ones[who]
			if one.loads == PortPeople.LOADS and one.number:
				ordered[who] = i
		ends = field.people.scripts.running(1, number) == null or field.people.scene != file      # over, or another scene has followed
		if ends:
			break
	_cases += 1
	if not ends or not found and SCENES[which][1]:
		wrong += 1
		print("WRONG  %s: %d orders before a night, %s" % [which, found, "ends" if ends else "does not end: %s in %s" % [field.people.scripts.runs.map(func(x: PortScripts.Run) -> Array: return [x.kind, x.number, x.who, x.pc, x.waits]), field.room.id]])
	elif not found:
		print("right  %s: played as in the game no night follows an order" % which)


## One order and the night after it. Who keeps it has the same plan, weight and giver as before; who loses it has what his own night script gives, or nothing.
func _judge(which: String, who: int, rounds: int, night: Array) -> void:
	var was: Array = night[0][who]
	var now: Array = night[1][who]
	var stays: bool = SCENES[which][1]
	if stays:
		most = maxi(most, rounds)
	else:
		least = mini(least, rounds)
	var right: bool = now == was if stays else now == [0, 0, 0] or now[2] == who
	_cases += 1
	wrong += int(not right)
	print("%s  %s: %d is ordered plan %d (weight %d, by %d) %d rounds before the night, afterwards plan %d (weight %d, by %d)%s" % ["right" if right else "WRONG", which, who, was[0], was[1], was[2], rounds,
		now[0], now[1], now[2], "" if right else ", should %s" % ["keep it" if stays else "lose it"]])
