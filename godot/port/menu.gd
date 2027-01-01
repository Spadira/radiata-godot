class_name PortMenu
extends PortPage
## The menu while walking: the entries at the left, the party beside them, as in the original (PauseMenu_FillList, PauseMenu_EntryState).
## Which entries there are the story says, with two flags each. Saving and leaving the game are added; one can save wherever this menu opens.

const ENTRIES := [["Status", 0x1b7], ["Items", 0x1b9], ["Links", 0x1bb], ["Friends", 0x1bd], ["Settings", 0x1bf], ["Save", 0], ["Load", 0x1c1], ["Quit", 0]]  # name, and the first of its two flags; 0 = ours, always there
const GOES := 20.0                 # rounds in which the menu grows dark before such a page
const NOT_IN_FIGHTS := ["Friends", "Save", "Load"]  # shown there, but not to be opened
const HINTS := {Status = "Values and equipment", Items = "Things you carry", Links = "Formations of the party in a fight", Friends = "Everybody you have won over", Settings = "Picture, sound and controls", Save = "Save the game", Load = "Go on with a saved game", Quit = "Back to the title, or out of the game"}  # what stands below the plain page

static var _data: PortFightData  # people and things, read once
static var _names := {}  # number -> name
static var _names_of := ""         # the folder they are from
static var _levels := {}  # experience for each level

var field: PortField  # the game that rests below
var comes_back := false            # a page beside the entries has just closed: they and the cards come in again
var _entries: Array = []  # names in the lines
var _rows: Rows                    # these lines
var _cards: Rows                   # the party's cards: whose page "Status" opens. It has the cursor after "Status" was chosen (MenuPersonStrip_Pressed)
var _hint := Label.new()  # explains the entry


## Keep the painted menu and its selectable actions in the same order.
static func entries() -> Array:
	var options := Mods.content.menu
	if options.is_empty():
		return ENTRIES
	var order: Array = options.order if options.get("order") is Array else []
	var hidden: Array = options.hide if options.get("hide") is Array else []
	var out := []
	for name in order + ENTRIES.map(func(e: Array) -> String: return e[0]):
		for e: Array in ENTRIES:
			if name == e[0] and (name == "Quit" or not name in hidden) and not out.has(e):
				out.append(e)
	return out


## Over this game, above everything else.
static func open(of: PortField) -> PortMenu:
	var m := PortMenu.new()
	m.field = of
	m.layer = 20
	return m


## 0 = can be opened, 1 = not in the list, 2 = is there and cannot be opened.
static func how(e: Array, of: PortField) -> int:
	return of.state.flag(e[1], 1) if e[1] else int(of.fight != null and e[0] in NOT_IN_FIGHTS)


## In a fight the friends and the saved games are still seen, but the hand passes them by.
static func passed_by(e: Array, of: PortField) -> bool:
	return of.fight != null and e[0] in NOT_IN_FIGHTS


## People and things of this folder, kept.
static func things_of(data: String) -> PortFightData:
	if not _data or _data.folder != data.path_join("battle"):
		_data = PortFightData.new(data)
	return _data


## The numbers of somebody as pages show them: the disc's, over them what the saved game holds, what he wears, the smith's work and his ability.
## While he is in a fight also what commands and hits have added for a time, and the HP he has there (Effect_RecordOf, MenuStatusValues_Write).
static func values_of(state: PortState, data: String, who: int) -> PortFightValues:
	var v := PortFightValues.of(things_of(data), who, 0, state.worn_by(who))
	var own: Dictionary = state.records.get(who, {})
	if v.record:
		v.record.merge(own, true)
		v.forged = PortForge.adds(state, who)
		var there := PortFight.stands_for(state, who)
		if there:
			v.bonus = there.values.bonus.duplicate()
			v.bare = there.values.bare
			v.in_fight = true
		try_on(v, data, state.worn_by(who), state.clock)
		if there:
			v.record["hp"] = int(there.values.record["hp"])
	return v


