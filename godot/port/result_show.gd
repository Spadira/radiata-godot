class_name PortResultShow
extends CanvasLayer
## What is seen after a fight: the winners, a camera that comes round them, and the page with what was won and who rose.
## Order, texts and times are those of the scene script and the result page of the game. The page is drawn by result_page.gd; without its pictures plain boxes stand in.

const MUSIC := 0x34  # number of the piece
const POSES := 3                   # place of the movements for it, and their numbers there
const CHEERS := POSES * PortMoves.SET + 5  # movement of the winners
const MOURNS := POSES * PortMoves.SET + 7  # of those who have lost; only seen after a practice fight
const FIRST := 120                 # rounds before a button counts: the 15 in which the last picture of the fight goes, and 105 more (script 1 of the scenes beside a fight, words 445 to 449)
const COMES := 30                  # rounds from that button until the page comes; what is behind it gets soft meanwhile (words 470 to 494)
const PAGE := 30                   # and before the page begins to count (ResultPage_StepWait)
const STAYS := 120.0               # rounds the card of a new level counts; after the half of it the new numbers stand there (LevelNotice_Open)
const AGAIN := 60.0                # when another level comes later, or cross skips the counting, that second begins again (LevelNotice_SetValues)
const NEWS := 0x12                 # noise of a notice, and of a card that changes to the new numbers (WindowSound_Slot5)
const COUNTS := 0x10               # noise of each round in which experience is counted (WindowSound_Slot21)
const CLOSES := 30  # rounds until the page is gone
const NOTE_STAYS := 30             # rounds a notice stands before a button takes it away (ResultNotice_Update, AbilityNotice_Update)
const LOST_WAITS := 2              # rounds from the end of a fight that brings no pages until it gets dark, or white (FightEnd_CountUp, script 1 of the scenes beside a fight, words 464 to 526)
const LOST_FLIES := 300            # rounds it waits at most for who still falls: one who is stiff in the air would never come down, and it would never get dark. Our own limit, a fall takes about 60
const LOST_CLOSES := 30            # and in which it does; black comes from the upper left and takes longer by what the last corner waits
const LOST_FROM := 8               # number of that way in PortFade
const CROSSES := 15.0              # rounds in which the last picture of the fight gives way to the winners
const BLURS := 30.0                # rounds in which what is behind the page gets soft
const CLEAR_AT := [2000.0, 100.0]  # cm from the camera where it is clear, before and after
const SEEN := 5                    # things at once
const RISEN := Color(1, 0.85, 0.45)  # colour of a number that rose, on the plain page
const CAPTIONS := {hp_most = 14, atk = 15, eva = 16, def = 17, luk = 18}  # value -> line of the page's words

enum {CHEER, SOFTENS, OPEN, COUNT, NOTES, ROOM, CLOSE, LOSE}      # SOFTENS: the page is ordered, but not there yet; ROOM: things without room are exchanged on a page of its own (exchange_page.gd)

var stage := CHEER  # one of the list above
var won := {}  # what the page tells
var word: PortBigWord              # the word before the camera after a practice fight, null = none
var wants_room := false  # the field has to open that page now, and calls has_room() when it is closed
var rolls := 0  # the wheel of the mouse: -1 = up, 1 = down, in the list of things
var lens := PortShot.new()         # makes what is behind the page soft; on = it does
var _old: TextureRect             # the last picture of the fight, null = there is none (no window, or nothing crosses)
var _sound: PortSound  # makes the noises
var _poses := {}                   # who has won or lost a lesson -> PortPose: what the script beside his pose orders
var _fight: PortFight  # gives the winners and lends its camera
var _folder := ""  # data
var _words: Array = []  # the page's own
var _rounds := 0  # since the beginning
var _opened := 0                   # when the page was ordered
var _began := 0                    # when this stage did
var _path := PortShot.Bow.new()  # way of the camera round the winner
var _winner: PortActor  # who made the last defeat
var _state: PortState               # for what a companion can carry; null = that is not told
var _given := 0                    # experience that has gone into the bars
var _from := 0                     # first thing seen
var _scrolled := false  # the player has moved the list
var _note_rests := 0               # rounds the notice still has to stand, below 0 = over
var _notes: Array[Dictionary] = []      # what is said, and the numbers the drawn page needs for it
var _rows: Array[Dictionary] = []  # people, see _row()
var _drawn: PortResultPage  # the page as the game draws it, null = the plain one
var _page := Control.new()  # holds the plain boxes
var _sums := Label.new()  # experience and dagols
var _list := Label.new()  # things
var _note := Label.new()  # one thing learned
var _note_box := PanelContainer.new()  # round it
var _dark := ColorRect.new()  # over everything at the end
var _fallen := 0                   # rounds waited for him so far
var _lost_dark := PortFade.new()   # the same after a defeat, from the corner


