class_name PortCalls
extends Node
## What the party calls out in a fight: the leader his commands, the others their answers, and all of them what happens to them. One at a time, the rest wait in a row.
## Shout_Start, _Insert, _Update, _Play, _IsOver, _End, _AfterFight of the game. The words and voices are script 13 of plan 20 of each person (tools/export_people.py),
## the frame round his picture comes from tools/export_calls.py. When the leader complains that an order is not followed (number 201) is found out in order_doubt.gd.

const PLAN := "20"
const SCRIPT := "13"
const ILL_FROM := 100              # and the number of the ailment
const TO_JACK := 300               # a command to Jack has words of its own: so much more
enum {LIES = 200, NO = 202, NOT_NOW, YES, DANGER, THANKS, STRONGER, BEATEN, HELP_HIM, MANY, WEAK_BLOW = 212, WEAK_HIT, SPELL, PRAYS, LONG, LONGER, NOTHING, HARD_WON, ILL_WON, WON, CARES, CARES_TOO, CRY, STOLE, ROBBED}
# rank (the lower goes first), marks, longest time
const COMMAND := [2, 0x70, INF]
const ILL := [7, 0x10, 180.0]
const KINDS := [[3, 0x10], [4, 0x10], [5, 0x18], [6, 0x18], [7, 0x18], [8, 0x10], [9, 0x18], [10, 0x18], [11, 0x18], [12, 0x18], [13, 0x10], [14, 0x18], [15, 0x18], [16, 0x18],
		[17, 0x10], [18, 0x10], [19, 0x10], [20, 0x10], [6, 0x18], [1, 0x42], [1, 0x42], [1, 0x42], [100, 0x10], [100, 0x10], [1, 0x31], [21, 0x14], [22, 0x14]]      # from 200 on
const ENDS := 3                    # marks: 1 ends the one that is heard, 2 ends all
const TWICE := 4
const NOW_OR_NEVER := 8
const FACE := 0x10                 # with his picture
const AT_ONCE := 0x20              # no silence before it
const COVERS := 0x40               # also where the player stands
const SILENCE := 60.0              # rounds between two calls
const LATE := 3600.0               # the fight has lasted a minute
const MANY_FROM := 1800.0          # rounds of the fight before which nobody remarks that many are after him
const EVERY := 600.0               # rounds; so often one of the party may say how long it takes, 1 time in 30
const LITTLE := 0.15               # of his HP
const NAME_OF_THING := "{258 34}"  # in words about a theft: what was stolen
const FADES := 5.0                 # rounds picture and frame take to go
const FRAME := 5                   # moving picture of the frame
const FACE_COMES := 3.0            # rounds the frame stands alone behind the one it comes in: two pictures of a fight in all (TalkPortrait_Update counts pictures, Fight_Update comes behind World_Update)
const INSIDE := Rect2(16, 292, 178, 174)      # what is seen of the picture, of 640 x 480


## One call that waits to be heard or is heard now.
class Call:
	var who: PortFighter
	var number := 0                   # which words, see the list above
	var kind: Array                   # what kind_of says
	var waits := true                 # it has not been heard yet

var row: Array[Call] = []          # the first is the one that is heard, if one is
var heard := -1.0                  # for how long, -1 = none
var quiet := false                 # nobody says anything any more
var message := PortMessage.new()   # apart from that of the scenes: the buttons are for the fight
var log: Array = []                # [who, number, words], for checks
var last: PortFighter              # of the party, who has defeated somebody last
var time := 0.0                    # of the fight
var _pause := 0.0                  # rounds until the next is heard
var _firm := false                 # the one that is heard is not cut off
var _said_long := false            # the remark about the first minute was made
var _since := 0.0                  # rounds since the last chance for such a remark
var _fight: PortFight
var _field: PortField               # has the page of the four links
var _fading: PortFighter           # whose picture fades since his call has ended
var _people: PortPeople
var _busts: PortBusts
var _frame: PortFlat
var _drawn: PortFlat.Thing         # the frame that is up
var _spread := 1.0                 # how broad it was laid out
var _drawn_goes := -1.0            # rounds until it is gone, -1 = it stays
var _solid := 1.0                  # how solid it is when it stands
var _shows := 0                    # his picture comes one round after the words
var _texts := {}                   # person -> [script, texts]


