class_name PortFightShow
extends Node3D
## What the player needs to read a fight, and what it sounds like: the bars of the one who is led and of the others of his side, the numbers that rise from those who were hit, the mark on the target,
## the sparks and noises of blows, and the voices and noises the movements order.
## PlayerBar_*, PartyBar_*, Fight_ShowNumber, TargetMark_*, HitSpark_Make and the end of Fighter_TakeHit of the game.

const FADES_AWAY := 0x65           # noise of set 0
const TARGET := "2031"  # figure of the mark on the target
const ORDER := "2133"              # figure of the mark on whom the leader's order is about
const OUT_OF_IT := 0x16            # piece of the first row that darkens the face
const ILL_AT := 0x19               # and the one in whose place the picture of an ailment comes
const SPARK := "1997"  # figure of the sparks
const CRITICAL := 8                # its movements (HitSpark_Table, whose entries HitSpark_Make is asked for by their place, not by the number of the movement)
const GUARD := 3                   # a ring that closes, no rays
const GUARD_BREAKS := 4
const SECOND := 2                  # besides the first, out of an Attack Link
const THEFT := "2060"  # figure of the spark when something was stolen
const SWING := "1998"              # the way of a blade, called by the scripts of attacks
const SWING_FADES := 12.0          # rounds, when the attack is broken off
const FIRST_FIGURE := 2004         # the figures from 4001 on are files less this
const PARTY := [0x44, 0x46, [0x4a, 0x4c, 0x4e], [0xf4, 0xf6, 0xf8]]      # moving pictures: how it is built, comes in, HP change, danger; each row its own
const PLAYER := [0x50, 0x52, 0x56, 0xf2]  # the same four for the one who is led
const LEAD_WINDOW := 8             # the bar of the one who is led, as scripts call it
const PARTY_WINDOW := 21           # the bars of the others
const NUMBERS_WINDOW := 14         # what rises over who is hit
const NOTES_WINDOW := 16           # the signs over the heads
const CLOSES := 2                  # orders of these windows
const COME_IN := 11
const GO_OUT := 12
const PLAYER_OUT := 0x54  # how his bar goes
const PARTY_OUT := 0x48  # and the others'
const VOLTY := [0x58, 0xe2, 0xe4]  # changes, low, full
const NUMBER := 10                 # moving picture of a number, built and moved by the same
const MISS := 12                   # and of the word for a miss
const FROM_ATTACK_LINK := Vector3(0.9, 0.2, 0.1)      # the second spark of a blow out of an Attack Link
const ABOVE := 50.0                # the number, over the place of the fighter
const TOTAL := [270, 272, 276, 274]  # the sum of damage in a volty attack: built, comes, counts, leaves
const TOTAL_DIGITS := [Vector2(0, 0), Vector2(0xc8, 0xe0), Vector2(0x28, 0x40), 0x24, 1]      # where its large digits lie: the 0, the stroke, size, how the sheet is read, palette
const PLACES := 14                 # numbers at once, those that wait among them; one more is not shown (HitNumbers_Add)
const DANGER := 0.3                # share of the HP below which the bar blinks
const TONES := [Color(1, 1, 1, 1), Color(0xaf / 128.0, 0x46 / 128.0, 0x23 / 128.0), Color(0x8c / 128.0, 0x8c / 128.0, 0x8c / 128.0), Color(0x8a / 128.0, 0xa2 / 128.0, 0x30 / 128.0), Color(0x64 / 128.0, 0x82 / 128.0, 0xa2 / 128.0)]  # colours of numbers: plain, own side, enemies, healing..
const GUARDS := [Vector3(0.3, 0.4, 1.3), Vector3(1.0, 0.55, 1.0), Vector3(1.7, 0.4, 0.2)]      # guarded hits in a row: blue, pink, red
const MISSED := 0x11               # noise of set 0: a blow that does not meet, and how loud it is
const MISSED_LOUD := 0xdc
const VOICES := [4, 2]            # so many sets of voices at most: for Jack's side, and for all others
const HAS_VOICE := 24              # bit of the order of a fight: this enemy brings his voice
const LOUD := 0x70                 # how loud noises are, as the game counts
const FLASH := 5                   # rounds the picture is brighter for a critical hit, and until it can be again
const FLASH_AGAIN := 20  # rounds

const TOLD_FOR := 300              # rounds the mark of a command stands in the bar
const TOLD_MARK := 10              # part of the first row
const CHANGES := 10                # places from here on for the movement of changed HP, one for each row, so that a second blow begins it anew

## The bar of one of the party at the edge of the picture: name, HP and gauge, and what blinks in it.
class Bar:
	var told := 0                      # rounds the mark of a command is still seen
	var who: PortFight.Fighter  # whose bar
	var thing: PortFlat.Thing         # its picture
	var hp := -1                      # as it is written now; -1 = nothing yet
	var most := -1                    # and the most HP beside it
	var before := 0                   # HP before the last change, for the bar behind
	var volty := -1                   # the same for the gauge, 0 to 100
	var blinks := -1               # place of the movement that runs, -1 = none
	var glows := -1                   # the same for the gauge
	var glow := 0                     # which movement that is: low, full, 0 = none
	var usual := {}                # piece -> its colours without blinking
	var ill := 0                   # ailment whose picture is there, 0 = none
	var badge: PortFlat.Thing      # that picture