## summary: of PortRewards.hand_out(); {} = the fight was not won. practice: one of the book of lessons. There the camera goes round Jack after a defeat too, a word says how it was, and no
## music of victory is played (scene 2, words 308 to 519).
func _init(fight: PortFight, folder: String, summary: Dictionary, sound: PortSound, mods: Mods = null, fled := false, state: PortState = null, practice := false) -> void:
	_state = state
	layer = 6
	_fight = fight
	_folder = folder
	_sound = sound
	won = summary
	if won:                                              # the list shows the same thing once (WonItems_Fill)
		var sums := {}
		for x: Array in won.things:
			sums[x[0]] = sums.get(x[0], 0) + x[1]
		won.things = sums.keys().map(func(n: int) -> Array: return [n, sums[n]])
	var data := PortRecords.more(folder)
	_words = data.get("words", [])
	_dark.color = Color(0, 0, 0, 0)
	_dark.set_anchors_preset(Control.PRESET_FULL_RECT)
	_dark.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_winner = _last_blow()
	for f in fight.fighters:
		var stands := f.side == 0 and not f.joined and (not (f.actor as PortFighter).defeated or f == fight.led) and not fight.end.fled.has(f)      # the player's own fighter stays and cheers even without HP (Fight_AfterScene)
		if (won or practice) and not stands:
			f.actor.shown = false
		elif stands and (won or practice):                             # who has lost, or fled, stands as he is while it gets dark, or white
			if f == fight.led and not f.actor.shown:     # the leader of the party has fallen and faded while the player led a companion
				f.actor.brighten(1, 0)               # he had grown black with it
				f.actor.fade_to(1, 0)
				f.actor.shown = true
			f.actor.moves.add(folder, POSES, "%d_4_%d" % [PortPeople.file_of(f.id), maxi(f.moves, 1)])
			f.actor.order = 0
			f.actor.usual(1)
			f.actor.play(CHEERS if won else MOURNS, 10, 0, 0)
			_poses[f.actor] = PortPose.open(folder, "%d_4_%d" % [PortPeople.file_of(f.id), maxi(f.moves, 1)], (CHEERS if won else MOURNS) % PortMoves.SET)
			fight.put_back(f)                            # behind the last picture of the fight, which still covers it (Fight_AfterScene)
	if fled:                                             # white at the end, also behind the pages of a fight that was won because they fled
		_dark.color = Color8(0xe0, 0xe0, 0xe0, 0)
	if not won and not practice:
		stage = LOSE
		sound.clear(1, 120)
		_lost_dark.set_anchors_preset(Control.PRESET_FULL_RECT)
		_lost_dark.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_lost_dark.color = Color(_dark.color, 1)
		_lost_dark.modulate.a = 0
		add_child(_lost_dark)
		return
	if practice:
		word = PortPractice.word(folder, mods, not won.is_empty())
		if word:
			fight.add_child(word)
	else:
		sound.music(1, MUSIC, 25000, 30, 0)
	var dice := PortHarm.dice(100)
	var path: Array = data["cameras"][0 if dice < 40 else 1 if dice < 70 else 2]
	for k: Array in path:
		_path.times.append(k[3])
		_path.keys.append(Vector3(k[0], k[1], k[2]))
	_path.smooth(false, false, false)
	_drawn = PortResultPage.open(folder, mods, won, _words, fight.data) if won else null
	if _drawn:
		for one: Dictionary in won.people:
			_rows.append(_row(one))
		add_child(_drawn)
		add_child(_page)                                 # the plain boxes stay empty
		for c: Control in [_sums, _list, _note, _note_box]:
			_page.add_child(c)
		_page.visible = false
	elif won:
		_build()
	add_child(_dark)
	_look()
	if DisplayServer.get_name() != "headless":
		_keep_picture()


