class_name PortGhost
extends Node
## The look of a dream: only a share of each new picture counts, the rest is what stood there before (command 68, first bit).

var share := 0.0                   # of the new picture; 0 or 1 = nothing of it
var _copy: SubViewport  # holds the last picture
var _seen := TextureRect.new()  # draws it
var _over := CanvasLayer.new()  # above everything
var _fresh := 0  # pictures until the copy holds something


## The layer the last picture is laid on.
func _ready() -> void:
	_over.layer = 100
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
		_copy.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		var of := TextureRect.new()
		of.set_anchors_preset(Control.PRESET_FULL_RECT)
		of.stretch_mode = TextureRect.STRETCH_SCALE
		of.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		of.texture = get_viewport().get_texture()
		_copy.add_child(of)
		add_child(_copy)
		_seen.texture = _copy.get_texture()
		_fresh = 2


## Lays the last picture over the new one, as much as the time since then asks for.
func _process(delta: float) -> void:
	if not _copy:
		return
	_copy.size = get_viewport().get_visible_rect().size
	_fresh = maxi(_fresh - 1, 0)
	_over.visible = _fresh == 0
	_seen.modulate.a = pow(1 - share, minf(delta, 0.1) * 60)
