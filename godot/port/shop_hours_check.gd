extends "res://port/honest_check.gd"
## When the shops are open:  -s port/shop_hours_check.gd -- LIST SECONDS SIDE FILE [PERSON..]     LIST = docs/scenes.csv of radiata-decomp; FILE is only read
## At every hour of one day Jack goes to each seller of data/shops.txt in the room where he is then, walks up to him and speaks. Told is where the seller is and whether his shop opens.
## With EVERY=n only every n-th hour, and Jack is put before the seller instead of walking.
## FRIENDS=214,.. makes these people Jack's friends first; DAYS=n does it all for n days, with the night's own scripts between them.
## A line for each: his hours as ranges, and by themselves the hours in which he stands where he usually sells but does not.

var _only: Array = []              # these sellers, else all


## The sellers asked for.
func _initialize() -> void:
	for a: String in OS.get_cmdline_user_args().slice(4):
		_only.append(int(a))
	super()


## Nothing is kept.
func _save(_path: String, _playing := []) -> void:
	pass


## All of it; then the run is over.
func _next() -> bool:
	legs.field = field
	field.set_meta("pages", true)
	for who: String in OS.get_environment("FRIENDS").split(",", false):
		field.people.set_value(int(who), 0x0d, 1)
	for n in maxi(OS.get_environment("DAYS").to_int(), 1):
		if n:
			field.state.clock += PortState.DAY
			field.people.days.new_day()
		print("DAY %d" % (field.state.clock / PortState.DAY))
		await _one_day()
	return false


## Goes to everybody at every hour of this day and tells their hours.
func _one_day() -> void:
	var day := field.state.clock / PortState.DAY * PortState.DAY
	var flags := field.state.flags.duplicate()
	_first = true                                        # he takes the first answer
	for who: int in _who_sells():
		var sells := {}                                  # hour -> room
		var there := {}                                  # hour -> room, he is there and does not sell
		for h in 24:
			if h % maxi(OS.get_environment("EVERY").to_int(), 1):
				continue
			field.state.flags = flags.duplicate()
			field.state.clock = day + h * PortState.HOUR + PortState.HOUR / 2
			field.people.begin_day()
			var one: PortPeople.One = field.people.ones.get(who)
			if not one or one.room == PortPeople.NOWHERE or not one.room:
				continue
			field.enter("%x" % one.room, 1)
			for i in 40:
				await _tick()
			one = field.people.ones.get(who)
			if not one or not one.actor:
				continue
			if _only:
				print("   %d:30 in %x: plan %d, part of the day %d" % [h, one.room, field.people.plan_of(who), field.people.value(who, 0x11)])
			if await _sells(one) or field.people.value(who, 0x0d) == 1 and one.actor and await _sells(one):    # Goo only greets a friend the first time
				sells[h] = "%x" % one.room
			else:
				there[h] = "%x" % one.room
		var rooms := sells.values()
		var odd := there.keys().filter(func(h: int) -> bool: return there[h] in rooms)
		print("SHOP %d: open %s%s%s" % [who, _ranges(sells), "; there but shut " + str(odd) if odd else "", "; elsewhere " + _ranges(there) if not sells else ""])


## The sellers in the order of the file.
func _who_sells() -> Array:
	if _only:
		return _only
	var out := []
	for line: String in FileAccess.get_file_as_string(ProjectSettings.globalize_path("res://").path_join("../data/shops.txt")).split("\n"):
		if line.begins_with("["):
			out.append(int(line.substr(1)))
	return out


## "7-19 in 214, .." out of hour -> room.
func _ranges(hours: Dictionary) -> String:
	var out := []
	var from := -1
	for h in 25:
		if from >= 0 and hours.get(h, "") != hours[from]:
			out.append("%d:00-%d:00 in %s" % [from, h, hours[from]])
			from = -1
		if from < 0 and hours.has(h):
			from = h
	return ", ".join(out) if out else "never"


## Walks up to him, speaks and takes the first answer until a shop opens or he is through. The page is closed again.
func _sells(one: PortPeople.One) -> bool:
	if OS.get_environment("EVERY"):                      # out in the fields the way is long and creatures stand on it
		field.jack.at = one.actor.at + Vector3(sin(one.actor.heading), 0, cos(one.actor.heading)) * 110
		await _tick()
	elif await legs.go(one.actor.at, 130.0) == 1:
		return false
	var to := one.actor.at - field.jack.at if one.actor else Vector3.ZERO
	await legs.face(atan2(to.x, to.z))
	for i in 1500:
		if field.page is PortShopPage:
			field.page.close(2)
			_first = false                               # what he is asked behind it is answered with the last line: nothing else
			for k in 900:
				var m := field.people.message
				if m.up and m._choices():
					m._choice = m._choices()
					field._talk_way = 0
				if field.page is PortShopPage:
					field.page.close(2)
				field._talk = k % 10 == 0
				await _tick()
				if not field.people.talking() and not m.up and not field.state.flags[0]:
					break
			_first = true
			return true
		if i == 0:
			field._talk = true
		await _tick()
		if i > 200 and not field.people.talking() and not field.people.message.up:
			return false
	return false
