extends "res://port/friends_play_check.gd"
## Who loses the plan a scene has ordered for him when the night comes right behind the order: godot --headless -s port/nights_check.gd -- [SCENE:SCRIPT:SIDE, ..]
## The original keeps an order whose plan is not loaded yet (Person_DropPlan). Said for each: rounds between order and night, how many of them the room was being changed in, and the plan afterwards.
## It only tells and judges nothing: the marks of the story are not set, and the scripts of the night ask for them.

const ORDERS := {"410:3": [12], "419:8": [93, 96], "423:1": [112, 169, 171], "423:3": [169], "423:5": [112, 169, 170, 171], "424:7": [201], "425:2": [137, 138, 139],
	"426:6": [186, 195], "508:1": [28], "508:6": [265], "508:7": [265], "508:8": [265], "509:2": [56, 64], "514:1": [265], "603:1": [15, 81, 286], "603:7": [15, 81, 286], "654:2": [265]}  # scene -> whom it gives a plan


## The scenes that were asked for, or all.
func _go() -> void:
	await process_frame
	data = ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	Room.bare = true
	var args := OS.get_cmdline_user_args()
	for which: String in args[0].split(",") if args else ORDERS.keys():
		var part := which.split(":")
		for side: int in [int(part[2])] if part.size() > 2 else [0, 1, 2]:
			await _ordered("%s:%s" % [part[0], part[1]], side)
	print(preload("res://port/verdict.gd").line("nights_check", _cases, wrong))
	OS.kill(OS.get_process_id())


## The days of the game, telling before and after each night what plans some people have. A night without the going to bed is over within one round, so nobody could look in between.
class Listening extends PortDays:
	var whom := []                    # these people
	var nights := []                  # [[person, plan, weight] before, the same afterwards]


	## Takes the place of the days of a running game.
	func take_over(old: PortDays) -> void:
		for v: Dictionary in old.get_property_list():
			if v.usage & PROPERTY_USAGE_SCRIPT_VARIABLE:
				set(v.name, old.get(v.name))


	## What each has now.
	func plans() -> Array:
		return whom.map(func(w: int) -> Array: return [w, people.ones[w].number, people.ones[w].weight] if people.ones.has(w) else [w, 0, 0])


	## Notes and passes on.
	func new_day() -> void:
		var was := plans()
		super()
		nights.append([was, plans()])


## Plays one scene to its end and notes every plan its people get and every night on the way.
func _ordered(which: String, side: int) -> void:
	if not await open("a3", 1, [], 12.0, 2):
		return
	field.state.set_flag(SIDE, 2, side)
	field.state.party.assign([[1, false]])
	var p := field.people
	var days := Listening.new()
	days.take_over(p.days)
	days.whom = ORDERS[which]
	p.days = days
	var number := int(which.get_slice(":", 1))
	p.play_scene(int(which.get_slice(":", 0)), number, false)
	var plans := days.plans()
	var ordered := {}               # person -> [round of the order, rounds of a room change since]
	var began := Time.get_ticks_msec()
	var i := 0
	var seen := 0
	while i < LONG and Time.get_ticks_msec() - began < SECONDS and p.scripts.running(1, number):
		i += 1
		_press(i)
		await play(1)
		for who: int in ordered:
			ordered[who][1] += int(field.state.flags[0x232] or field._busy)
		var now := days.plans()
		if days.nights.size() == seen:
			for k in now.size():
				if now[k] != plans[k] and now[k][1]:
					ordered[now[k][0]] = [i, 0]
		else:
			for k in now.size():
				var had: Array = days.nights[-1][0][k]
				var rounds: Array = [i - ordered[had[0]][0], ordered[had[0]][1]] if ordered.has(had[0]) else ["same round" if had.slice(1) != plans[k].slice(1) and had[1] else "no order"]
				print("     %s round %d: %d had %d/w%d, ordered before (rounds, with a room change) %s; the night gives %d/w%d" % [which, i, had[0], had[1], had[2], rounds, days.nights[-1][1][k][1], days.nights[-1][1][k][2]])
			ordered.clear()
			seen = days.nights.size()
		plans = now
	print("%s side %d: %s after %d rounds, %d nights; plans at the end %s" % [which, side, "ends" if not p.scripts.running(1, number) else "DOES NOT END", i, seen, plans])
