class_name PortJobPage
extends PortPage
## The jobs of the guild (window 1): the list of all he has heard of, or the sheet of the one he has taken (JobPage_MakeParts, JobList_Pressed, JobList_WatchQuestions).
## Closes with 1 when a job was taken (its number is then in variable 19), with 2 when he leaves without one, and with 0 from the single sheet.

const LINES := 10                  # that fit on the paper
const TAKEN := 19                  # variable: number of the job he has, 0 = none
const STATE := 0x1d4c              # story flags: two for each job from here on, together its state
const OPEN := 1                    # state: offered or taken; 0 = never heard of, 2 and 3 = over
const MOST := 50                   # places for jobs
const WAITS := 60.0                # rounds of 1/60 s the single sheet stays before cross closes it
const TITLE := [32, "Client List"]          # lines of the windows' own words, and plain ones without the data
const CLIENT := [33, "Client:"]
const PAY := [34, "Reward:"]
const ABOUT := [35, "Details:"]
const TAKE := [[36, "Accept?"], [37, "Yes"], [38, "No"]]
const LEAVE := [[39, "Cancel?"], [40, "Yes"], [41, "No"]]

var field: PortField
var jobs: Array = []               # numbers from 1, open ones first
var single := 0                    # only the sheet of this job, 0 = the list
var sheet := 0                     # the job whose sheet lies over the list
var _left_of := WAITS              # rounds until the single sheet may be closed
var _about: Label                  # the sheet in plain words, without the pictures of the game


## The page as variable 19 wants it.
static func open(of: PortField) -> PortJobPage:
	var p := PortJobPage.new()
	p.field = of
	p.single = of.state.vars[TAKEN]
	p.sheet = p.single
	p.slides = p.single > 0                              # the list goes at once: the script closes the window as soon as it has its answer
	p.jobs = known(of.state)
	return p


## State of job n, 0 to 3.
static func state_of(state: PortState, n: int) -> int:
	return state.flag(STATE + 2 * (n - 1), 1)


## All jobs he has heard of, ordered by state and then by number (JobPage_Collect).
static func known(state: PortState) -> Array:
	var all := range(1, MOST + 1).filter(func(n: int) -> bool: return state_of(state, n) != 0)
	all.sort_custom(func(a: int, b: int) -> bool: return [state_of(state, a), a] < [state_of(state, b), b])
	return all


## The four texts of a job: name, client, pay, what it is about.
func texts(n: int) -> Array:
	return field.people._job_texts.get(str(n), ["Job %d" % n, "", "", ""])


## One of the words above.
func told(line: Array) -> String:
	return PortShopPage.told(field.data, line[0], line[1])


## The list with the hand on the first line; who has a job sees only its sheet.
func _ready() -> void:
	list = null if single else Rows.new(LINES, 420, 20)
	_about = words("", 20)
	_about.custom_minimum_size = Vector2(420, 200)
	ground(column([words(told(TITLE), 28, GOLD), box(_about if single else list)], 12))
	if single:
		_about.text = "\n".join(PackedStringArray(texts(single)))
	else:
		list.fill(jobs.map(func(n: int) -> Array: return [texts(n)[0], "", state_of(field.state, n) == OPEN]), 0)
	noise(PAGE_COMES)


## The single sheet stands for a second, counted from when it has come in, before cross can close it (JobPage_Step 0038f5a0).
func _physics_process(delta: float) -> void:
	if not single or not picture or (picture as PortLookJob).sheet_there():
		_left_of -= delta * 60


## The single sheet knows only cross, which makes no noise there. In the list a job that is over only makes the noise for no.
func act(what: String) -> void:
	if single:
		if what == "yes" and _left_of < 0:
			close(0)
		return
	super(what)


## An open job: its sheet, and the question whether to take it. Yes writes its number into the variable (JobList_WatchQuestions).
func _chosen(n: int) -> void:
	sheet = jobs[n]
	over(_question(TAKE, "job"), func(answer: int) -> void:
		sheet = 0
		if answer == 0:
			field.state.vars[TAKEN] = jobs[n]
			close(1))


## Circle asks whether to leave; circle once more leaves, too (JobLeave_Pressed).
func _left() -> void:
	over(_question(LEAVE, "leave"), func(answer: int) -> void:
		if answer != 1:
			close(2))


## One of the two questions, with the hand at its first answer.
func _question(says: Array, how: String) -> PortQuestion:
	return PortQuestion.ask(told(says[0]), [told(says[1]), told(says[2])], 0, how, true)


## The page as the game draws it.
func _picture() -> PortLook:
	return PortLookJob.new()