## A number that rises from somebody who was hit or healed.
class Number:
	var thing: PortFlat.Thing  # the moving picture
	var over: PortActor  # whom it rises from

var flat: PortFlat  # draws bars and numbers
var _fight: PortFight  # that is shown
var _sound: PortSound  # of the game
var _data := ""  # folder of the converted data
var _mods: Mods  # may replace pictures
var _bars: Array[Bar] = []  # the one who is led first
var _numbers: Array[Number] = []  # that still rise
var _mark: PortMark  # on the target
var _order_mark: PortMark          # under whom the order names that was given to the one the player leads
var _ordered: PortFighter          # and who that was in the round before
var _later: Array = []             # numbers that wait: [rounds left, over whom, value, tone]
var _held := false  # the target was held in the round before
var _leads: PortFight.Fighter      # who was led in the round before
var _aimed: PortFighter  # whom the mark is on
var _signs: PortLeadShow  # of the additions, null = without
var news: PortLeadNews  # lines about who leads
var _sparks: Array[PortMark] = []  # seen now
var _spent := {}                   # file -> sparks that are over and wait for their next use
var _swings := {}                  # mark -> [fighter, place and turn as he sees them]: goes along with him
var _orders := {}                  # fighter -> movement -> [time, bits and words of a noise, or a swing, or nothing = the swing stays where it is]
var _runs := {}                    # fighter -> [movement, time] of the round before
var _broken := {}                  # fighter -> which of his movements a hit has broken off (PortMoves.begun): it makes no noise any more
var asks: PortFightOrders          # what the movements order besides: faces, the end of noises, shaking
var _sets := {}                    # fighter -> number of his set of movements, as it was read
var _slots: Array = []  # places of voices, given back at the end
var _flash := ColorRect.new()  # over the picture
var _blind := PortBlindSight.new()  # the coarse picture of who is blind, under everything else that is flat
var _flash_for := 0  # rounds
var called: PortActionName         # the name of what is being used or ordered
var _total: PortFlat.Thing         # the sum of damage while a volty attack is shown (window 27)
var heads: PortHeadNotes           # the sign over a head: "!" of a Box Link, or what a command or link gives him
var _sum := 0                      # and how much it is
var row: PortHitCount              # how many hits the target has taken in a row, null = without pictures
var _behind_film := false          # a volty attack has the picture: bars, mark and sparks are away (order 8 and the hidden windows of its script)
var _away: Array[int] = []         # windows of bars that a script has sent out and not called in again
var _closed := false               # the fight is decided; only what flies about ends


## Everything a fight shows, made before the first round so that nothing has to be read while it runs. PlayerBar_Open, PartyBar_Open and TargetMark_Load of the game.
static func open(data: String, mods: Mods, fight: PortFight, sound: PortSound) -> PortFightShow:
	var s := PortFightShow.new()
	s._data = data
	s._mods = mods
	s._fight = fight
	s._sound = sound
	s.asks = PortFightOrders.open(sound)
	fight.missiles.noises.sound = sound
	fight.missiles.noises.shakes = s.asks
	fight.hears_last = s._orders_of
	var layer := CanvasLayer.new()
	layer.layer = 0
	s.add_child(layer)
	layer.add_child(s._blind)
	s._flash.color = Color(0.5, 0.5, 0.5, 0.25)
	s._flash.set_anchors_preset(Control.PRESET_FULL_RECT)
	s._flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	s._flash.visible = false
	layer.add_child(s._flash)
	s.flat = PortFlat.open(data, "fight", mods)
	layer.add_child(s.flat)
	if fight.played:
		s._signs = PortLeadShow.over(fight.played)
		layer.add_child(s._signs)
	var first := [[TARGET, s._make_mark], [ORDER, s._make_order_mark]]
	for i in 7:                                          # made before the first blow, or the picture stops for it
		var file: String = SWING if i < 3 else SPARK
		first.append([file, s._spare_spark.bind(file)])
	if fight.puts_off:
		fight.later.append_array(first)
	else:
		for x: Array in first:
			(x[1] as Callable).call()
	s.news = PortLeadNews.open(s.flat)
	if s.flat.there():
		s._make_bars()
		s.row = PortHitCount.new(s.flat)
	for f in fight.fighters:
		s._read_orders(f)
	s._take_voices()
	return s


## The mark on the target, not seen yet.
func _make_mark() -> void:
	_mark = PortMark.open(_data, _mods, TARGET)
	if _mark:
		add_child(_mark)
		_mark.visible = false
		_mark.play(1)


## The mark under whom an order names; hidden until there is one.
func _make_order_mark() -> void:
	_order_mark = PortMark.open(_data, _mods, ORDER)
	if _order_mark:
		add_child(_order_mark)
		_order_mark.visible = false
		_order_mark.play(1)


## One spark of this file for later.
func _spare_spark(file: String) -> void:
	var m := _new_spark(file)
	if m:
		_spent[file].append(m)


## Gives back the places for voices this fight has taken.
func _exit_tree() -> void:
	for n: int in _slots:
		_sound.slots.erase(n)


