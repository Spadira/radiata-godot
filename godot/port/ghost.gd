class_name PortGhost
extends Node
## The look of a dream: only a share of each new picture counts, the rest is what stood there before (command 68, first bit). The picture that is on the screen when it begins goes the same way,
## so the shot before melts into the new one (Screen_WriteCopy). Pages lie over it, sharp. While one is there nothing is mixed: the picture below stands, as in a pause of the original, and none of the
## page gets into it.

const LAYER := 18                  # over all that belongs to the game, under the picture that grows into a fight (fight_zoom.gd: 19) and the first page (field.gd _show_page: 20)
const TIME := 1 / 60.0             # the original mixes once in this time. More often, with less each time, faint rests would never go: a point has only 256 steps

var share := 0.0                   # of the new picture; 0 or 1 = nothing of it
var _copy: SubViewport  # holds the last picture
var _seen := TextureRect.new()  # draws it
var _over := CanvasLayer.new()     # above everything but pages
var _stands := false               # a page lay over the last picture
var _since := 0.0                  # time since the copy was made, s


## Own both nodes even when an off-tree scene is discarded before _ready.
func _init() -> void:
	_over.layer = LAYER
	_over.visible = false
	add_child(_over)
	_seen.set_anchors_preset(Control.PRESET_FULL_RECT)
	_seen.stretch_mode = TextureRect.STRETCH_SCALE
	_seen.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_seen.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_over.add_child(_seen)


## much: share of the new picture in one round of 1/60 s; 0 or 1 = the look ends.
func set_to(much: float) -> void:
	share = much if much > 0 and much < 1 else 0.0
	if DisplayServer.get_name() == "headless":
		return
	if share <= 0:
		_over.visible = false
		if _copy:
			_copy.queue_free()
			_copy = null
		return
	if not _copy:                                        # drawn before the picture itself, so it holds the last one
		_copy = SubViewport.new()
		_copy.disable_3d = true
		_copy.render_target_update_mode = SubViewport.UPDATE_ONCE
		var of := TextureRect.new()
		of.set_anchors_preset(Control.PRESET_FULL_RECT)
		of.stretch_mode = TextureRect.STRETCH_SCALE
		of.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		of.texture = get_viewport().get_texture()
		_copy.add_child(of)
		add_child(_copy)
		_seen.texture = _copy.get_texture()
		_copy.size = get_viewport().size
		_seen.modulate.a = 1 - share
		_since = 0
		_over.visible = true


## The game goes on somewhere else, as behind a skipped scene: what was seen before does not melt into it. The look begins again with the next picture.
func anew() -> void:
	_over.visible = false
	_since = 0


## Lays the picture of 1/60 s ago over the new one; when pictures come more slowly the last one, and less of it.
func _process(delta: float) -> void:
	if not _copy:
		return
	if get_tree().get_nodes_in_group(PortPage.OVER).any(func(n: Node) -> bool: return (n as CanvasLayer).layer > LAYER):
		_stands = true
		return
	if _stands:                                          # the last picture still shows the page: it goes on behind the first one without
		_stands = false
		_since = 0
		return
	_since += minf(delta, 0.1)
	if _since < TIME * 0.95:                             # pictures that come at this very rate are never quite even
		return
	_copy.size = get_viewport().size
	_copy.render_target_update_mode = SubViewport.UPDATE_ONCE
	_over.visible = true
	_seen.modulate.a = pow(1 - share, maxf(roundf(_since / TIME), 1))
	_since = clampf(_since - TIME * maxf(roundf(_since / TIME), 1), -TIME * 0.5, TIME * 0.5)