## Makes the calls for a fight that has just begun, and has the words of the party read by another thread.
static func beside(field: PortField, fight: PortFight) -> PortCalls:
	var c := PortCalls.new()
	c._fight = fight
	c._field = field
	c._people = field.people
	c.add_child(c.message)
	c.message.look(field.data, field.mods)
	c._busts = PortBusts.new()
	c._busts.data = field.data
	c._busts.mods = field.mods
	c._busts._of = field.people.busts._of
	c._busts.layer = 4
	c._busts.carries = c._carried_by
	c.add_child(c._busts)
	var layer := CanvasLayer.new()
	layer.layer = 4
	c.add_child(layer)
	c._frame = PortFlat.open(field.data, "calls", field.mods)
	layer.add_child(c._frame)
	c._busts.eyes = c._frame._moves.get("eyes", {})
	for f in fight.fighters:
		(f.actor as PortFighter).calls = c
		if f.side == 0 and f.id < 2000:
			PortKnown.order_one(field.data.path_join("scripts/people/%d.json" % f.id))
	return c


## [rank, marks, longest time in rounds] of a call number: 0 to 30 commands, 100 to 199 ailments, from 200 on what happens, 300 to 330 commands to Jack.
static func kind_of(number: int) -> Array:
	if number <= 30 or number >= 300 and number <= 330:
		return COMMAND
	if number < 200:
		return ILL
	return KINDS[number - 200] + [30.0 if number == CRY else 180.0]


## Somebody wants to call. false = he does not get his turn.
func start(who: PortFighter, number: int) -> bool:
	if who.side != 0 or who.id >= 2000 or quiet or who.silence == 1:
		return false
	if who.silence == 2 and not kind_of(number) == COMMAND and not number in [201, NO, NOT_NOW, YES, NOTHING]:
		return false
	var kind := kind_of(number)
	if not kind[1] & TWICE and find(who, number):
		return false
	if kind[1] & NOW_OR_NEVER and (heard >= 0 or row and row[0].kind[0] <= kind[0]):
		return false
	match kind[1] & ENDS:
		1: end_heard()
		2: end_all()
	for i in range(row.size() - 1, -1, -1):               # what waits behind it and would come too late
		if row[i].waits:
			if row[i].kind[0] < kind[0]:
				break
			if row[i].kind[1] & NOW_OR_NEVER:
				_end(row[i], true)
	var c := Call.new()
	c.who = who
	c.number = number
	c.kind = kind
	var at := 1 if heard >= 0 and row else 0
	while at < row.size() and row[at].kind[0] <= kind[0]:
		at += 1
	row.insert(at, c)
	if at == 0:
		_pause = 0.01
	return true


## The first call in the row of that person (null = anybody) with that number (-1 = any), null = none.
func find(who: PortFighter, number := -1) -> Call:
	for c in row:
		if (who == null or c.who == who) and (number < 0 or c.number == number):
			return c
	return null


## Is that call in the row and not heard yet?
func waits(who: PortFighter, number: int) -> bool:
	var c := find(who, number)
	return c != null and c.waits


## Takes it back while it still waits.
func take_back(who: PortFighter, number: int) -> void:
	var c := find(who, number)
	if c and c.waits:
		_end(c)


## Ends the one that is heard; the next comes after a second of silence. Not while it is held firm. At once: also the picture of the call before, if it still fades (Shout_EndCurrent).
func end_heard(at_once := false) -> void:
	if _firm:
		return
	if at_once and _fading:
		_busts.hide_of(_fading.id)
		_drop_frame()
		_fading = null
	if heard < 0:
		return
	_end(row[0], at_once)
	_pause = SILENCE


## Ends the one that is heard and forgets all that wait. Shout_End.
func end_all() -> void:
	for c: Call in row.duplicate():
		_end(c)
	_pause = SILENCE
	heard = -1


## Takes one out of the row. If it was the first, whether heard or not, the message on the screen, whosever it is, and his picture go; after a cry of danger that was heard somebody who is well may worry about him.
func _end(c: Call, at_once := false) -> void:
	var first: bool = row and row[0] == c
	row.erase(c)
	if c.number in [STOLE, ROBBED]:                      # it has been spoken of (Shout_Destruct)
		if c.who.stolen:
			c.who.last_stolen = c.who.stolen.pop_front()
	if not first:
		return
	heard = -1
	message.close()
	_people.message.close()                              # the game has one message for calls and scripts: with the call goes whatever line stands there now (Shout_StopText)
	if at_once:
		_busts.hide_of(c.who.id)
		_drop_frame()
	else:
		_busts.leave_of(c.who.id, FADES, 0)              # at once with its frame, without the wait of a talk (Shout_HidePortrait)
		if _drawn and _drawn_goes < 0:                   # one that fades already goes on
			_drawn_goes = FADES
		if _busts.shows(c.who.id):
			_fading = c.who
	if c.who.face:
		c.who.face.talks = false
	if c.waits or not row.is_empty():
		return
	if c.number == DANGER or c.number == LIES and not _leads(c.who):      # somebody who is well worries about him
		var others := _people_of(func(f: PortFighter) -> bool: return f != c.who and float(f.values.record["hp"]) >= 0.5 * f.values.most_hp())
		if others:
			start(others.pick_random(), CARES if c.number == DANGER else CARES_TOO)