## The big bar of the one who is led, and small ones with faces for the others among the first four of the party. PlayerBar_Draw, PartyBar_Draw, PartyBar_FillEntries.
func _make_bars() -> void:
	var party := _fight.of_party().filter(func(f: PortFight.Fighter) -> bool: return f != _fight.led)
	if _fight.led and not LEAD_WINDOW in _away:
		var b := Bar.new()
		b.who = _fight.led
		b.thing = flat.make(PLAYER[0])
		for n: int in [2, 3, 6, 0xe, 0x10]:
			b.usual[n] = b.thing.part(n).colours.duplicate()
		b.thing.part(1).to_edge = true                   # the dark strip: its left edge lies outside the picture at 16:9
		b.thing.begin(PLAYER[1])
		_bars.append(b)
	if not party or PARTY_WINDOW in _away:
		return
	var all := flat.make(PARTY[0])
	for i in mini(party.size(), 3):                      # the last of them stands at the right
		var b := Bar.new()
		b.who = party[i]
		b.thing = all
		var row := mini(party.size(), 3) - 1 - i
		b.usual = {row = row}
		for n: int in [row + 1, row + 4, row + 7, row + 0x13]:
			all.part(n).show()
			b.usual[n] = all.part(n).colours.duplicate()
		var face := all.part(row + 0x13)
		face.picture = flat.face(b.who.id, b.who.model)
		face.show(face.picture != null)
		face.cut = Vector2.ONE
		face.size = Vector2(62, 62)
		face.scale *= 64 / 62.0
		(b.who.actor as PortFighter).told_command = func() -> void: b.told = TOLD_FOR
		_bars.append(b)
	all.begin(PARTY[1])


## The ailment of a companion beside his face, once the bars have come in, and a dark red sheet over the face of who is out of the fight (PartyBar_Draw).
func _show_state(b: Bar) -> void:
	var row: int = b.usual.row
	var a := b.who.actor as PortFighter
	b.thing.part(row + OUT_OF_IT).show(a.gone)
	if _comes_in(b):
		return
	var ill := 0 if a.gone or a.effects.ailment == PortEffects.DEFEATED else a.effects.ailment
	if ill != b.ill:
		b.ill = ill
		_take_sign(b)
		b.badge = PortAilmentSign.beside(flat, b.thing, b.thing.part(row + ILL_AT), ill)


## Do the bars of the companions still slide in? Until they stand nothing in them moves or blinks (PartyBar_ShowChange, PartyBar_ShowDanger).
func _comes_in(b: Bar) -> bool:
	return b.thing.runs.has(0) and is_same(b.thing.runs[0].move, flat.move(PARTY[1]))


## The picture of an ailment goes.
func _take_sign(b: Bar) -> void:
	if b.badge:
		flat.leave(b.badge)
		b.badge = null


## Another one is led now: his bar becomes the big one.
func new_lead() -> void:
	_aimed = null
	_bars_anew()


## The bars are built once more and come in. Their way is counted from where they are built, so the old ones cannot come in a second time: each time would carry them further
## (PlayerPage_ComeIn 203e3930 and StatusPage_ComeIn 203e9750 make them new as well).
func _bars_anew() -> void:
	for b in _bars:
		_take_sign(b)
		flat.things.erase(b.thing)
	_bars.clear()
	if flat.there() and not _closed:
		_make_bars()


## The menu, a film or the look round at the beginning is over: the bars slide in anew, and the name of what was used or ordered stands for another three seconds
## (PlayerPage_ComeIn, StatusPage_ComeIn). The mark of a command in a bar and the mark on the ground go on as they were.
func come_in() -> void:
	var told := {}
	for b in _bars:
		told[b.who] = b.told
	_bars_anew()
	for b in _bars:
		b.told = told.get(b.who, 0)
	if called and not _closed:
		called.reopen()


