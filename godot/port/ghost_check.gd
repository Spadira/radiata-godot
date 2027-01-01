extends SceneTree
## The look of a dream (ghost.gd), in a window: ghost_check.gd, best with --fixed-fps 240, where faint rests would stay if it mixed in every picture. White stands there, then black comes with the look.

const PER_ROUND := 4               # pictures in 1/60 s at that rate

var wrong := 0


## The engine calls it at the start.
func _initialize() -> void:
	_go.call_deferred()


## One line of the result. Counts the wrong ones.
func tell(what: String, got: float, least: float, most: float) -> void:
	var right := got >= least and got <= most
	wrong += int(not right)
	print("%s  %s: %.3f%s" % ["right" if right else "WRONG", what, got, "" if right else ", should be %.3f to %.3f" % [least, most]])


## What colour the picture has after so many more, in the middle or so far from the left.
func colour_after(pictures: int, x := 0.5) -> Color:
	for i in pictures:
		await process_frame
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	return img.get_pixel(int(img.get_width() * x), img.get_height() / 2)


## How bright the middle is then.
func after(pictures: int) -> float:
	return (await colour_after(pictures)).r


## White, then black with the look, then white without it.
func _go() -> void:
	var paper := ColorRect.new()
	paper.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(paper)
	var ghost := PortGhost.new()
	root.add_child(ghost)
	tell("before it", await after(10), 1, 1)
	paper.color = Color.BLACK
	ghost.set_to(0.1)
	tell("the shot before is still there", await after(1), 0.8, 0.95)
	tell("8/60 s later a good third is left", await after(8 * PER_ROUND), 0.33, 0.45)
	tell("two seconds later next to nothing", await after(120 * PER_ROUND), 0, 0.02)
	paper.color = Color.WHITE
	await after(120 * PER_ROUND)
	paper.color = Color.BLACK
	await after(8 * PER_ROUND)
	var left_of_it := await after(0)
	var page := PortPage.new()                          # a page over the left half, in the middle of the look
	page.layer = 20
	var sheet := ColorRect.new()
	sheet.color = Color.GREEN
	sheet.anchor_right = 0.4
	sheet.anchor_bottom = 1
	page.add_child(sheet)
	root.add_child(page)
	var there := await colour_after(1, 0.2)
	tell("a page stands there at once, sharp: how far from its own colour", absf(there.r) + absf(there.g - 1) + absf(there.b), 0, 0.01)
	var beside := await after(1)
	tell("beside it the picture is as before", left_of_it - beside, 0, 0.06)
	tell("and stands: what it has lost a second later", beside - await after(60 * PER_ROUND), -0.005, 0.005)
	page.queue_free()
	var first := await colour_after(1, 0.2)
	tell("the page is gone: what is left of its colour", absf(first.g - first.r), 0, 0.01)
	tell("and the look goes on from there", beside - first.r, -0.005, 0.06)
	tell("a moment later: its colour", absf((await colour_after(2 * PER_ROUND, 0.2)).g - (await colour_after(0, 0.2)).r), 0, 0.06)
	tell("two seconds later next to nothing is left again", await after(120 * PER_ROUND), 0, 0.02)
	paper.color = Color.WHITE
	ghost.anew()
	tell("begun anew, as behind a skipped scene: nothing of the picture before", await after(1), 1, 1)
	tell("nor later", await after(8 * PER_ROUND), 1, 1)
	paper.color = Color.BLACK
	tell("but the look is on again", await after(PER_ROUND), 0.5, 1)
	paper.color = Color.WHITE
	ghost.set_to(1)
	tell("a share of 1 ends it at once", await after(2), 1, 1)
	print("ghost_check: %d WRONG" % wrong)
	OS.kill(OS.get_process_id())
