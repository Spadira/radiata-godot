class_name PortRewards
## What a fight brings: collected while it goes on, handed out when it is won.
## Reward_FighterDefeated and Fight_CountUp of the game; docs/rewards.md of radiata-decomp.

const PAYS := 2000                 # from this number on nobody pays
const MORE_DAGOLS := 64            # effects of what fighters wear: percent more dagols, a better chance of things, percent more experience,
const MORE_THINGS := 65
const MORE_EXPERIENCE := 117
const MORE_PRACTICE := 65          # and with the kind of weapon (1 to 4) added: so many points more for each opponent
const LIST := 30                   # lines of things in one fight, at most
const IN_LINE := 255  # of one thing in a line, at most
const PLACES_THAT_COUNT := 4       # of the five places of the party
const DISLIKES := -25              # a companion who was defeated
const PRACTICE := 0x16             # variables: opponents defeated with each of four kinds of weapon
const MASTER := 0x20b              # flags: master of each
const LINKS := 0x6a3               # flags: links he knows, their order, and the fights won since the last
const LINK_ORDER := 0x6d6  # flags: the order in which links are learned, four each
const LINK_COUNT := 0x62e  # flags: fights won since the last, eight
const LINK_LESSON := 0x1bb  # flag that is on until the lesson about links is over
const LINK_EVERY := 15  # so many won fights bring one
const ABILITIES := 0x708           # flags: levels of what the leader has learned, and the points towards the next
const ABILITY_POINTS := 0xfa0  # flags: eight for each
const MOST_ABILITY_POINTS := 160  # at the last level they only go on counting, up to here
const LEARNS_AFTER := 15  # won fights in a link with a companion after which the leader knows that companion's ability
const MOST_LINKED := 100  # so far these fights are counted

var dagols := 0  # collected so far
var experience := 0  # collected so far
var things: Array = []             # [thing, how many, whose (0 = a creature's)]
var practice := [0, 0, 0, 0]  # points for each kind of weapon: one for each he has defeated, and more by what the leader wears
var _held := 0                     # kind of weapon (1 to 4) in the hand of the one who was led when the fight began, 0 = none
var _lucky := [0, 0]               # what the last person defeated may leave, and their luck
var _seen := {}  # fighters whose defeat was counted already
var _paid := {}  # and those who have paid: that comes later, when they are taken out of the fight
var _state: PortState  # gets all of it
var _folder := ""  # data


## For one fight.
func _init(state: PortState, folder: String) -> void:
	_state = state
	_folder = folder


## The fight begins: the weapon the one who is led holds now is the one a won lesson makes him master of, whatever he changes to later (Reward_Start).
func start(fight: PortFight) -> void:
	_held = int(fight.led.values.weapon["weapon"]["sort"]) if fight.led and fight.led.values.weapon else 0


## Every round while the fight goes on. Practice, and what a companion thinks of it, count with the last HP; money, experience and things only when the
## defeated is taken out of the fight: he has fallen, lain and faded, or his own movement for it is over (Fighters_Remove). Who still falls when the fight is
## decided brings nothing. all = as if everybody else were defeated, for tests of the stories.
func collect(fight: PortFight, all := false) -> void:
	for f in fight.fighters:
		var a := f.actor as PortFighter
		if a.returning:                                  # somebody brought him back: he can be defeated again
			_seen.erase(f)
			_paid.erase(f)
		if a.defeated and not _seen.has(f):
			_seen[f] = true
			if a.beaten_by:
				_count_practice(a, fight)
			if f.side == 0 and not a.head and has_place(_state, f.id):      # a companion minds it also when the player has led him (Fighter_AddFriendship)
				PortRecords.like(_state, _folder, f.id, DISLIKES)
		if not _paid.has(f) and (a.defeated and a.gone or all and f.side != 15):
			_paid[f] = true
			if f.side:
				_defeated(f, fight)