## Once a round: HP, Volty gauge, blinking when little is left, and the mark of a command. Only what has changed is written; the most HP is compared by itself, a blow is not needed.
## The player's bar has a movement for a loss only, those of the companions for every change (PlayerPage_Update, BattleMenu_UpdatePeople).
func _show_bar(b: Bar) -> void:
	var led := not b.usual.has("row")
	var row: int = b.usual.get("row", 0)
	var hp := 0 if (b.who.actor as PortFighter).gone else int(b.who.values.record["hp"])
	var most := b.who.values.most_hp()
	var t := b.thing
	if hp != b.hp or most != b.most:
		var moves := b.hp >= 0 and (hp < b.hp if led else hp != b.hp and not _comes_in(b))      # whether the change is played
		if b.hp >= 0 and hp != b.hp:
			b.before = b.hp
		b.hp = hp
		b.most = most
		t.part(6 if led else row + 7).share(hp, most)
		t.part(8 if led else row + 0x10).share(b.before, most)
		if moves:
			t.begin(PLAYER[2] if led else PARTY[2][row], -1 if led else CHANGES + row)
		if led:
			var all := PortFlat.digits(hp, 4) + [10] + PortFlat.digits(most, 4)
			t.part(0xa).number = all
			t.part(0xb).number = all
	if led and hp <= 0:                                  # he lies there: gauge and blinking stay as they were
		return
	var low := hp > 0 and hp < DANGER * most
	if low != (b.blinks >= 0) and (led or not _comes_in(b)):
		if low:
			b.blinks = t.begin(PLAYER[3] if led else PARTY[3][row])
		else:
			t.stop(b.blinks)
			b.blinks = -1
			for n: int in ([2, 6] if led else [row + 1, row + 4, row + 7, row + 0x13]):
				t.part(n).colours.assign(b.usual[n])
	if not led:
		_show_state(b)
		t.part(row + TOLD_MARK).show(b.told > 0)              # he was just given a command
		b.told = maxi(b.told - 1, 0)
		return
	var volty := clampi(int(b.who.actor.gauge), 0, 100)
	if volty == b.volty:
		return
	t.part(7).share(volty, 100)
	if b.volty >= 0:
		t.part(9).share(b.volty, 100)
		if volty < b.volty:                              # only a loss is played; a gain is just there (PlayerPage_Update)
			t.begin(VOLTY[0])
	b.volty = volty
	for n: int in [0xc, 0xd]:
		t.part(n).number = PortFlat.digits(volty, 3) if volty < 100 else []
	t.part(0x11).show(volty == 100)
	var glow: int = VOLTY[1] if volty < 10 else VOLTY[2] if volty == 100 else 0
	if glow == b.glow:                                   # one that runs goes on and does not begin anew with each point of the gauge (PlayerBar_ShowLowGauge)
		return
	b.glow = glow
	if b.glows >= 0:
		t.stop(b.glows)
		b.glows = -1
		for n: int in [3, 0xe, 0x10]:
			t.part(n).colours.assign(b.usual[n])
		t.part(0x10).show(false)                             # the flash over the full gauge (PlayerBar_EndFullGauge)
	if glow:
		b.glows = t.begin(glow)


## The numbers that wait: each is made when its time has come, unless he has left meanwhile (HitNumbers_Update).
func _count_waits() -> void:
	for n: Array in _later.duplicate():
		n[0] -= 1
		if n[0] < 0:
			_later.erase(n)
			if not (n[1] as PortFighter).gone:
				number(n[1], n[2], n[3])


## Below 0 a word is shown instead of digits. Its middle stands over him, and it keeps the colour of its sheet on both sides (HitNumber_Set 203e4c20).
func number(over: PortActor, value: int, tone: int) -> void:
	if not flat.there():
		return
	var n := Number.new()
	n.over = over
	var build := NUMBER if value >= 0 else MISS
	n.thing = flat.make(build)
	n.thing.begin(build, 0, 0)
	if value < 0:
		var word := n.thing.part(1)
		n.thing.at.x = -(int(word.size.x * word.scale.x) >> 1)
	else:
		var digits := PortFlat.digits(mini(value, 9999), 4)
		var many := digits.filter(func(d: int) -> bool: return d >= 0).size()
		n.thing.at.x = many * 10 - 80
		for i in 4:
			for k in 2:                                      # the digit, and its shadow
				var p := n.thing.part(7 - 2 * i + k)
				p.show(digits[i] >= 0)
				p.cut.x = 20 * maxi(digits[i], 0)
				if not k:
					p.colour(TONES[tone])
	_numbers.append(n)


## A script orders one of the windows of the fight in or out (command 1b): the lessons have the bars only while Jack practises. false = there is no such order here.
## Who is in already does not come in anew (PlayerPage_ComeIn, StatusPage_ComeIn make only what is missing).
func window_order(window: int, order: int) -> bool:
	if order not in [CLOSES, COME_IN, GO_OUT]:
		return window == PARTY_WINDOW and order == 1     # made anew, with who is in the party now; its bars wait for the order to come in
	match window:
		LEAD_WINDOW, PARTY_WINDOW:
			var led := window == LEAD_WINDOW
			if order == COME_IN and window in _away:
				_away.erase(window)
				if flat.there() and not _closed:
					var others: Array[int] = _away.duplicate()
					_away.append(PARTY_WINDOW if led else LEAD_WINDOW)      # that one is as it is
					_make_bars()
					_away = others
			elif order != COME_IN and not window in _away:
				_away.append(window)
				_send_bars(func(b: Bar) -> bool: return led != b.usual.has("row"))
		NUMBERS_WINDOW:
			if order == CLOSES:
				for n in _numbers:
					flat.leave(n.thing)
				_numbers.clear()
				_later.clear()
		NOTES_WINDOW:
			if order != COME_IN and heads:
				heads.clear()
		_:
			return false
	return true


## The bars that `which` chooses slide out.
func _send_bars(which: Callable) -> void:
	for b: Bar in _bars.filter(which):
		_take_sign(b)
		if not b.thing.leaves:
			flat.leave(b.thing, PARTY_OUT if b.usual.has("row") else PLAYER_OUT)
		_bars.erase(b)


## A volty attack takes the picture, or gives it back: then the bars come in anew. Command 11 with bit 100 (hex), and orders 10 and 11 of windows 8, 16 and 21.
func make_way(on: bool) -> void:
	_behind_film = on
	if on:
		for b in _bars:
			b.thing.pieces_shown = false
			if b.badge:
				b.badge.pieces_shown = false
		if called:
			called.put_away()
		news.drop()
		if row:
			row.drop()
	else:
		come_in()
	for m in _sparks:
		m.visible = not on
	for m: PortMark in [_mark, _order_mark]:
		if m and on:
			m.visible = false
	if _signs:
		_signs.visible = not on


