extends "res://port/honest_check.gd"
## One job of the guild from the counter to the report and the reward, on foot, out of a saved game of the story robot:
##   HELP=0 FIGHTS=1 -s port/jobs_run_check.gd -- LIST SECONDS SIDE FILE JOB     LIST = docs/scenes.csv of radiata-decomp; FILE is only read
## The job is put on the list by its flag, as the scene does that offers it, and all others are taken off. The robot asks Thanos for it, does its steps (docs/quests.csv),
## goes through all rooms by their doors and reports. HELP=0: he wins every fight; each is told ("HELPED"), for whether a player can win it is another question.
## Tells every way that is not reached, every scene, where walls held Jack for good, and what the report changed.

const STEPS := {
	3: ["enter room 190 ", "enter room 1ae ", "enter room 1b5 "],
	6: ["enter room 6f ", "enter room 63 ", "enter room ea ", "enter room 6f "],
	7: ["enter room 24f ", "enter room 55 ", "enter room 24f "],
	8: ["enter room 20b "],
	10: ["enter room 202 ", "enter room 224 "],
	11: ["enter room 224 "],
	12: ["enter room 16 ", "enter room 1c6 ", "enter room 16 "],
	13: ["floor area 100 in room 117 "],
	16: ["enter room 19b "],
	17: ["enter room 24f "],
	18: ["door 1 of room 333 "],
}
const NEEDS := {12: [14], 11: [10], 13: [17]}      # jobs that are done and reported when this one is offered
const OFFERS := 0x1d4c             # flags of the jobs, two bits each: 1 offered, 2 done, 3 failed

var _number := 0                   # the job
var _begun := false                # it was tried


## Its number stands behind the file; what the robot saves on the way goes into a file of its own.
func _initialize() -> void:
	var which: String = OS.get_cmdline_user_args()[4]
	_number = int(which) if which.is_valid_int() else 0     # a chain has its steps there
	super()


## The saved game it begins with stays as it is; what is left at the end is kept where KEEP says, if it is set.
func _save(_path: String, _playing := []) -> void:
	pass


## The end of the run: the state goes into the file KEEP names, for a run that goes on from there.
func _keep_end() -> void:
	if OS.has_environment("KEEP"):
		super._save(OS.get_environment("KEEP"))


## The one thing there is to do; then the run is over.
func _next() -> bool:
	if _begun:
		return false
	_begun = true
	legs.field = field
	var s := field.state
	for n in range(1, 19):
		s.set_flag(OFFERS + 2 * (n - 1), 1, 2 if n in NEEDS.get(_number, []) else 0)
	s.set_flag(OFFERS + 2 * (_number - 1), 1, 1)
	s.vars[19] = 0                                       # no other one is taken or to be reported
	s.vars[20] = 0
	s.vars[21] = 0
	print("JOB %d: day %d %s in %s, party %s" % [_number, s.clock / PortState.DAY, s.hour_text(), field.room.id, s.party])
	for i in 4:
		await _desk(_number)
		if s.vars[19] == _number:
			break
	if not _tell(s.vars[19] == _number, "taken from Thanos: he has job %d" % s.vars[19]):
		return false
	var before := field.state.flags.duplicate()
	await _job()
	print("   flags that went off on the way: ", range(0x1000, 0x1400).filter(func(n: int) -> bool: return before[n] and not field.state.flags[n]).map(func(n: int) -> String: return "%x" % n), "; on since the job was taken: ", range(0x1140, 0x11c0).filter(func(n: int) -> bool: return before[n] != 0).map(func(n: int) -> String: return "%x" % n))
	s = field.state
	if not _tell(s.vars[20] == _number and s.flag(OFFERS + 2 * (_number - 1), 1) == 2, "done: to report %d, its mark %d" % [s.vars[20], s.flag(OFFERS + 2 * (_number - 1), 1)]):
		return false
	var money := int(PortRecords.of(s, field.data, 1)["money"])
	var things := str(s.things.get(1, {}))
	for i in 4:
		await _desk(_number)
		if s.vars[20] == 0:
			break
	_tell(s.vars[20] == 0, "reported: to report %d; dagols %+d, things %s" % [s.vars[20], int(PortRecords.of(s, field.data, 1)["money"]) - money, "changed" if str(s.things.get(1, {})) != things else "as before"])
	_tell(field.people.lacks.get("way of the leader", 0) == 0, "walls never held Jack for good: %d times" % field.people.lacks.get("way of the leader", 0))
	return false


## One line of the answer.
func _tell(good: bool, text: String) -> bool:
	print("%s  job %d %s" % ["right" if good else "WRONG", _number, text])
	return good


## Its steps: here for those honest_check does not do on its own.
func _steps_of(n: int) -> Array:
	return STEPS.get(n, super(n))