## What never came onto the screen, as the plain boxes after a lost fight: nobody else gives it back.
func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		for c: Variant in [_page, _sums, _list, _note, _note_box, _dark, _lost_dark]:
			if is_instance_valid(c) and not (c as Node).get_parent():
				(c as Node).free()


## The picture on the screen lies over the new one and gets weaker.
func _keep_picture() -> void:
	_old = TextureRect.new()
	_old.texture = PortKeptPicture.of(_fight.get_viewport(), _old)
	_old.set_anchors_preset(Control.PRESET_FULL_RECT)
	_old.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_old.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_old)


## What the page keeps about one of the people (rows of ResultPeople, values of LevelNotice).
func _row(one: Dictionary) -> Dictionary:
	return {
		one = one,
		reached = 0,      # how many of his new levels were counted out so far
		card = false,     # the card with the values is there
		new = false,      # it shows the new ones
		stays = -1.0,     # rounds it still counts, below 0 = over: then it goes
		healed = false,   # he has all his HP again: from the moment the card shows the new numbers (LevelNotice_Heal)
		was = {},         # the values from before
		shows = {},       # the values on it
		drawn = 0,        # grows whenever it has to be written
		more_cp = false,  # between them the CP of a companion rise
	}


## Who made the last defeat; if he is down himself, or nobody made one, the one who is led, whatever his HP (Fight_AfterScene).
func _last_blow() -> PortActor:
	var last: PortActor = null
	var at := -1.0
	for f in _fight.fighters:
		var a := f.actor as PortFighter
		var by := a.beaten_by
		if f.side and a.defeated and by and by.side == 0 and a.beaten_at > at:
			at = a.beaten_at
			last = by
	return last if last and not (last as PortFighter).defeated else _fight.led.actor


## The camera of this round: on its path round the winner, turned the way he looks.
func _look() -> void:
	_fight.camera.let_go()
	_fight.target = _winner.at + Vector3(0, -100, 0)
	var p: Vector3 = _path.at(_rounds)
	var way := _winner.heading
	_fight.eye = _fight.target + Vector3(p.z * sin(way) + p.x * cos(way), p.y, p.z * cos(way) - p.x * sin(way))


## One round. pressed, all = a button to go on, scroll = -1, 0 or 1: up or down in the list of things. true = back to the room.
func step(pressed: bool, all := false, scroll := 0.0) -> bool:
	_rounds += 1
	if _old and _old.visible:
		_old.modulate.a -= 1 / CROSSES
		_old.visible = _old.modulate.a > 0
	if lens.on:
		var way := minf((_rounds - _opened) / BLURS, 1)
		lens.numbers[PortShot.FOCUS] = lerpf(CLEAR_AT[0], CLEAR_AT[1], way * way)
	for f in _fight.fighters:
		if stage == LOSE:
			if f.actor.shown:
				_fight.lives_on(f)
		elif f.actor.shown:
			f.actor.live()
			if _poses.has(f.actor):
				_poses[f.actor].step(f.actor)
			f.actor.note()
	if stage == LOSE:
		if _fallen < LOST_FLIES and _fight.thrown_by_blast():                     # behind the film of the attack the original first reads pictures, texts and movements from the disc, and he falls meanwhile
			_rounds = 0
			_fallen += 1
		var way := LOST_FROM if _dark.color.r == 0 else 0      # white comes everywhere at once
		var share := clampf((_rounds - LOST_WAITS) / (LOST_CLOSES * (1 + PortFade.longest(way))), 0, 1)
		_lost_dark.cover(share, way)
		return share >= 1
	if word:
		word.step()
		if word.over:
			word.queue_free()
			word = null
	if stage != CLOSE:
		_look()
	if not won:                                          # a lesson is lost: no page
		if stage == CHEER and _rounds >= FIRST and (pressed or _rounds >= _path.times[-1]):
			_next(CLOSE)
		if stage == CLOSE:
			_dark.color.a = clampf(_since() / float(CLOSES), 0, 1)
		return stage == CLOSE and _since() >= CLOSES
	match stage:
		CHEER:
			if _rounds >= FIRST and (pressed or _rounds >= _path.times[-1]):
				_next(SOFTENS)
				_opened = _rounds
				lens.on = true
				lens.numbers[PortShot.LENS] = 1.0
				if _drawn:
					_drawn.soften()
		SOFTENS:
			if _since() >= COMES:
				_next(OPEN)
				if _drawn:
					var models := {}
					for f in _fight.fighters:
						models[f.id] = f.model
					_drawn.begin(models)
				else:
					_page.visible = true
		OPEN:
			if _since() >= PAGE:
				_next(COUNT)
		COUNT:
			_count(pressed or all)
		NOTES:
			if (pressed or all) and _note_rests < 0:
				_go_on(_notes.pop_front())
			elif _note_rests >= 0 and not (_drawn and _drawn.note_moves()):
				_note_rests -= 1
		CLOSE:
			_dark.color.a = clampf(_since() / float(CLOSES), 0, 1)
			if _since() >= CLOSES:
				return true
	var by := rolls if rolls else 0 if _scrolled else int(signf(scroll))
	if by and stage > SOFTENS and stage < ROOM and not (_drawn and _drawn.rolling()):
		_from = clampi(_from + by, 0, maxi(won.things.size() - SEEN, 0))
	rolls = 0
	_scrolled = scroll != 0
	_fill()
	return false