## Damage to the sum in the corner; the first shows it. value: as the script hands it over; tone: 1 = the party's side was hit, 2 = an enemy.
## DamageTotal_Add, DamageTotal_Count, DamageTotal_Draw.
func add_to_sum(value: int, tone: int) -> void:
	if not flat.there():
		return
	if not _total:
		_sum = 0
		_total = flat.make(TOTAL[0])
		_total.begin(TOTAL[1])
	else:
		_total.runs.clear()
		_total.part(9).show()
		_total.begin(TOTAL[2])
	_sum = mini(_sum + value, 9999)
	var digits := PortFlat.digits(_sum, 4)
	for i in 4:                                          # part 1 are the ones; parts 5 to 8 are the shine behind them
		for behind in 2:
			var p := _total.part(1 + i + 4 * behind)
			p.digit = TOTAL_DIGITS
			p.number = [digits[3 - i]] if digits[3 - i] >= 0 else []
			p.show(false)
			if behind:
				p.tint = TONES[tone % 3] if tone % 3 else Color.TRANSPARENT


## The sum goes. DamageTotal_Leave.
func end_sum() -> void:
	if _total:
		flat.leave(_total, TOTAL[3])
		_total = null


## The fight is decided: the bars go, the numbers and the mark too (Fight_Over closes these windows).
func close() -> void:
	_closed = true
	_send_bars(func(_b: Bar) -> bool: return true)
	if row:
		row.leave()
	for n in _numbers:
		flat.leave(n.thing)
	_numbers.clear()
	_later.clear()
	if called:
		called.leave()
		called = null
	for m: PortMark in [_mark, _order_mark]:
		if m:
			m.visible = false


## One round. still: the world stands still, only the waits of the numbers go on.
func step(still := false) -> void:
	if not _behind_film:
		_count_waits()
	for f in _fight.fighters:
		var a := f.actor as PortFighter
		for d: Dictionary in a.news:
			_tell(f, a, d)
		a.news.clear()
		_hear_body(f, a)
	for n: Array in _fight.signs.heard:                   # an ailment begins or ends, somebody leaps
		_noise_at(0, n[0], n[2] if n.size() > 2 else LOUD, n[1])
	_fight.signs.heard.clear()
	if _fight.refused:
		_fight.refused = false
		_sound.noise(0, PortPage.REFUSE, PortPage.LOUD, 0)
	_blind.step(_fight.signs.blinded, still)              # also during a volty film: that hides only people, and nothing but the end of a fight hides the blocks (Blind_SetHidden)
	for b in _bars:
		_show_bar(b)
	if row and not _closed:
		var aim := (_fight.led.actor as PortFighter).target if _fight.led else null
		row.step(aim.hits[0][0] if aim else 0)
	for n in _numbers.duplicate() as Array[Number]:
		if not n.thing.runs:
			flat.things.erase(n.thing)
			_numbers.erase(n)
	if not heads:
		heads = PortHeadNotes.new(_fight, flat)
	heads.step(_closed)
	if called and called.step():
		called = null
	news.step()
	if still and not _closed and not _behind_film and not _fight.blast:      # a volty attack is no halt of the game; the halt of a blow holds numbers and bars as well; only the waits of numbers run on (Time_DrawStandstill, HitNumbers_Update)
		flat.rest()
	else:
		flat.step()
	_flash_for -= 1
	_flash.visible = _flash_for > FLASH_AGAIN - FLASH
	if _behind_film:
		for f in _fight.fighters:                            # who strikes has dropped what he was doing
			asks.step(f, true)
		return
	if still and not _closed:
		for m in _sparks:
			m.rest()
		for m: PortMark in [_mark, _order_mark]:
			if m:
				m.rest()
		return
	if not _closed:
		_follow_target()
		_follow_order()
	for m in _sparks.duplicate() as Array[PortMark]:
		for s: Array in m.step():
			_noise_at(int(s[0]), int(s[1]), s[2], m.at)
		if m.clear < 1:
			m.clear -= 1 / SWING_FADES
		if m.over or m.clear <= 0:
			_sparks.erase(m)
			_swings.erase(m)
			m.visible = false
			_spent[m.file].append(m)
	asks.swing()
	for f in _fight.fighters:
		if _sets.get(f, -1) != f.moves:                      # who has joined in the middle, or holds another weapon now
			_read_orders(f)
		asks.step(f)                                         # before the noises that begin: the end of the last movement comes first
		if f.actor.shown:
			_orders_of(f)
	for m: PortMark in _swings:
		_carry(m)


