class_name PortLookJob
extends PortLook
## The list of the guild's jobs and the sheet of one of them, over the room (JobList_Write, JobList_WriteLine, JobDetail_Write).

const PAPER := [0x10e, 0x110, 0x112]        # the list: built, comes, goes
const ROLLS := [0x116, 0x118, 0x114]        # its lines move for one more below, above; stand again (JobList_Build)
const NAMES := 3                   # its parts: ten names and one that comes in while the list moves
const UNDER := 0xe                 # what the hand points at
const DONE := 0x19                 # marks of the jobs that are over
const HEAD := 0x25                 # caption
const SHEET := [0x11a, 0x11c, 0x11e]        # one job: built, comes, goes
const TEXTS := [3, 5, 7, 9]        # its parts: name, client, pay, what it is about
const CAPTIONS := [4, 6, 8]        # and the captions of the last three

var _list: Thing                   # null = only a single sheet
var _job: Thing                  # null = none


## Its pictures lie in the pack of the windows.
func _own() -> String:
	return "screens"


## The list, unless he has a job already.
func _build() -> void:
	if not (page as PortJobPage).single:
		_list = put(PAPER[0], PAPER[1])


## Names, marks, and the sheet of the job he is asked about.
func _paint() -> void:
	var p := page as PortJobPage
	if _list:
		say(_list.part(HEAD), p.told(p.TITLE))
		var now := rolled(_list, p.list, ROLLS)
		for i in p.LINES + 1:
			var n: int = p.jobs[now[i]] if now[i] >= 0 else 0
			say(_list.part(NAMES + i), p.texts(n)[0] if n else "")
			_list.part(DONE + i).show(n > 0 and p.state_of(p.field.state, n) != p.OPEN)
			if i < p.LINES and p.list.first + i < p.jobs.size():
				spots[p.list.first + i] = [_list, UNDER + i]
		scroll(_list, 2, UNDER, UNDER + 9, p.list.at, p.jobs.size())
	if p.sheet and not _job:
		_job = put(SHEET[0], SHEET[1])
		_tell(p.texts(p.sheet), p)
	elif not p.sheet and _job:
		away(_job, SHEET[2])
		_job = null


## Has the sheet come in?
func sheet_there() -> bool:
	return _job != null and not _job.runs.has(0)


## Writes the sheet: client and pay end at the right, the last text has its lines close together.
func _tell(said: Array, p: PortJobPage) -> void:
	for i in TEXTS.size():
		say(_job.part(TEXTS[i]), str(said[i]), 0, 2 if i in [1, 2] else 0, LINE if i == 3 else 0)
	for i in CAPTIONS.size():
		say(_job.part(CAPTIONS[i]), p.told([p.CLIENT, p.PAY, p.ABOUT][i]))
