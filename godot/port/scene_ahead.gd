class_name PortSceneAhead
extends RefCounted
## The files of the scenes that may come next, up to half a megabyte of text each: read by another thread as soon as the room or the scene before names them, so that
## the round in which a scene begins does not have to. Which ones are named is looked up by a thread too. docs/_speed.md.

const BEGINS := 6                  # the command that takes up the file of a scene; its word holds the number
const MOST := 10                   # scenes read ahead at once; one file (802) names 28, for tests of the makers

var _at := []                      # [room, scene] whose scripts were looked through last
var _task := -1                    # the thread that looks, -1 = none
var _found: Array = []             # and what it has found
var _read := {}                    # scenes that were ordered: number -> true
var next := {}                     # those that were ordered -> the part they begin with, where the script says it, for stage_ahead.gd
var _parts := {}                   # what the thread finds of that
var _data := ""                    # folder of the data they come from


## Once a round.
func step(data: String, room: int, scene: int, after: int) -> void:
	if _task >= 0:
		if WorkerThreadPool.is_task_completed(_task):
			PortStock.wait(_task)
			_task = -1
			_order(data, _found, scene)
		return
	if _at != [room, scene, after]:
		_at = [room, scene, after]
		var files := [_file(data, scene)] if scene else []
		files.append(data.path_join("scripts/rooms/%x.json" % room))
		var out := [after] if after else []              # what follows the fight that is described
		var parts := {}
		_found = out
		_parts = parts
		_task = WorkerThreadPool.add_task(func() -> void:
			for f: String in files:
				if FileAccess.file_exists(f):
					named_in(JSON.parse_string(FileAccess.get_file_as_string(f)), out, parts))


## Has those read that are named and forgets the others.
func _order(data: String, named: Array, now: int) -> void:
	next = {}
	_data = data
	for n: int in named:
		if n != now and next.size() < MOST:
			next[n] = _parts.get(n, 1)
	for n: int in _read:
		if not next.has(n) and n != now:
			PortKnown.drop(_file(data, n))
	for n: int in next:
		PortKnown.order_one(_file(data, n))
	_read = next.duplicate()


## The file of a scene.
static func _file(data: String, n: int) -> String:
	return data.path_join("scripts/scenes/%d.json" % n)


## Adds the scenes that scripts begin to `out`, each once, and to `parts` with which part. from: scripts in whatever order their file has them.
static func named_in(from: Variant, out: Array, parts := {}) -> void:
	if from is Dictionary:
		for x: Variant in from.values():
			named_in(x, out, parts)
	elif from is Array and from:
		if not from[0] is float:
			for x: Variant in from:
				named_in(x, out, parts)
			return
		var i := 3
		while i < from.size() - 1:
			var w := int(from[i])
			var many := w >> 8 & 255 if w & 255 < 0xf0 else 0
			if w & 255 == BEGINS and many:
				var n := int(from[i + 1]) & 0x7fff
				if n and not out.has(n):
					out.append(n)
				var k := i + 1 + many                        # the command right behind starts the part
				if n and k < from.size() - 1 and int(from[k]) & 255 == PortStageAhead.GOES_ON and int(from[k]) >> 16 & 15 == 1 and not parts.has(n):
					parts[n] = int(from[k + 1]) & 0xffff
			i += 1 + many


## The game ends: no thread may be left that nobody waits for, and the scenes read ahead belong to it: the next game knows nothing of them.
func _notification(what: int) -> void:
	if what != NOTIFICATION_PREDELETE:
		return
	if _task >= 0:
		PortStock.wait(_task)
	for n: int in _read:
		PortKnown.drop(_file(_data, n))