## One hit that somebody took: number, spark, flash and noise. a = him as an actor, d = what PortHarm has noted. The end of Fighter_TakeHit.
func _tell(f: PortFight.Fighter, a: PortFighter, d: Dictionary) -> void:
	if d.get("quiet", false):
		return
	if not d.has("hit") or int(d.hit["damage"]):          # Fighter_TakeHit: a hit of damage kind 0 takes no HP and shows no number
		var shown := [a, -1 if d.missed else d.damage, 3 if d.get("gain", false) else 1 if f.side == 0 else 2]
		if _numbers.size() + _later.size() >= PLACES:
			pass
		elif d.get("wait", 0):
			_later.append([d.wait] + shown)
		else:
			number.callv(shown)
	if not d.has("by"):
		return
	if row and not d.missed and int(d.hit["damage"]) and _fight.led and d.by == _fight.led.actor and d.by.target == a:
		row.note()
	var hit: Dictionary = d.hit
	var from: Vector3 = d.from if d.has("from") else _from_where(d.by, int(hit["me"]))
	var place := a.blows.nearest(a, PortBlows.IS_HIT, from)[0] as Vector3
	var way := atan2(a.at.x - d.by.at.x, a.at.z - d.by.at.z) + PI
	var id := int(hit["m18"])
	var loud := LOUD
	if d.missed:
		id = MISSED
		loud = MISSED_LOUD
	elif d.get("stolen", false):                         # goes before all others
		_spark(THEFT, 1, place, way)
	elif d.critical:
		_spark(SPARK, CRITICAL, place, way)
	elif d.how == PortHarm.GUARDED:
		var m := _spark(SPARK, GUARD, place, way)
		if m:
			m.tone = GUARDS[clampi(a.hits[1][0] - 1, 0, 2)]
	elif d.how == PortHarm.BROKEN:
		_spark(SPARK, GUARD_BREAKS, place, way)
	elif int(hit["m4"]) and int(hit["m3"]):
		_spark(str(int(hit["m4"]) - FIRST_FIGURE), int(hit["m3"]), place, way)
	if not d.missed and d.by.link:                       # what a blow out of these links shows besides
		var number_of := (d.by.link as PortLinks.Link).number
		if number_of == PortLinks.BOX:
			a.signs_due.append("boxed")
		elif number_of == PortLinks.ATTACK:
			var m := _spark(SPARK, SECOND, place - Vector3(sin(way), 0, cos(way)) * 100, way)
			if m:
				m.tone = FROM_ATTACK_LINK
	if d.critical and not d.missed and _flash_for <= 0:   # also when the same blow has stolen something, which has the spark (Fighter_TakeHit)
		_flash_for = FLASH_AGAIN
	var sparks: bool = not d.missed and (d.get("stolen", false) or d.critical or d.how in [PortHarm.GUARDED, PortHarm.BROKEN] or int(hit["m4"]) and int(hit["m3"]))
	if d.how == PortHarm.GUARDED and not d.missed:
		id = 0x43
	elif d.how == PortHarm.BROKEN and not d.missed:
		id = 0x45
	if id != 0xffff:
		_noise_at(0, id, loud, place if sparks else a)       # it comes from the spark, which stays; without one from whoever was hit, wherever he flies


## What is heard when one who was defeated fades away (Defeat_Update).
func _hear_body(f: PortFight.Fighter, a: PortFighter) -> void:
	if a.fades:
		_noise_at(0, FADES_AWAY, LOUD, a, 0)
	a.fades = false


## The middle of the first shape he strikes with.
func _from_where(who: PortFighter, bit: int) -> Vector3:
	for s: Array in who.blows.shapes:
		var node := who.moves.numbered(s[0])
		if int(s[1]) & bit and node >= 0 and node < who._is.size():
			return PortBlows._back(who._is[node] * (Vector3(s[6], -s[7], -s[8]) * 0.01))
	return who.at


## Shows a figure like the spark of a hit at `place`, turned by `way` (radians), with that movement of it. One that is over is used again. HitSpark_Make.
func _spark(file: String, movement: int, place: Vector3, way: float) -> PortMark:
	var m: PortMark = _spent[file].pop_back() if _spent.get(file) else _new_spark(file)
	if m:
		m.begin_new()
		m.at = place
		m.heading = way
		m.play(movement)
		m.spin()
		_sparks.append(m)
	return m


## Reads one more of such a figure and keeps it out of sight; null = there is none of that number.
func _new_spark(file: String) -> PortMark:
	var m := PortMark.open(_data, _mods, file)
	if m:
		_spent.get_or_add(file, [])
		m.visible = false
		add_child(m)
	return m


## A noise of a set. from: the place it stays at, or somebody it goes along with (Sound_Play hangs it on a figure).
func _noise_at(set_of: int, n: int, loud: float, from: Variant, mark := 0x80000000) -> void:
	var who := from as PortActor if from is PortActor else null
	var place: Vector3 = who.at if who else from
	_sound.noise(set_of, n, loud, mark, func() -> Vector3: return who.at if who else place)


## The mark lies on the ground, also when the target flies; in water on its surface (TargetMark_Follow 203872a0).
func _follow_target() -> void:
	var a := _fight.led.actor as PortFighter if _fight.led else null
	if not a or not a.shown:
		if _mark:
			_mark.visible = false
		return
	if a.sought:                                         # only what he picks himself is heard, not whom confusion or somebody else gives him (PadBrain_PickTarget)
		_sound.noise(0, 0xc, LOUD, 0)
	a.sought = false
	if _fight.led != _leads:                             # whoever is led from now on holds nobody yet, and that is silent (PadBrain_EndLead, PadBrain_SetUp)
		if _held and _mark:
			_mark.play(1, 6)
		_held = false
		a.holds = false
		_leads = _fight.led
	if a.holds != _held:
		_held = a.holds
		_sound.noise(0, 1 if _held else 2, LOUD, 0)
		if _mark:
			_mark.play(2 if _held else 1, 6)
	if not _mark:
		return
	var to := a.target
	_stand_under(_mark, to, to != _aimed)
	_aimed = to