## One of the noises that are always there.
func _noise(n: int) -> void:
	_sound.noise(0, n, PortPage.LOUD, 0)


## The experience goes from the sum to the people, a thousandth each round, or all of it with a press.
## Then the page stands until the cards of new levels are over, and for one more press (ResultPage_StepCount).
func _count(pressed: bool) -> void:
	var all := int(won.experience)
	if _given < all:
		_given = all if pressed else mini(_given + maxi(all / 1000, 1), all)
		_noise(PortPage.CHOOSE if pressed else COUNTS)
		for r: Dictionary in _rows:
			_rise(r, pressed)
		return
	if not pressed or _rows.any(func(r: Dictionary) -> bool: return r.stays >= 0):
		return
	_notes = _tell()
	if _notes:
		_next(NOTES)
		_show_note()
	else:
		_end()


## The next notice, or the end. told: the one that was up; after "Inventory is full" comes the page on which things are exchanged.
func _go_on(told: Dictionary) -> void:
	if told.has("full"):
		_next(ROOM)
		wants_room = true
		if _drawn:
			_drawn.leave()
		_note_box.visible = false
	elif _notes:
		_show_note()
	else:
		_end()


## Is the drawn page up, with the sheet that puts the picture behind it out of focus?
func has_page() -> bool:
	return _drawn != null and _drawn.up()


## The page for exchanging things is closed.
func has_room() -> void:
	_end()


## Everything goes, and it gets dark (ResultPage_StepEnd).
func _end() -> void:
	_noise(PortPage.CHOOSE)
	_note_box.visible = false
	if _drawn and stage != ROOM:
		_drawn.leave()
	_next(CLOSE)


## The next stage begins now.
func _next(what: int) -> void:
	stage = what
	_began = _rounds


## Rounds since this stage began.
func _since() -> int:
	return _rounds - _began


## Line n of the page's words.
func _word(n: int) -> String:
	return str(_words[n]) if n < _words.size() else ""


## What there is to say when the counting is over, one after the other: abilities that rose, all at once; a link; abilities learned from companions; attacks; mastered weapons;
## and that there was no room, if some would help (ResultPage_StepAbilities, _StepLink, _StepLearned, _StepWeapons, _StepMastered, _StepItems).
func _tell() -> Array[Dictionary]:
	var data := PortRecords.more(_folder)
	var out: Array[Dictionary] = []
	var risen: Array = won.abilities.filter(func(x: Array) -> bool: return x[2] > 1)
	if risen:
		out.append({text = "\n".join(risen.map(func(x: Array) -> String: return "%s: %s, LV %d" % [_name(x[0]), data["abilities"][x[1] - 1], x[2]])),
				abilities = risen.map(func(x: Array) -> Dictionary: return {who = x[0], ability = data["abilities"][x[1] - 1], level = x[2]})})
	if won.link:
		out.append(_learned(data["links"][won.link - 1], "link"))
	for k: int in won.learned:
		out.append(_learned(data["abilities"][k - 1], "ability"))
	var attacks: Dictionary = PortRecords._read(_folder, "attack_names.json").get("1", {})
	for x: Array in won.attacks:
		var names: Array = attacks.get("0_%d" % x[0], [])
		if x[1] * 2 < names.size():
			out.append(_learned(names[x[1] * 2], "attack", x[0]))
	for kind: int in won.mastered:
		var names: Array = attacks.get("0_%d" % kind, [])
		if names.size() > 20:
			out.append(_learned(names[20], "mastered", kind))
	if _state and won.left.any(func(x: Array) -> bool: return PortExchangePage.helps(_state, _folder, x[0])):
		out.append({text = _word(10), full = true})
	return out


