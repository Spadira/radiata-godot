extends SceneTree
## Who is in a room when he comes back to it after a fight has been read while the result was up, also when an hour has begun meanwhile and others are there now (ahead.gd, `behind`).
## godot --headless --fixed-fps 60 --path godot -s port/after_fight_check.gd

const ROOMS := [["2", 11.8], ["a3", 7.8], ["106", 16.8]]      # room and hour in which the fight begins: creatures, and two places of the town
const LONG := [5, 75]              # minutes of the game that the fight lasts: seconds of the player

var _wrong := 0
var _cases := 0


## Begins; the rest has to wait for rounds.
func _init() -> void:
	_go.call_deferred()


## Each room with a short and a long fight.
func _go() -> void:
	PortField.silent = true
	PortSettings.kept_in = "user://after_fight_settings.json"
	var data := ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	PortKnown.order_game(data)
	var f := PortField.new()
	f.fights = true
	root.add_child(f)
	f.start(data, Mods.new("", true), "a3", 1)
	f.hand_out()
	f.people.scripts.runs.clear()
	f.people.scene_over()
	for r: Array in ROOMS:
		for minutes: int in LONG:
			if not await _case(f, r[0], r[1], minutes):
				_wrong += 1
				print(preload("res://port/verdict.gd").line("after_fight_check", _cases, _wrong))
				quit(1)
				return
	print(preload("res://port/verdict.gd").line("after_fight_check", _cases, _wrong))
	OS.kill(OS.get_process_id())


## One fight, won at once: what is read in the round in which the room comes back.
func _case(f: PortField, id: String, hour: float, minutes: int) -> bool:
	_cases += 1
	f.state.clock = 40 * PortState.DAY + int(hour * PortState.HOUR)
	f.people.begin_day()
	f.enter(id, 1)
	for i in 600:                                        # a scene at the door comes first
		if i > 60 and not f.state.flags[0] and not f.people.message.up:
			break
		if i % 6 == 0:
			f.press_talk()
		await physics_frame
	PortMoves._read.clear()                              # as after a long time in fights: only who is held by somebody is still there
	var days := f.people.days
	days.back = -1
	days.fight = {room = 0x142, by = -1, makes_room = false, against = [], music = 0, surprise = false, order = []}
	days.against(1020, 0, PackedInt64Array([160, 20, 1]))
	days.fighting = true
	for i in 300:
		if f.fight:
			break
		await physics_frame
	if not f.fight:
		print("WRONG %s, %d minutes: fight never began" % [id, minutes])
		return false
	f.state.clock += minutes * 3600
	var there := {}
	for i in 3000:
		if f.fight:
			there = PortMoves._read.duplicate()
			there.merge(PortMoves._none)
			for file: String in PortMoves._tasks:
				there[file] = true
		var from := Time.get_ticks_usec()
		if i % 6 == 0 and f.showing:
			f.press_talk()
		await physics_frame
		if not f.fight:
			var took := (Time.get_ticks_usec() - from) / 1000.0
			var unread := PortMoves._read.keys().filter(func(key: String) -> bool: return not there.has(key) and not there.has(key.get_slice(" ", 1)))
			var here := f.people.ones.values().filter(func(o: PortPeople.One) -> bool: return o.actor != null)
			print("%s at %.1f, %d minutes: %.1f ms, %d here, %d sets unread: %s" % [id, hour, minutes, took, here.size(), unread.size(), unread.slice(0, 40)])
			_wrong += int(not unread.is_empty())
			for j in 60:
				await physics_frame
			return true
	print("WRONG %s, %d minutes: fight never ended" % [id, minutes])
	return false