## The second mark: under whom the order is about that somebody else gave to the one the player leads. Never while he leads the party himself.
func _follow_order() -> void:
	if not _order_mark:
		return
	var to := ordered_against(_fight)
	_stand_under(_order_mark, to, to != _ordered)
	_ordered = to


## Whom that is, null = nobody (OrderMark_Whom).
static func ordered_against(fight: PortFight) -> PortFighter:
	var led := fight.led.actor as PortFighter if fight.led else null
	if not led or led.leads or not led.orders or not fight.fighters.any(func(f: PortFight.Fighter) -> bool: return f.side == 0 and f.leads):
		return null
	var order := led.orders.at_hand()
	return order[1] if order else null


## A mark stands on the ground under somebody, also when he flies, and is not seen without him. new: he is another one than in the round before, so it does not glide to him.
func _stand_under(mark: PortMark, to: PortFighter, new: bool) -> void:
	mark.visible = to != null and to.shown
	if mark.visible:
		mark.at = to.at
		if to.ground:
			to.ground.under(to.at)
			if to.ground._open():
				mark.at.y = PortTread.height(to.ground)
		if new:
			mark._was = Vector3.INF
	mark.step(true)
	if new:
		mark._was = Vector3.INF


# --- what the movements order

## What the movements of a fighter order: noises and the way of his blade.
func _read_orders(f: PortFight.Fighter) -> void:
	var file := PortPeople.file_of(f.id)
	var path := _data.path_join("battle/moves/%d_3_%d.json" % [file, f.moves])
	var out := {}
	_sets[f] = f.moves
	asks.forget(f)
	if FileAccess.file_exists(path):
		var all: Dictionary = PortKnown.json(path)
		for k: String in all:
			asks.take(f, int(k), all[k])
			var found := _orders_in(PackedInt64Array(all[k]))
			if found:
				out[int(k)] = found
	var a := f.actor as PortFighter
	for m: int in a.lent:                                # spells he has learned from others
		var words: Array = PortPlayed._orders_file(_data, a.lent[m][0]).get(str(a.lent[m][1]), [0, 0, 0])
		asks.take(f, m, words)
		var found := _orders_in(PackedInt64Array(words))
		if found:
			out[m] = found
	_orders[f] = out


## Loads the voices of the fight, once, in the order in which the fighters were named: four of Jack's side, and of all others two that are marked for it. Whoever has none shouts nothing in his movements
## (Fight_LoadEnemies). Who joins later is heard only if his own kind is there already.
func _take_voices() -> void:
	var taken := [0, 0]
	var seen := {}                                       # persons looked at
	for f in _fight.fighters:
		var other := int(f.side != 0)
		var voices := "a%d" % (10000 + f.id)
		if other and not f.bits >> HAS_VOICE & 1 or taken[other] >= VOICES[other] or seen.has(f.id):
			continue
		seen[f.id] = true
		if _sound.slots.find_key(voices) != null:        # there already, as Jack's always are
			taken[other] += 1
			continue
		if _sound._noises and _sound._noises["sets"].has(voices):
			var n := 100 + _slots.size()                     # places scripts do not use
			_sound.slots[n] = voices
			_slots.append(n)
			taken[other] += 1


## Of all that the scripts of movements can do: noises (75), and the way of a blade (20 makes it, 30 and 2d say where, 23 which, 32 how large, 2a that it stays behind).
static func _orders_in(w: PackedInt64Array) -> Array:
	var out := []
	var end: int = w[2] if w[2] > 0 and w[2] < w.size() else w.size()
	var i := 3
	var t := 0.0
	var swing := {}
	while i < end:
		var op := w[i] & 255
		if op >= 0xf0:
			var kind := w[i] >> 28 & 7
			if op == 0xf0 and kind == 7:
				break
			if op == 0xf0 and kind == 3:
				t = float((w[i] >> 8 & 0xfffff) - ((w[i] >> 8 & 0x80000) << 1))
			i += 1
			continue
		var many := w[i] >> 8 & 255
		if op == 0x75 and many > 2:
			out.append([t, w[i] >> 16 & 255, w.slice(i + 1, i + 1 + many)])
		elif op == 0x20 and many > 1:
			swing = {place = Vector3.ZERO, turn = Vector3.ZERO, number = 0, large = Vector3.ONE} if w[i + 1] & 0xffff == FIRST_FIGURE + int(SWING) else {}
			if swing:
				out.append([maxf(t, 0), swing])
		elif swing and op == 0x30 and many == 5:
			swing.place = _three(w, i + 3)
		elif swing and op == 0x2d and many == 7:
			swing.turn = _three(w, i + 3)
		elif swing and op == 0x23 and many > 2:
			swing.number = w[i + 3] & 0x3ffff
		elif swing and op == 0x32 and many == 10:
			swing.large = _three(w, i + 8)
		elif swing and op == 0x2a and many == 2:
			out.append([maxf(t, 0)])
		i += 1 + many
	return out