## Does the CP of a companion rise between these two values?
func _more_cp(who: int, was: Dictionary, now: Dictionary) -> bool:
	return _state and PortExtras.pages and PortCompanion.is_one(_state, who) and PortCompanion.limit(_state, _folder, who, int(now["level"])) > PortCompanion.limit(_state, _folder, who, int(was["level"]))


## One note: text for the plain page; what, how and kind for the drawn one.
func _learned(what: String, how: String, kind := 0) -> Dictionary:
	return {text = "%s: %s" % [_word(5), what], what = what, how = how, kind = kind}


## Name of one of the people on the page.
func _name(who: int) -> String:
	for one: Dictionary in won.people:
		if one.who == who:
			return one.name
	return ""


## Shows the first note that is left. That there is no room sounds like something refused (ResultPage_StepItems).
func _show_note() -> void:
	_note_rests = -1 if _notes[0].has("full") else NOTE_STAYS
	_noise(PortPage.REFUSE if _notes[0].has("full") else NEWS)
	if _drawn:
		_drawn.note(_notes[0])
		return
	_note.text = _notes[0].text
	_note_box.visible = _notes[0].text != ""


## A plain dark box; l, t, r, b: edges as shares of the picture.
func _panel(l: float, t: float, r: float, b: float, inside: Control) -> PanelContainer:
	var box := PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.05, 0.05, 0.09, 0.82)
	style.set_corner_radius_all(10)
	style.set_content_margin_all(14)
	box.add_theme_stylebox_override("panel", style)
	box.anchor_left = l
	box.anchor_top = t
	box.anchor_right = r
	box.anchor_bottom = b
	box.add_child(inside)
	_page.add_child(box)
	return box


## Puts the plain page together, hidden: sums, things, a line for each person, notes.
func _build() -> void:
	_page.set_anchors_preset(Control.PRESET_FULL_RECT)
	_page.visible = false
	add_child(_page)
	_sums.add_theme_font_size_override("font_size", 24)
	_list.add_theme_font_size_override("font_size", 20)
	_note.add_theme_font_size_override("font_size", 24)
	_note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_panel(0.04, 0.06, 0.34, 0.2, _sums)
	_list.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	_panel(0.04, 0.23, 0.34, 0.6, _list)
	_note_box.free()
	_note_box = _panel(0.25, 0.86, 0.75, 0.94, _note)
	_note_box.visible = false
	var n := 0
	for one: Dictionary in won.people:
		var label := Label.new()
		label.add_theme_font_size_override("font_size", 20)
		var bar := ProgressBar.new()
		bar.show_percentage = false
		bar.custom_minimum_size.y = 8
		var box := VBoxContainer.new()
		box.add_child(label)
		box.add_child(bar)
		_panel(0.5, 0.06 + 0.155 * n, 0.96, 0.2 + 0.155 * n, box)
		var row := _row(one)
		row.merge({label = label, bar = bar})
		_rows.append(row)
		n += 1


## Writes how far the counting is, on the plain or the drawn page.
func _fill() -> void:
	if not _drawn:
		_fill_boxes()
	for r: Dictionary in _rows:
		_grow(r)
	if _drawn:
		_drawn.step(_given, _from, _rows, stage >= ROOM)


## Sums and things of the plain page.
func _fill_boxes() -> void:
	_sums.text = "%s  %7d\n%s  %8d" % [_word(19), int(won.experience) - _given, _word(20), won.dagols]
	var lines := [_word(6)]
	for x: Array in won.things.slice(_from, _from + SEEN):
		lines.append("%s x%d" % [_fight.data.thing(x[0]).get("name", "?"), x[1]])
	_list.text = "\n".join(lines)