## Everybody of the party who is in the fight, or some of them.
func _people_of(fits := Callable()) -> Array:
	var out := []
	for f in _fight.fighters:
		var a := f.actor as PortFighter
		if a.side == 0 and a.shown and a.id < 2000 and (not fits.is_valid() or fits.call(a)):
			out.append(a)
	return out


## Is he the one the player leads?
func _leads(f: PortFighter) -> bool:
	return _fight.led != null and _fight.led.actor == f


## Any one of the party in the fight except the one who is led, null = there is nobody.
func companion() -> PortFighter:
	var all := _people_of(func(f: PortFighter) -> bool: return not _leads(f))
	return all.pick_random() if all else null


## Shout_AfterFight: the last who has defeated somebody speaks, else the one who is led.
func over(is_won: bool) -> void:
	quiet = false
	end_all()
	var who := last if last and last.shown and not last.defeated else _fight.led.actor as PortFighter if _fight.led else null
	if who and is_won:
		if not who.effects.ailment or who.effects.has(PortEffects.HEALS_AFTER):      # that one is well again before he speaks
			start(who, HARD_WON if time >= LATE or _share(who) <= LITTLE else WON)
		elif who.effects.lets(PortEffects.LETS_SPEAK):
			start(who, ILL_WON)
	quiet = true


## His HP as a share of the most, 0 to 1.
static func _share(f: PortFighter) -> float:
	return float(f.values.record["hp"]) / maxi(f.values.most_hp(), 1)


## One round. runs: the fight itself, not its end. held: the world stands still at a hit; what is on the screen stays, but no time goes by (Fight_Update).
func step(runs := true, held := false) -> void:
	_go_on()
	if held:
		return
	_leave_out_the_gone()
	if runs:
		time += 1
		if not _said_long and time >= LATE:
			_said_long = true
			_anybody(LONG)
		_since += 1
		if _since > EVERY:
			_since -= EVERY
			if randi() % 300 < 10:
				_anybody(LONGER)
	if heard >= 0 and _is_over(row[0]):
		_end(row[0])
		_pause = SILENCE
		if row and row[0].kind[1] & AT_ONCE:
			_pause = 0.01
	if _pause > 0:
		_pause = maxf(_pause - 1, 0)
		while _pause <= 0 and row:
			var c := row[0]
			var may := can(c.who, c.number)
			if not may and not c.kind[1] & NOW_OR_NEVER:
				_pause = 0.01
				break
			if may and _play(c):
				heard = 0
				break
			_end(c)
	if heard >= 0:
		heard += 1


## The calls of those who are not in the fight any more end at once. If the first of the row was among them, the next one comes after a second of silence (Shout_FighterGone).
func _leave_out_the_gone() -> void:
	var first: Call = row[0] if row else null
	for c: Call in row.duplicate():
		if not c.who.shown:
			_end(c, true)
	if first and (row.is_empty() or row[0] != first):
		_pause = SILENCE


## One of the party, by chance, calls out `number`.
func _anybody(number: int) -> void:
	var all := _people_of()
	if all:
		start(all.pick_random(), number)


## What is on the screen.
func _go_on() -> void:
	if _people.message.up:                               # a script has said something since: its line takes the place of these words (Cmd89_Message)
		message.close()
	message.step(false)
	if heard >= 0 and row[0].who.face:
		row[0].who.face.talks = message.writing()
	_busts.step(null, _actor, Vector3.ZERO, Vector3.ONE)
	if heard >= 0 and _shows:
		_shows -= 1
		if not _shows:
			_busts.show_of(row[0].who.id, 0, 1, _actor, FACE_COMES)
			_busts.plain_of(row[0].who.id)
			_draw_frame()
	if _drawn_goes >= 0:
		_drawn_goes -= 1
		if _drawn:
			for p in _drawn.pieces:
				p.colour(Color(p.colours[0], maxf(_drawn_goes, 0) / FADES * _solid))
		if _drawn_goes < 0:
			_drop_frame()