## The values with these things, and with what they and the ability add.
static func try_on(v: PortFightValues, data: String, worn: Array, clock: int) -> void:
	PortBonus.into(v.record, data, worn, clock, v.in_fight)
	v.dress(worn)


## Experience to the next level, 0 at the highest one, -1 = not known (Status_ExpToNext).
static func to_next(v: PortFightValues, who: int) -> int:
	if not _levels:
		var path := v.data.folder.path_join("rewards.json")
		_levels = PortKnown.json(path) if FileAccess.file_exists(path) else {curves = []}
	var curve := int(v.record.get("curve", _levels.get("people", {}).get(str(who), {}).get("curve", 0)))
	var level := int(v.record["level"])
	if level >= PortRecords.MOST_LEVEL:
		return 0
	return int(_levels.curves[curve][level]) - int(v.record["experience"]) if curve < _levels.curves.size() and level < _levels.curves[curve].size() else -1


## Name of a person as the game writes it.
static func name_of(data: String, who: int) -> String:
	if not _names or _names_of != data:
		_names_of = data
		var path := data.path_join("names.json")
		_names = Mods.content.read(path) if FileAccess.file_exists(path) else {none = ""}
	return _names.get(str(PortPeople.file_of(who)), "Somebody")


## Somebody goes by another name from now on.
static func call_as(data: String, who: int, name: String) -> void:
	name_of(data, who)                                   # the list has to be there first
	_names[str(PortPeople.file_of(who))] = name


## By the flag or bed that is the place to sleep just now (variable 73), where the original lets one save: the script of the floor there is running, and it leads to the page for saving.
static func at_bed(of: PortField) -> bool:
	return of.people.scripts.runs.any(func(r: PortScripts.Run) -> bool:
		if r.kind != 3 or not r.pc or r.who != 1:
			return false
		var at := r.words.find(PortPeople.SLEEP_SCENE)
		return at > 0 and r.words[at - 1] & 255 == 6 and r.words.size() > at + 2 and r.words[at + 1] & 255 == 4 and r.words[at + 2] & 0xffff == PortPeople.SLEEP_SCRIPT)


## Who is in the party, the leader first if he is not in the list.
static func party_of(state: PortState) -> Array:
	var all: Array = state.party.map(func(p: Array) -> int: return p[0])
	return all if state.leads in all else [state.leads] + all


## Those of the party the pages show: the first four. A guest who joins a full party is not among them (PauseMenu_Begin).
static func seen_of(state: PortState) -> Array:
	return party_of(state).slice(0, 4)


## Fills the list with what this moment allows, and the cards of the party. PauseMenu_FillList.
func _ready() -> void:
	var rows := []
	for e: Array in entries():
		var may := how(e, field)
		if may % 2 == 0 and not passed_by(e, field):     # 1 and 3: not in the list
			_entries.append(e[0])
			rows.append([e[0], "", may == 0])
	_rows = Rows.new(rows.size(), 220, 24)
	_rows.has_pages = false
	_rows.fill(rows)
	list = _rows
	_cards = Rows.new(4, 220, 24)
	_cards.has_pages = false
	_cards.fill(seen_of(field.state).map(func(who: int) -> Array: return [name_of(field.data, who), "", true]))
	_cards.hide()
	add_child(_cards)
	var money := field.people.value(field.state.leads, 0x06)
	var clock := words("Day %d   %s\n%d dagols" % [field.state.clock / PortState.DAY + PortSavePage.DAY_BEFORE, field.state.hour_text(), money], 18)
	var cards := []
	for who: int in seen_of(field.state):
		cards.append(card(who))
	_hint.add_theme_font_size_override("font_size", 16)
	_hint.add_theme_color_override("font_color", GREY)
	var both := HBoxContainer.new()
	both.add_theme_constant_override("separation", 20)
	both.add_child(column([box(_rows), box(clock)]))
	both.add_child(column(cards))
	ground(column([both, _hint], 14))
	_moved()