## What this effect comes to for the reward: all who are in the fight from its beginning count, on whatever side, but not those a scene has brought (EffectOf_MoreMoney_Apply and the ones beside it).
## paid: when the reward is paid only the party's are left, also those of its members who have fallen: Defeated_Begin ends the effects of all others who fall, Fight_Over the rest.
func _helps(effect: int, fight: PortFight, paid := false) -> int:
	var sum := 0.0
	for f in fight.fighters:
		if paid and not (f.side == 0 and f.copy == 0 and (f.id == _state.leads or _state.party.any(func(p: Array) -> bool: return p[0] == f.id))):
			continue
		if not f.joined and (f.actor as PortFighter).effects:
			sum += (f.actor as PortFighter).effects.much(effect)
	return int(sum)


## Somebody was defeated by a blow: when it was the leader's, that is practice with the kind of weapon he holds at that moment, one point and what he wears for it; without a weapon nothing
## (Reward_CountPractice). The original does not ask for the side: a companion struck down in confusion counts. A companion whom
## the player leads gives no practice, and the leader's own blows count also while the computer leads him: a rule of ours, the original knows no such change of hands.
func _count_practice(a: PortFighter, fight: PortFight) -> void:
	var leader := fight.led
	for f in fight.fighters:
		if f.id == _state.leads and f.copy == 0 and f.side == 0:
			leader = f
	if not leader or a.beaten_by == a or a.beaten_by != leader.actor:
		return
	var kind := int(leader.values.weapon["weapon"]["sort"]) if leader.values.weapon else 0
	if kind in [1, 2, 3, 4]:
		practice[kind - 1] += 1 + int((leader.actor as PortFighter).effects.much(MORE_PRACTICE + kind))


## A sum with so many percent more, as the console counts: the factor is cut to a single float first, so that 100 with 15 percent more is 114.
static func raised(sum: int, percent: int) -> int:
	var by := (100 + percent) / 100.0
	var fine := pow(2.0, 23 - floori(log(by) / log(2.0))) if by > 0 else 1.0
	return int(sum * (floorf(by * fine) / fine))


## One of the others is taken out of the fight. Creatures pay by their record and drop things by chance; people pay by a table and leave what is marked in their bag:
## what comes in pieces surely, of the rest one thing by luck, decided at the end. Whom a scene script has brought in the middle of the fight pays money and experience only,
## and what the one defeated before may leave stays noted (Reward_FighterDefeated).
func _defeated(f: PortFight.Fighter, fight: PortFight) -> void:
	if f.id >= PAYS:
		return
	var r := f.values.record
	var robbed := (f.actor as PortFighter).robbed
	if f.values.creature:
		dagols += int(r.get("dagols", 0))
		experience += int(r.get("experience", 0))
		if f.joined:
			return
		_lucky = [0, 0]
		for x: Array in r.get("leaves", []):
			if robbed and not _by_piece(int(x[0])):    # what comes by chance is gone (Reward_MaybeOneItem)
				continue
			if int(x[2]) >> 1 & 3 and PortHarm.dice(100) < int(r["leaves_chance"]) * (2 if _helps(MORE_THINGS, fight) > 0 else 1):
				_add(int(x[0]), PortHarm.dice(int(x[1])) + 1 if _by_piece(int(x[0])) else 1, 0)
		return
	var pays: Array = PortRecords.more(_folder)["people"].get(str(f.id), {}).get("pays", [0, 0])
	dagols += int(pays[0])
	experience += int(pays[1])
	if f.joined:
		return
	var marked := _marked(f.id)
	_lucky = [0 if robbed else PortTheft.thing_of(f.actor as PortFighter, _state, _folder), f.values.ailing]
	if not things.any(func(x: Array) -> bool: return x[2] == f.id):
		for n: int in marked:
			if _by_piece(n):
				_add(n, _state.things[f.id][n], f.id)


## Has he a place in the party that counts for rewards and friendship? The leader and the first four places have; a fifth companion, whom only the story brings, is a guest (Fighter_Init).
static func has_place(state: PortState, who: int) -> bool:
	return who == state.leads or state.first_four().any(func(p: Array) -> bool: return p[0] == who)