## Puts up the frame round the picture, spread for a broad screen.
func _draw_frame() -> void:
	_drop_frame()
	if not _frame.there():
		return
	_drawn = _frame.make(FRAME)
	_drawn.finish()
	_solid = _drawn.part(1).colours[0].a
	var broad := _broad()
	_spread = broad
	for p in _drawn.pieces:
		if absf(sin(p.turn)) < 0.5:
			p.scale.x *= broad
		p.at.x = (p.at.x + PortFlat.COLUMNS / 2) * broad - _columns() / 2


## The frame goes at once.
func _drop_frame() -> void:
	if _drawn:
		_frame.leave(_drawn)
	_drawn = null
	_drawn_goes = -1


## How many columns the screen has when it is counted in 480 lines; 640 at 4:3.
func _columns() -> float:
	var size := _frame.get_viewport_rect().size
	return size.x / size.y * PortFlat.LINES


## In a picture of 16:9 the frame is a third broader.
func _broad() -> float:
	return clampf(_columns() / PortFlat.COLUMNS, 1, 4 / 3.0)


## The person with that number in the fight; the picture copies how he stands.
func _actor(who: int) -> PortActor:
	for f in _fight.fighters:
		if f.id == who and f.copy == 0:
			return f.actor
	return null


## What he holds goes with him into the picture.
func _carried_by(who: int) -> Array:
	for f in _fight.fighters:
		if f.id == who and f.copy == 0:
			return [f.arms, []]
	return [null, []]


## Between two rounds: where on the screen the picture is cut, and the copy in it stands as he does. u: 0 = the round before, 1 = this one.
func show_between(u: float) -> void:
	var size := _frame.get_viewport_rect().size
	var line := size.y / PortFlat.LINES
	if _drawn and _spread != _broad():                   # the window has another shape now
		var goes := _drawn_goes
		_draw_frame()
		_drawn_goes = goes
	_busts.cut = Rect2(INSIDE.position.x * _broad() * line, INSIDE.position.y * line, INSIDE.size.x * _broad() * line, INSIDE.size.y * line)
	_busts.show_between(u, _actor)
	_frame.queue_redraw()


## Fighter_CanShout. Nobody begins while the page of the four links is open.
func can(who: PortFighter, number: int) -> bool:
	if _field.link_choice and _field.link_choice.up > 0:
		return false
	if not number in [LIES, CRY] and who.state() in [10, 11]:
		return false
	return (kind_of(number)[1] & COVERS or not _in_way()) and who.effects.lets(PortEffects.LETS_SPEAK)


## The player's fighter or his target stands where the words and the picture come.
func _in_way() -> bool:
	if not _fight.led:
		return false
	var me := _fight.led.actor as PortFighter
	for a: PortFighter in [me, me.target]:
		if not a:
			continue
		var low := _seen_at(a.at)
		var high := _seen_at(a.at - Vector3(0, _fight.signs.measure(a)[1] / 2, 0))
		if maxf(low.x, high.x) >= -320 and minf(low.x, high.x) <= -320 / 3.0 and maxf(low.y, high.y) >= 80 and minf(low.y, high.y) <= 240:
			return true
	return false


## Of 640 x 480, from the middle, downwards.
func _seen_at(at: Vector3) -> Vector2:
	var camera := get_viewport().get_camera_3d()
	if not camera:
		return Vector2(1000, 0)
	var size := camera.get_viewport().get_visible_rect().size
	return (PortFraming.seen_at(camera, Vector3(at.x, -at.y, -at.z) * 0.01) - size / 2) / size * Vector2(640, 480)


## Shout_IsOver.
func _is_over(c: Call) -> bool:
	if not c.who.effects.lets(PortEffects.LETS_SPEAK):
		return true
	if heard >= 60:
		if c.who.state() in [9, 12]:
			if not c.who.thrown_down:
				_firm = true
				start(c.who, CRY)
				_firm = false
			return true
		if not c.kind[1] & COVERS and _in_way():
			return true
	if c.kind == COMMAND and (not c.who.orders or c.who.orders.giving == -1):
		return true
	var most: float = 60.0 if row.size() > 1 and row[1].kind == COMMAND else c.kind[2]
	return heard > most or not (message.up or _people.message.up)      # his script waits until no message is up, whosever it is


