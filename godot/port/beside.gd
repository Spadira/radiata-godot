class_name PortBeside
## The script that stands beside a movement on the disc: noises at certain times of it, sparks, a jump back in time (motion-scripts.md of the decompilation).
## One runner for everybody who is no fighter: people of a room and Jack (people.gd), figures of films (film.gd) and of lessons (fight_scene.gd).
## Those of fighters are read as tables by fight_orders.gd, those of missiles by figure_noises.gd.
## What it does each round is that of Player_Advance: what was left of the movement before, its end, the beginning of the new one, then all that is due up to now.

const KIND := 0xe                                 # of such a script; its number is that of the movement (Player_Next)
const OF_ROOMS := "orders/beside_moves.json"      # movements of work and of scenes; those of fights and films have a file for each set
const OF_FILMS := "battle/moves/%s.json"  # by the name of the set
const NONE := {}  # movements without scripts

## What is kept of one actor.
class Line:
	var run: PortScripts.Run       # the script, null = the movement has none
	var begun := -1                # which movement it belongs to (PortMoves.begun)
	var time := 0.0                # up to where in it everything is done, rounds

var _stage: PortPeople             # whose scripts and data
var _lines := {}                   # who -> Line
var _sets := {}                    # name of a set -> {movement: words}


## stage: the people whose scripts lay such movements beside the usual ones.
func _init(stage: PortPeople) -> void:
	_stage = stage


## One round of the script beside somebody's movement; comes behind that of the movement itself. The script may send him away.
func step(who: int, a: PortActor) -> void:
	var m := a.moves
	var s: Line = _lines.get(who)
	if not s:
		if not m.now:
			return
		s = Line.new()
		_lines[who] = s
	# Finish each pass before handling the final repeat or a queued replacement.
	var loops := m.whole_loops
	m.whole_loops = 0
	if s.run and loops:
		var begun := m.begun
		for i in loops:
			_stage.scripts.go_by_time(s.run, s.time, m.loop_end, m)
			if not s.run or m.begun != begun or m.jumped or a.moves != m:
				return
			s.time = m.loop_from
			_stage.scripts.rewind(s.run, s.time)
			if not s.run or m.begun != begun or m.jumped or a.moves != m:
				return
	if s.begun != m.begun:
		if s.run:                                        # the last piece of the movement before (it ended in this round)
			var at := m.time
			_stage.scripts.go_by_time(s.run, s.time, m.left_at, m)
			if m.jumped == 1:                            # too late for that: the new one has begun
				m.jumped = 0
				m.time = at
		var from: float = a.with_order.get("from", 0.0) if a.order else 0.0
		if m.repeats and s.run:
			s.time = from
		else:
			_end(s)
			s.run = _open(who, a)
			s.time = -m._glide if m._glide else from      # what is over of its first round already counts as run
		s.begun = m.begun
		if s.run:
			_stage.scripts.rewind(s.run, s.time)
	if not s.run:
		return
	if m.jumped == 2:                                    # set from outside: the round began there
		m.jumped = 0
		s.time = m.time
		_stage.scripts.rewind(s.run, s.time)
	elif m.time < s.time and not m.jumped:               # standing goes round without beginning anew
		_stage.scripts.go_by_time(s.run, s.time, m.end(), m)
		s.time = 0.0
		_stage.scripts.rewind(s.run, 0.0)
	var now := minf(m.time, m.end())
	_stage.scripts.go_by_time(s.run, s.time, now, m)
	s.time = now
	if not a.moves or not s.run or s.begun != m.begun:   # it has given him another movement; that comes in its own round
		return
	if m.jumped == 1:                                    # by this script itself: he is there in this very round
		m.jumped = 0
		s.time = m.time
		_stage.scripts.rewind(s.run, s.time)
	if m.halted or m.ended and a.order and not a.again and not a.waiting:      # nothing left to play: it is stopped (Player_Stop)
		_end(s)


## He goes: what the script has begun ends with it (MotionPlayer_Clear, by Player_DropPlaces).
func leave(who: int) -> void:
	var s: Line = _lines.get(who)
	_lines.erase(who)
	if s:
		_end(s)


## Does what stands behind the mark of the end, once.
func _end(s: Line) -> void:
	var r := s.run
	s.run = null
	if r:
		_stage.scripts.stop(r)


## The script of the movement that has just begun, null = there is none, or the order wants it without.
func _open(who: int, a: PortActor) -> PortScripts.Run:
	if not a.moves.now or a.order and a.with_order.get("alone", false):
		return null
	var number := a.moves.now % PortMoves.SET
	var words: Array = _of_set(a.moves.sets.get(a.moves.now / PortMoves.SET, "")).get(str(number), [])
	if not words:
		return null
	var r := PortScripts.open(words, KIND, number, who)
	if a.with_order.has("vars"):
		r.vars = (a.with_order.vars as PackedInt32Array).duplicate()
	r.place = a.with_order.get("place", Vector3.ZERO)
	r.part = a.with_order.get("part", "")
	return r


## All scripts of one set.
func _of_set(name: String) -> Dictionary:
	if not _sets.has(name):
		var all: Dictionary = PortKnown.json(_stage.data.path_join(OF_ROOMS))
		var path := _stage.data.path_join(OF_FILMS % name)
		_sets[name] = all[name] if all.has(name) else PortKnown.json(path) if name and _stage is PortFilm else NONE
	return _sets[name]