## One of the party: name, level, health.
func card(who: int) -> Control:
	var v := values_of(field.state, field.data, who)
	if not v.record:
		return Control.new()
	var bar := ProgressBar.new()
	bar.custom_minimum_size = Vector2(420, 8)
	bar.show_percentage = false
	bar.max_value = maxi(v.most_hp(), 1)
	bar.value = int(v.record["hp"])
	var top := HBoxContainer.new()
	var called := words(name_of(field.data, who), 24, GOLD if who == field.state.leads else Color.WHITE)
	called.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(called)
	top.add_child(words("LV %d     HP %d / %d" % [int(v.record["level"]), int(v.record["hp"]), v.most_hp()], 20))
	return box(column([top, bar], 6))


## The hint follows the cursor.
func _moved() -> void:
	var e: String = _entries[_rows.at]
	_hint.text = HINTS.get(e, "")


## It grows dark before it is gone (PauseMenu_StartClose 00410a40).
func close(answer: Variant) -> void:
	if _is_dark:
		super(answer)
	else:
		_grow_dark_first(answer, COMES)


## Circle leads from the cards back to the entries, and from there out.
func _left() -> void:
	if list == _cards:
		list = _rows
		list.draw_up()
	else:
		close(null)


## Where only the cursor goes on beside the entries it sounds like another line, where the picture goes dark like a choice (PauseMenu_Update).
func _noise_of_yes() -> int:
	return MOVE if list == _rows and _entries[_rows.at] in ["Status", "Items", "Links"] else CHOOSE


## Opens the page of the entry; "Status" gives the cursor to the cards first, and a card opens the page of this person. Loading puts another game in the place of this one, leaving asks first.
func _chosen(n: int) -> void:
	if list == _cards:
		var page := PortStatusPage.open(field, n)
		over(page, func(_a: Variant) -> void:
			_cards.at = mini(page.which, _cards.texts.size() - 1)                     # whom L1 and R1 have led to
			_again())
		return
	match _entries[n]:
		"Status":
			list = _cards
			list.draw_up()
		"Items": over(PortItemsPage.open(field), func(_a: Variant) -> void: _again())
		"Links": over(PortLinksPage.open(field))
		"Friends": _aside(PortFriendsPage.open(field), PortFriendsPage.DARK)
		"Settings": _aside(PortSettings.new(), COMES)
		"Save": _aside(PortSavePage.to_save(field), 0)
		"Load": _aside(PortSavePage.to_load(field.data, field), 0, func(answer: Variant) -> void:
			if answer is Dictionary and not PortSave.go_on(field.get_parent(), answer, field.data, field.mods, field):
				over(PortQuestion.ask(PortSave.not_loaded(answer, field.data), ["OK"])))
		"Quit": over(PortQuestion.ask("Unsaved progress will be lost.", ["Back to the title", "Quit the game", "Cancel"], 2), func(answer: int) -> void:
			if answer == 0:
				PortTitle.open(field.get_parent(), field.data, field.mods)
				field.queue_free()
			elif answer == 1:
				get_tree().quit())


## Friends, settings and saved games have the picture for themselves: the menu grows dark, the page comes out of the dark, and the menu again when it is closed, built anew. comes: rounds of the page, 0 = it does that by itself (PauseMenu_RunFriends, _RunSettings, _RunLoad).
func _aside(page: PortPage, comes: float, then := Callable()) -> void:
	PortVeil.dark(self, GOES, func() -> void:
		over(page, func(answer: Variant) -> void:
			if then.is_valid():
				then.call(answer)
			if PortVeil.wanted():
				dress()
			PortVeil.bright(self, COMES))
		if comes:
			PortVeil.bright(page, comes))


## Made anew, because values may have changed below.
func _again() -> void:
	var at := _rows.at
	var card_at := _cards.at if list == _cards else -1
	for c in get_children():
		if not c is PortPage:
			c.queue_free()
	_entries = []
	_hint = Label.new()
	_ready()
	_rows.at = at
	_rows.draw_up()
	if card_at >= 0:
		_cards.at = card_at
		list = _cards
	_moved()
	comes_back = true
	dress()
	comes_back = false


## The page as the game draws it.
func _picture() -> PortLook:
	return PortLookMenu.new()
