class_name PortTell
extends PanelContainer
## A few words for the player where the window of the original is not there yet: who is a friend now, what was obtained. They go away by themselves. L1 held shows the original's clock (PortClock, FieldClock_MayShow).

const STAYS := 4.0  # seconds

var _words := PortPage.words("", 22)  # what is told
var _left := 0.0  # seconds it stays
var _dial: PortClock  # the original's clock, null = not there
var _asked := false  # it has been looked for


## A sheet as the pages have it, hidden.
func _init() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	var like: PanelContainer = PortPage.box(_words)
	add_theme_stylebox_override("panel", like.get_theme_stylebox("panel"))
	like.remove_child(_words)
	add_child(_words)
	like.free()
	visible = false


## A line of the windows' own texts (tools/export_screens.py); plain = without them.
static func word(data: String, n: int, plain: String) -> String:
	var all: Variant = PortKnown.json(data.path_join("scripts/windows.json"))
	return str(all[n]) if all is Array and n < all.size() and all[n] else plain


## Tells this for a few seconds.
func say(what: String) -> void:
	_words.text = what
	_left = STAYS


## Every picture: the clock while L1 is held and the player may lead Jack (not in fights, pages, scenes and talks: FieldClock_MustGo), else what is told. Without the dial the hour is written.
func show_in(people: PortPeople, fights: bool) -> void:
	_left -= get_process_delta_time()
	var clock := not fights and people.state.flags[0] == 0 and people.state.flags[0x63] == 0 and not people.holds_leader() and PortPad.down("L1")
	if clock and not _asked:
		_asked = true
		_dial = PortClock.over(get_parent(), people.data, people.mods, people.sound)
	if _dial:
		_dial.show_it(clock, people.state.clock)
		clock = false
	clock = clock and _left <= 0
	if clock:
		_words.text = "Day %d   %s" % [people.state.clock / PortState.DAY + PortSavePage.DAY_BEFORE, people.state.hour_text()]
	visible = clock or _left > 0
	if visible:
		var room := get_viewport_rect().size
		reset_size()
		position = Vector2((room.x - size.x) / 2, room.y * 0.12)