## Things of a person that may be left behind.
func _marked(who: int) -> Array:
	return _state.things.get(who, {}).keys().filter(func(n: int) -> bool: return _state.marks.get(who, {}).has(n))


## Records and what raises a value for good come in pieces.
func _by_piece(n: int) -> bool:
	return float(n) in PortRecords.more(_folder)["by_piece"]


## Notes a thing. whose: person it was taken from, 0 = a creature. Equal things share one line, which keeps the owner of the first; weapons, armour and ornaments take a line for each
## piece (Reward_AddItem). What finds no line is lost, and none of a thing makes no line.
func _add(n: int, many: int, whose: int) -> void:
	if many <= 0:
		return
	if float(n) in PortRecords.more(_folder)["own_place"]:
		for i in many:
			if things.size() < LIST:
				things.append([n, 1, whose])
		return
	for x: Array in things:
		if x[0] == n:
			x[1] = mini(x[1] + many, IN_LINE)
			return
	if things.size() < LIST:
		things.append([n, mini(many, IN_LINE), whose])


## result: how the fight ended. What was won, who rose and what was learned; {} if it was not won.
func hand_out(fight: PortFight, result: int, lesson := false) -> Dictionary:
	for f in fight.fighters:                             # whoever was defeated comes to
		if int(f.values.record["hp"]) <= 0:
			f.values.record["hp"] = 1
			if f.values.record.has("ailment"):
				f.values.record["ailment"] = 0
	if result >> 8 & 0x7f != 1:
		return {}
	var out := {attacks = [], mastered = [], left = [], people = [], abilities = [], learned = [], link = 0}
	_practise(lesson, out)
	_luck(fight)
	things.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	_into_bag(out)
	var leader := PortRecords.of(_state, _folder, _state.leads)
	dagols = mini(roundi(raised(dagols, _helps(MORE_DAGOLS, fight, true)) * Mods.content.rules.dagols), PortRecords.MOST_MONEY)
	experience = mini(roundi(raised(experience, _helps(MORE_EXPERIENCE, fight, true)) * Mods.content.rules.experience), PortRecords.MOST_EXPERIENCE)
	leader["money"] = mini(int(leader["money"]) + dagols, PortRecords.MOST_MONEY)
	for f in fight.fighters:
		if f.side or f.joined or f.id >= PortRecords.PEOPLE or not has_place(_state, f.id):
			continue
		var stands := not (f.actor as PortFighter).defeated
		var r := PortRecords.of(_state, _folder, f.id)
		var one := {who = f.id, name = r["name"], stands = stands, leads = f == fight.led, marked = f.id == _state.marked, before = r.duplicate(), steps = []}
		out.people.append(one)
		if not stands and f != fight.led:
			continue
		one.steps = PortRecords.give(_state, _folder, f.id, experience)
		if f != fight.led and not int(r["ailment"]):
			PortRecords.like(_state, _folder, f.id, 1)
		if f != fight.led and (f.actor as PortFighter).was_linked:
			_learn(r, out)
		_ability(f.id, r, f == fight.led, out)
		if one.steps:                                    # a new level heals, behind all that (LevelNotice_Heal)
			r["hp"] = PortRecords.most_hp(r)
			r["ailment"] = 0
	var order := fight.of_party().map(func(f: PortFight.Fighter) -> int: return f.id)      # the rows of the page stand as the party does, not as they went into the fight (ResultPeople_Open)
	if order.size() == out.people.size():
		out.people.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return order.find(a.who) < order.find(b.who))
	_link(out)
	out.dagols = dagols
	out.experience = experience
	out.things = things
	return out


## The practice of this fight, for each kind of weapon he has used, is added to what the leader had; that opens attacks and at last makes him a master. lesson: a won lesson makes him
## one at once, of the kind he held when it began (start).
func _practise(lesson: bool, out: Dictionary) -> void:
	for kind in [1, 2, 3, 4]:
		var had := _state.vars[PRACTICE + kind - 1]
		var has: int = mini(had + practice[kind - 1], 0x7fffffff)
		_state.vars[PRACTICE + kind - 1] = has
		var limits: Array = PortRecords.more(_folder)["practice"][kind - 1]
		for j in limits.size() - 1:
			if had < int(limits[j]) and int(limits[j]) <= has:
				out.attacks.append([kind, j])
		if (has >= int(limits[-1]) or lesson and kind == _held) and not _state.flags[MASTER + kind - 1]:
			_state.flags[MASTER + kind - 1] = 1
			out.mastered.append(kind)


