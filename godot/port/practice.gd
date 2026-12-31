class_name PortPractice
extends RefCounted
## What the script beside a practice fight (scene 800.3, the book of lessons) does to the story: scene 2 of data/battle/scenes.json, scripts 1 and 2 of file 187 part 1.
## Its camera at the beginning is that of every fight. What is seen at the end is shown by result_show.gd.

const SCENE := 2                   # command 16 names it for the 80 lessons
const DONE := 2                    # its script: the lesson at hand is done, the next one can be seen in the book
const LESSON := 29                 # variable: which lesson, from 1; 0 = none
const LOCK := 0x212                # flag: what he wears cannot be changed
const LOST := 2
const PASSED := 2                  # movement of the big word after a lesson that was done
const FAILED := 3                  # and after a lost one, whatever it was lost by: a rule, the time or his defeat (words 342 to 354)


## Is it such a fight?
static func is_one(people: PortPeople) -> bool:
	return int(people.days.fight.get("scene", 1)) == SCENE


## The fight begins (script 1, words 16 to 20).
static func begins(people: PortPeople) -> void:
	if is_one(people):
		people.state.flags[LOCK] = 1
		people.state.vars[PortFightEnd.LEFT] = 0


## The word before the camera when it is decided; null = the figure is not converted.
static func word(data: String, mods: Mods, done: bool) -> PortBigWord:
	return PortBigWord.open(data, mods, PASSED if done else FAILED)


## It is decided (words 342 to 350, 494 to 498): any result but a lost one counts. Script 2 goes by the kind of weapon the leader holds now.
static func ends(people: PortPeople, result: int) -> void:
	if not is_one(people):
		return
	if result >> 8 & 0x7f != LOST:
		var path := people.data.path_join("battle/scenes.json")
		var all: Dictionary = PortKnown.json(path) if FileAccess.file_exists(path) else {}
		var words: Array = all.get(str(SCENE), {}).get(str(DONE), {}).get("", [])
		if not words:
			push_warning("no scenes for fights: run SETUP.cmd again")
		var by := PortScripts.new()                      # of its own: beside the fight the scripts of the room stand still
		by.state = people.state
		by.stage = people
		by.run(PortScripts.open(words, 0, DONE, people.state.leads))
	people.state.vars[LESSON] = 0
	people.state.flags[LOCK] = 0