## What somebody has now, with what was counted out so far.
func _has(one: Dictionary) -> int:
	return mini(int(one.before["experience"]) + (_given if one.stands or one.leads else 0), PortRecords.MOST_EXPERIENCE)


## New levels of somebody (ResultPeople_LevelUp). The card comes with the values from before. When it is there and shows new ones already, they become the old ones and its
## last second begins again; at_once: it goes to that second and is not written anew (LevelNotice_SetValues, after LevelNotice_Open also for a card that has just come).
func _rise(r: Dictionary, at_once: bool) -> void:
	var one: Dictionary = r.one
	var from: Dictionary = one.steps[r.reached - 1] if r.reached else one.before
	var before: int = r.reached
	while r.reached < one.steps.size() and PortRecords.needs(_folder, int(one.before["curve"]), one.steps[r.reached].level) <= _has(one):
		r.reached += 1
	if r.reached == before:
		return
	if not r.card:
		r.card = true
		r.new = false
		r.stays = AGAIN if at_once else STAYS
		r.was = _on_card(one, from)
		r.shows = r.was
		r.drawn += 1
	elif at_once:
		r.stays = AGAIN
	elif r.new:
		_shows_new(r)
		r.was = r.shows
		r.stays = AGAIN


## The numbers of a level as the card shows them: those from before with what his ability and what he wears add, none below 0 (Level_GiveExperience),
## and on top what the levels brought (ResultPeople_LevelUp). Who is blind begins at 0 with evasion and luck.
static func _on_card(one: Dictionary, own: Dictionary) -> Dictionary:
	var out := {level = own["level"]}
	for k: String in ["hp_most", "atk", "def", "eva", "luk"]:
		var most := int(one.before.get("hp_limit", 9999)) if k == "hp_most" else 999
		var old := int(one.before[k])
		out[k] = mini(clampi(old + int(one.before.get(k.get_slice("_", 0) + "_bonus", 0)), 0, most) + int(own[k]) - old, most)
	return out


## The card gets the numbers of the level he has now.
func _shows_new(r: Dictionary) -> void:
	r.new = true
	r.shows = _on_card(r.one, r.one.steps[r.reached - 1])
	r.healed = true
	r.more_cp = _more_cp(r.one.who, r.was, r.shows)
	r.drawn += 1


## The card counts and goes when it has (LevelNotice_Update, ResultPeople_Update), and his line is written.
func _grow(r: Dictionary) -> void:
	var one: Dictionary = r.one
	var has := _has(one)
	var before: Dictionary = one.steps[r.reached - 1] if r.reached else one.before
	if r.stays >= 0:
		r.stays -= 1
		if r.stays < AGAIN and not r.new and not (_drawn and _drawn.comes(_rows.find(r))):
			_shows_new(r)
			_noise(NEWS)
		if r.stays < 0:
			r.card = false
			r.healed = true
	var level := int(before["level"])
	var next := PortRecords.needs(_folder, int(one.before["curve"]), level + 1)
	var this := PortRecords.needs(_folder, int(one.before["curve"]), level)
	r.level = level
	r.next = next - has if level < PortRecords.MOST_LEVEL else 0      # 0 at the highest level (ResultPeople_FillRow)
	r.ill = int(one.before.get("ailment", 0)) if one.stands and not r.healed else 0
	r.most = mini(int(before["hp_most"]) + int(one.before.get("hp_bonus", 0)), int(one.before.get("hp_limit", 9999)))
	r.hp = r.most if r.healed and (one.stands or one.leads) else int(one.before["hp"])
	if _drawn:
		return
	var text := "%s%s   LV %d   %s" % ["> " if one.marked else "", one.name, level, "NEXT %d" % r.next]
	if not one.stands:
		text += "   (0 HP)"
	if r.card:
		text += "\n" + "  ".join(CAPTIONS.keys().map(func(k: String) -> String: return "%s %d" % [_word(CAPTIONS[k]), r.shows[k]])) + ("  CP UP" if r.more_cp and r.new else "")
	r.label.text = text
	r.label.modulate = RISEN if r.card else Color.WHITE
	r.bar.max_value = maxi(next - this, 1)
	r.bar.value = has - this