## Three numbers of a script as a vector: each word holds the bits of a float.
static func _three(w: PackedInt64Array, i: int) -> Vector3:
	var b := PackedByteArray()
	b.resize(12)
	for k in 3:
		b.encode_u32(k * 4, w[i + k] & 0xffffffff)
	return Vector3(b.decode_float(0), b.decode_float(4), b.decode_float(8))


## Plays what the movement of one fighter orders between the last round and this one. An order with a time below 0 is due when the movement begins, before he has glided into it.
## last: a hit breaks it off, and this is what it still does.
func _orders_of(f: PortFight.Fighter, last := false) -> void:
	var m := f.actor.moves
	if _broken.get(f, -1) == m.begun or last and not _orders.has(f):
		return
	if last:
		_broken[f] = m.begun
	var before: Array = _runs.get(f, [0, 0.0])
	var was: float = before[1] if before[0] == m.now and (before[1] <= m.time or m.wound()) else -INF
	_runs[f] = [m.now, m.time]
	if before[0] != m.now:                               # broken off, or over
		_let_go(f, true)
	for o: Array in _orders[f].get(m.now, []):
		if (m.time >= 0 or o[0] < 0) and o[0] <= m.time and (o[0] > was or was <= 0 and o[0] == 0 and before[0] != m.now):
			if o.size() == 3:
				_order(f, o[1], o[2])
			elif o.size() == 2:
				var s := _spark(SWING, o[1].number, f.actor.at, 0)
				if s:
					s.large = o[1].large
					_swings[s] = [f, o[1]]
			else:
				_let_go(f)


## The blade's way does not follow him any more. fades: the attack was broken off, and it grows clear within SWING_FADES rounds.
func _let_go(f: PortFight.Fighter, fades := false) -> void:
	for m: PortMark in _swings.keys():
		if _swings[m][0] == f:
			_swings.erase(m)
			if fades:
				m.clear = 0.999


## Puts the way of a blade where its fighter stands now, turned as he is.
func _carry(m: PortMark) -> void:
	var a: PortActor = _swings[m][0].actor
	var how: Dictionary = _swings[m][1]
	m.at = a.at + Vector3(how.place.x, how.place.y, 0).rotated(Vector3.UP, a.heading) + Vector3(sin(a.heading), 0, cos(a.heading)) * how.place.z
	m.heading = a.heading + how.turn.y
	m.lean = Vector3(how.turn.x, 0, how.turn.z)


## Command 75 for somebody in a fight (people.gd has it for everybody else).
func _order(f: PortFight.Fighter, bits: int, a: PackedInt64Array) -> void:
	var set_of := int(a[0]) >> 16 & 31
	var who := f.id | f.copy << 16
	var mark := PortNoiseOrders.mark_of(int(a[0]), who, PortNoiseOrders.BESIDE, f.actor.moves.now % PortMoves.SET)
	var loud := int(a[2]) & 0xffff
	if PortSound.KINDS.has(set_of):
		_sound.say(PortSound.KINDS[set_of], int(a[1]) * 10000 + f.id if set_of != 31 else int(a[1]) + _sound.group * 1000, loud, mark)
		return
	var place := Callable()
	var side := 64
	if bits >> 6 == 1:
		var node := -1
		if bits >> 1 & 3 == 1:
			var letters := PackedByteArray()
			for w in a.slice(3 + (bits & 1)):
				for k in 4:
					letters.append(w >> 8 * k & 255)
			node = f.actor.moves.numbered(letters.get_string_from_ascii())
		var actor := f.actor
		place = func() -> Vector3: return PortBlows._back(actor._is[node].origin) if node >= 0 and node < actor._is.size() else actor.at
	elif a.size() > 3:
		side = int(a[3]) & 0xffff
	var pitch := int(a[0]) & 0xffff
	_sound.noise(set_of, int(a[1]), loud, mark, place, side, pitch - 65536 if pitch > 32767 else pitch, int(a[2]) >> 16 & 0xffff, who)


## between the last two rounds
func show_between(u: float, camera: Camera3D) -> void:
	if _signs and not _behind_film:
		_signs.show_between(u, camera)
	for m: PortMark in [_mark, _order_mark]:
		if m and m.visible:
			m.show_between(u, camera.global_basis)
	for m in _sparks:
		if not _behind_film:
			m.show_between(u, camera.global_basis)
	for n in _numbers:
		if n.over._is:
			var p := n.over._was[0].origin.lerp(n.over._is[0].origin, u) + Vector3(0, ABOVE * 0.01, 0)
			n.thing.pieces_shown = not camera.is_position_behind(p)
			n.thing.place = flat.from_middle(PortFraming.seen_at(camera, p))
	var over_heads: Dictionary = heads.shown if heads else {}
	for f: PortFighter in over_heads:                            # as high over him as he is tall (Target_Top); not from behind the camera
		var p := f._was[0].origin.lerp(f._is[0].origin, u) + Vector3(0, _fight.signs.measure(f)[1] * 0.01, 0)
		over_heads[f].pieces_shown = not camera.is_position_behind(p) and not _behind_film and f.shown
		over_heads[f].place = flat.from_middle(PortFraming.seen_at(camera, p))
	if _numbers or over_heads:
		flat.queue_redraw()
