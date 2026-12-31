class_name PortKeptPicture
extends SubViewport
## The picture that is on the screen, kept to go slowly over the next one or to grow out of itself. The graphics card copies it by itself, before it draws the next one. To fetch it back and send it again,
## as Image does, the game would have to stand still until the card has done all its work.

const SOLID := "shader_type canvas_item; render_mode unshaded, blend_disabled; void fragment() { COLOR = vec4(textureLod(TEXTURE, UV, 0.0).rgb, 1.0); }"      # whatever solidity the screen's points have

static var _shader: Shader         # made once


## The picture `from` shows now. It hangs on `owner_of`, goes with it and takes the place of the one kept there before. null = there is none.
static func of(from: Viewport, owner_of: Node) -> Texture2D:
	var screen := from.get_texture()
	var large: Vector2i = from.size                      # its points; the texture tells the size in the measure pages are laid out in
	if not screen or large.x < 1 or large.y < 1:
		return null
	for c in owner_of.get_children():
		if c is PortKeptPicture:
			c.queue_free()
	var k := PortKeptPicture.new()
	k.size = large
	k.disable_3d = true
	k.render_target_update_mode = SubViewport.UPDATE_ONCE
	var copy := TextureRect.new()
	copy.texture = screen
	copy.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	copy.size = large
	copy.material = ShaderMaterial.new()
	copy.material.shader = shader()
	k.add_child(copy)
	owner_of.add_child(k)
	return k.get_texture()


## Takes the points as they are; warm.gd draws with it before anybody needs it.
static func shader() -> Shader:
	if not _shader:
		_shader = Shader.new()
		_shader.code = SOLID
	return _shader
