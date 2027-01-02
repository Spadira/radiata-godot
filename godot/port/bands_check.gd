extends SceneTree
## The bands six missiles draw behind them (command 37 of their own scripts and of those beside their movements): how many, from when, how solid, and whether the hit takes them away.
## godot --headless -s port/bands_check.gd      PORT_TRAILS=file tries another trails.json

const ALL := {4034: [1, 2, 0], 4069: [1, 1, 0], 4110: [1, 1, 0], 4256: [2, 1, 0], 4264: [2, 1, 0], 4270: [3, 0, 87]}      # figure -> bands that can be seen, script of its own, time in its movement at which they begin. 4270 has a fourth, whose part its movement does not name (1004)
const GLOW := [4034]                # those whose look has bit 40000000 (4182 and 4194 of the films have it too)
const TAKES_AWAY := 4069           # its script ends them with movement 3
const SEEN := 0.3                  # as solid as this at least
const LONG := 30                   # rounds behind the begin; the parts of 4270 come out slowly

var data := ProjectSettings.globalize_path("res://").path_join("../data")
var wrong := 0


## The tree has to stand first.
func _initialize() -> void:
	_run.call_deferred()


## Each of them, made by hand and left to fly.
func _run() -> void:
	var info: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(data.path_join("rooms/2bc/walk.json")))
	var fight := PortFight.new(data)
	root.add_child(PortGlow.new())
	root.add_child(fight)
	fight.end = PortFightEnd.new([[12, 0], [5, 0], [0, 0]])
	fight.begin(data, Mods.new("", false), PortGround.open(info), [{who = 71, copy = 0, words = [1 | PortFight.NO_SCRIPT << 16, 0, 1]}], [1], 1, {}, true, PortState.new())
	var by := fight.fighters[-1].actor as PortFighter
	for figure: int in ALL:
		_one(fight.missiles, figure, by)
	print("%d WRONG" % wrong)
	PortStock.clear()  # Standalone checks bypass main._exit_tree().
	quit(wrong)


## Says what came out and what should have.
func tell(what: String, got: Variant, should: Variant) -> void:
	var good: bool = str(got) == str(should)
	wrong += int(not good)
	print("%s  %s: %s%s" % ["right" if good else "WRONG", what, got, "" if good else ", should be %s" % [should]])


## Only its look is moved, nothing of its flight.
func _one(all: PortMissiles, figure: int, by: PortFighter) -> void:
	var should: Array = ALL[figure]
	var m := all._new(figure, should[1], by)
	all._begin(m)
	if not m.mark:
		return tell("%d has a body" % figure, false, true)
	if m.now < 1:
		all._play(m, 1)
	var early := 0
	for i in int(should[2]) - 1:
		m.mark.step()
		early = maxi(early, _drawn(m).size())
	for i in LONG:
		m.mark.step()
	var drawn := _drawn(m)
	tell("%d: bands before their time, bands to be seen" % figure, [early, drawn.filter(func(c: float) -> bool: return c >= SEEN).size()], [0, should[0]])
	tell("%d: bands that glow" % figure, m.mark._bands.filter(func(b: PortBand) -> bool: return b._paint.render_priority == PortBand.LAST and b.layers == PortGlow.LAYER).size(), should[0] if figure in GLOW else 0)
	if figure == TAKES_AWAY:
		all._play(m, 3)
		tell("%d: none behind the hit" % figure, m.mark._bands.size(), 0)
	m.mark.begin_new()
	tell("%d: none on the next one" % figure, m.mark._bands.size(), 0)


## How solid each band is of which something is drawn.
func _drawn(m: PortMissiles.Missile) -> Array:
	return m.mark._bands.filter(func(b: PortBand) -> bool: return b._shape.get_surface_count() > 0).map(func(b: PortBand) -> float: return b._clear)
