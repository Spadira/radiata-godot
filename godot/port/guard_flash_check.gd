extends "res://port/joins_check.gd"
## Who strikes right after a hit he has guarded flashes twice, and the defeated grow black as they fade (guard_flash.gd, actor.gd vanish):  -s port/guard_flash_check.gd

const DOG := 1022                  # a usual creature


## All of it.
func _run() -> void:
	_flashes()
	_goes_black()
	_freed()
	_by_script()
	print("guard_flash_check: %d WRONG" % wrong)
	OS.kill(OS.get_process_id())


## Brightness of each round after a blow behind a guarded hit; without one nothing happens.
func _flashes() -> void:
	var x := _fight(DOG)
	var f: PortFight = x[0]
	var jack: PortFighter = x[1]
	jack._just_guard()
	f.lasting.watch(f.led)
	tell("no hit guarded before: his light", jack.light().x, 1.0)
	jack._guarded = 5
	jack._just_guard()
	var got := []
	for n in 44:
		if n == 12:
			jack.flash.begin()                               # asked for once more meanwhile: it goes on as it is
		f.step()
		got.append(snappedf(jack.light().x, 0.01))
	var up := [1.0, 1.2, 1.4, 1.6, 1.8, 2.0]             # its first round still shows where it begins
	var down := [2.0, 1.8, 1.6, 1.4, 1.2, 1.0]
	var bright := [2.0, 2.0, 2.0, 2.0, 2.0, 2.0]
	var usual := [1.0, 1.0, 1.0, 1.0]
	tell("rounds of the flash", str(got), str(up + bright + down + usual + up + bright + down + usual))
	jack._guarded = 5
	jack._just_guard()
	for n in 3:
		f.step()
	var was := jack.light().x
	f.still = 5
	for n in 3:
		f.step()
	tell("tenths of his light after three rounds; it stands with him in the halt of a blow", [roundi(was * 10), jack.light().x == was], [14, true])
	x[0].free()


## Colour and opacity go together, and he comes back in his own colour.
func _goes_black() -> void:
	var x := _fight(DOG)
	var a: PortFighter = x[2]
	a.vanish(PortFighter.FADES)
	for n in 16:                                         # the first round still shows him whole
		a.step_fades()
	tell("half way: light, opacity", [snappedf(a.light().x, 0.01), snappedf(a.clear, 0.01)], [0.5, 0.5])
	for n in 15:
		a.step_fades()
	tell("at the end nothing is left of him, and nothing runs any more", [a.light().x, a.clear, a.fading()], [0.0, 0.0, false])
	a.come_back(10)
	a.return_on()
	tell("he comes back: light, not seen yet", [a.light().x, a.clear], [1.0, 0.0])
	a.return_on()
	tell("begins to be seen", a.clear > 0 and a.clear < 0.1, true)
	for n in 29:
		a.return_on()
	tell("whole, and he can be hit again", [a.clear, a.returning, a.untouchable], [1.0, false, false])
	x[0].free()


## Who was freed from ice, stone or bonds goes over into standing in eight rounds, also when he lay.
func _freed() -> void:
	var x := _fight(DOG)
	var got := []
	for a: PortFighter in [x[1], x[2]]:
		a.moves.begin(PortFighter.FALL)
		a.be_freed()
		got.append([a.moves.now, a.moves.time])
	tell("freed, Jack and a creature: movement, time", got, [[PortFighter.STAND, -8.0], [PortFighter.STAND, -8.0]])
	x[0].free()


## The Metal Tortoise fades by a script of its own: as many rounds as that says.
func _by_script() -> void:
	var x := _fight(TORTOISE)
	var f: PortFight = x[0]
	var a: PortFighter = x[2]
	for i in 30:
		f.step()
	_begin(a, 27)
	var part := 0
	for i in 200:
		f.step()
		part += int(a.clear > 0 and a.clear < 1)
	var rows: Array = PortLasting._all["fades"]["%d_3_1" % PortPeople.file_of(TORTOISE)]["27"]
	tell("rounds in which the Metal Tortoise is half seen", part, int(rows[0][1]) - 1)
	f.free()