## Shout_Play: does the reason for it still hold? Then his words and his voice. false = it does not. Who has no words for it begins all the same, and is over in the next round.
func _play(c: Call) -> bool:
	var f := c.who
	var state := f.state()
	match c.number:
		DANGER:
			if _share(f) > LITTLE:
				return false
		MANY:
			if _aim_at(f) <= 2:
				return false
		SPELL:
			if state != 14:
				return false
		PRAYS:
			if state != 16:
				return false
		CRY:
			if state in [10, 11]:
				return false
	if c.number >= 100 and c.number < 200 and f.effects.ailment != c.number - 100:
		return false
	var found := _words(f.id, c.number)
	c.waits = false
	if found.is_empty():
		_people.message.close()
		_shows = 0
		return true
	if c.number in [STOLE, ROBBED]:
		var what: String = PortBag.thing(_people.data, f.stolen[0]).get("name", "") if f.stolen else ""
		found.text = JSON.parse_string(JSON.stringify(found.text).replace(NAME_OF_THING, JSON.stringify(what).trim_prefix("\"").trim_suffix("\"")))
	_people.message.close()                              # a line of a lesson that is still up goes (Shout_Play)
	message.start(found.line, found.text, func(_who: int) -> String: return "", f.id)
	var sound := _people.sound
	for v: Array in found.voices:
		if PortSound.KINDS.has(v[0]):
			sound.say(PortSound.KINDS[v[0]], v[1] * 10000 + f.id, v[2], PortNoiseOrders.mark_of(v[4][0], f.id | f.copy << 16, int(SCRIPT), 0))
		else:                                            # a noise, as when he cries out: it goes along with him (Cmd75_Sound). In a fall the movement orders the same one, and both are played
			PortNoiseOrders.begin(sound, v[3], v[4], f.id | f.copy << 16, int(SCRIPT), 0, func() -> Vector3: return f.at)
	log.append([f.id, c.number, found.text[1][0]["text"]])
	_shows = 1 if c.kind[1] & FACE else 0
	return true


## Somebody is about to take `whom` as a new target. If two others aim at him already and the fight has lasted half a minute, he remarks on it (Fighter_SetTarget). It is asked before the new one
## counts; whether there are really more than two is asked again when his turn comes.
func aimed_at(whom: PortFighter) -> void:
	if whom.side == 0 and time >= MANY_FROM and _aim_at(whom) == 2:
		start(whom, MANY)


## How many aim at him. Only people count, as in the original.
func _aim_at(f: PortFighter) -> int:
	return _fight.fighters.filter(func(o: PortFight.Fighter) -> bool: return o.id < 2000 and o.actor.shown and (o.actor as PortFighter).target == f).size()


## What his script does for this number: {line, text, voices: [[set, number, loud, bits, words of the command] ..]}, empty = nothing.
func _words(who: int, number: int) -> Dictionary:
	if not _texts.has(who):
		var path := _people.data.path_join("scripts/people/%d.json" % who)
		var all: Dictionary = PortKnown.json(path)
		var plan: Dictionary = all.get(PLAN, {})
		_texts[who] = [plan.get(SCRIPT, {}).get("0", []), plan.get("text", {})]
	var words: Array = _texts[who][0]
	if not words:
		return {}
	var r := PortScripts.open(words, 13, 0, who)
	var i := -1
	for l in r.labels():
		if int(r.words[l]) >> 28 & 7 == 0 and int(r.words[l]) >> 8 & 0xfffff == number:
			i = int(l) + 1
	var out := {}
	var voices := []
	for guard in 40:
		if i < 0 or i >= r.words.size():
			break
		var w := int(r.words[i])
		var op := w & 255
		var a := r.words.slice(i + 1, i + 1 + (w >> 8 & 255 if op < 0xf0 else 0))
		i += 1 + a.size()
		match op:
			0:
				break
			2:
				var c := int(a[0])
				if c >> 24 == 0 or _people.scripts.holds(c >> 24, int(a[1]), int(a[2]), r):
					i += (c & 0xffffff) - ((c & 0x800000) << 1)
			0x89:
				var line := int(a[0]) & 0xffff
				var said: Array = _texts[who][1].get(str(line), [])
				if said and said[1]:
					out = {line = line, text = said, voices = voices}
			0x75:
				voices.append([int(a[0]) >> 16 & 31, int(a[1]), int(a[2]) & 0xffff, w >> 16 & 255, PackedInt64Array(a)])
	return out