## What the last person defeated may leave: decided by the average luck of the people on the player's side against his. Guests and the defeated count too,
## but only who is in the order of the fight: not whom a scene script has brought in the middle of it (Fight_CountUp).
func _luck(fight: PortFight) -> void:
	if not _lucky[0]:
		return
	var sum := 0
	var count := 0
	for f in fight.fighters:
		if f.side == 0 and not f.joined and not f.values.creature:
			sum += f.values.with_bonus("luk")
			count += 1
	if count and luck_holds(sum / count / 8, _lucky[1], (_helps(MORE_THINGS, fight, true) + 100) / 100.0):
		_add(_lucky[0], 1, 0)


## The throw for it: ours is an eighth of the average luck, helps 1.0 = nothing worn helps.
static func luck_holds(ours: int, theirs: int, helps: float) -> bool:
	return ours + helps * PortHarm.dice(100) >= 2 * theirs + PortHarm.dice(250)


## All of it goes to the leader; what they have no place for is left (out.left: [thing, how many]).
func _into_bag(out: Dictionary) -> void:
	for x: Array in things:
		var fits := PortBag.add(_state, _folder, _state.leads, x[0], x[1])
		if fits < x[1]:
			out.left.append([x[0], x[1] - fits])
	for x: Array in things:                              # also what nobody could carry is gone from their pockets
		if x[2]:
			for n: int in _marked(x[2]):
				if _by_piece(n):
					_state.things[x[2]].erase(n)
					_state.marks[x[2]].erase(n)


## A won fight in which this companion (record r) was in a link and which he has outlasted. From the 15th on the leader learns the companion's ability at level 1, if he does not
## know it; it is noted for the page and not put into use (Fight_CountUp).
func _learn(r: Dictionary, out: Dictionary) -> void:
	r["links"] = mini(int(r.get("links", 0)) + 1, MOST_LINKED)
	var k := int(r["ability"])
	if r["links"] >= LEARNS_AFTER and k and not _state.flag(ABILITIES + (k - 1) * 3, 2):
		_state.set_flag(ABILITIES + (k - 1) * 3, 2, 1)
		out.learned.append(k)


## A point for the ability everybody has of their own; with enough of them it rises, and the new level counts at once (Effect_AddAbility): the bonus is worked out anew, the HP stay.
func _ability(who: int, r: Dictionary, leads: bool, out: Dictionary) -> void:
	var k := int(r["ability"])
	if not k:
		return
	r["ability_points"] += 1
	if r["ability_level"] < 5 and r["ability_points"] >= r["ability_level"] * 2 + 5:
		r["ability_level"] += 1
		r["ability_points"] = 0
		out.abilities.append([who, k, r["ability_level"]])
		PortBonus.renew(_state, _folder, who)
		if leads:
			_state.set_flag(ABILITIES + (k - 1) * 3, 2, r["ability_level"])
	r["ability_points"] = mini(r["ability_points"], MOST_ABILITY_POINTS)
	if leads:
		_state.set_flag(ABILITY_POINTS + (k - 1) * 8, 7, r["ability_points"])


## Every 15th won fight teaches the next link he does not know yet. An empty place of the list counts as known.
func _link(out: Dictionary) -> void:
	if _state.flag(LINK_LESSON, 1):
		return
	var count := _state.flag(LINK_COUNT, 7) + 1
	if count >= LINK_EVERY:
		count = 0
		for i in 10:
			var k := _state.flag(LINK_ORDER + i * 4, 3)
			if k and not _state.flags[LINKS + k]:
				out.link = k
				_state.flags[LINKS + k] = 1
				break
	_state.set_flag(LINK_COUNT, 7, count)
