extends SceneTree
## No save files or extracted data are changed by these checks.
var wrong := 0

func check(ok: bool, label: String) -> void:
	if not ok:
		wrong += 1
		print("FAIL ", label)

func _initialize() -> void:
	var s := PortState.new()
	var data := PortHome.data()
	s.leads = 1
	var days := PortDays.new()
	days.state = s
	days.people = PortPeople.new()
	days.people.data = data
	var r := PortScripts.Run.new()
	for who in [-1, PortRecords.PEOPLE]:
		check(days.things(who, 0, PackedInt64Array([66114]), r) == -1 and not s.things.has(who), "Cmd19 rejects a missing person")
	for flags in [0, 1, 2, 4, 6, 0x80, 0x85]:
		check(PortSaveOriginal._marked(flags) == (flags in [2, 4, 6, 0x85]), "two-bit original mark %d" % flags)
	# Scene 800.2, actor 20. Cmd19 marks the FIRST matching copy after adding the second.
	r.vars.resize(10)
	var scripts := days.people.scripts
	scripts.state = s
	scripts.stage = days.people
	var before_clock := s.clock
	scripts._do(0x12, 12, PackedInt64Array([0]), r)
	check(s.clock == before_clock, "unused clock operation leaves time unchanged")
	r.vars[0] = -1
	scripts._do(0x12, 8, PackedInt64Array([1000]), r)
	check(s.clock == 0xffffffff, "clock restores an unsigned word")
	scripts._do(0x12, 4, PackedInt64Array([1001]), r)
	check(r.vars[1] == -1, "clock round trip through signed local")
	s.clock = before_clock
	var person := PortPeople.One.new()
	person.id = 20
	person.number = 17
	days.people.ones[20] = person
	days.new_day()
	person.number = 42
	check(scripts.holds(13, 20, 42, r), "current plan")
	check(scripts.holds(13, 20, 0x80000011, r), "previous plan survives reassignment")
	check(not scripts.holds(13, 20, 0x8000002a, r), "current plan differs from previous")
	check(not scripts.holds(13, 305, 0, r), "missing person cannot match plan zero")
	days.people.days.last_fight = 0x810b
	for query in [0x8000, 0x800b, 0x8100, 0x810b, 0x0100, 0x010b]:
		check(scripts.holds(15, query, 0, r), "flight result query %x" % query)
	for query in [0x800c, 0x820b, 0x0200]:
		check(not scripts.holds(15, query, 0, r), "different outcome %x" % query)
	s.vars[9] = 77
	check(scripts.holds(2, 0x80000008, 0x10009, r), "comparison does not truncate variable index")
	s.vars[255] = 99
	check(scripts.read(-1, r) == 0, "negative variable does not alias the last slot")
	check(not scripts.holds(0x94, 0, 0, r), "inverted unknown condition stays false")
	s.vars[0] = -1
	scripts._reckon(PackedInt64Array([0x110, 0, 0]), r)
	check(s.vars[0] >= 0, "assignment reads target before source")
	r.vars[0] = -1
	r.vars[1] = 1002
	days.things(21, 0, PackedInt64Array([66114]), r)
	check(days.things(21, 4, PackedInt64Array([0x26ad]), r) == 0 and r.vars[2] == 578, "resolve indexed item output variable")
	var quantity := PackedInt64Array([(1000 << 16) | 578])
	check(days.things(21, 0x80, quantity, r) == -1 and not s.things[21].has(578), "negative grant reports net decrease")
	check(days.things(21, 0x82, quantity, r) == -1 and s.things[21].get(578) == 1, "negative removal reports net increase")
	days.things(20, 0, PackedInt64Array([66114]), r)
	days.wear(20, 2, 66114, r)
	days.things(20, 32, PackedInt64Array([66114, 1]), r)
	var stock := PortGoods.lines(s, data, PortGoods.BUY, 20, 1)
	check(stock.size() == 1 and stock[0].place == 1, "second copy is eligible")
	check(PortBag.marked(s, 20, 578) == [0], "only first copy marked")
	check(PortBag.take_piece(s, 20, 578, false, 1), "remove second copy")
	check(s.wears(20, 578) == 1 and PortBag.marked(s, 20, 578) == [0], "first still worn and marked")
	PortBag.add(s, data, 20, 578, 1)
	s.marks[20][578] = true
	check(PortBag.take_piece(s, 20, 578, true, 0), "remove first copy")
	check(not s.marks[20].has(578) and not s.wears(20, 578), "remaining item has neither flag")
	PortBag.add(s, data, 20, 578, 1)
	s.worn[20][578] = 1
	s.worn_slots[20] = {578: [1]}
	s.marks[20][578] = [1]
	var page := {format=PortSave.FORMAT, version=PortSave.VERSION, room="a3", heading=0, at=[0,0,0], plans={}, book=JSON.from_native({}), state={}}
	for name: String in PortSave._kept(s):
		page.state[name] = JSON.from_native(s.get(name))
	var decoded := PortSave._values(JSON.parse_string(JSON.stringify(page)))
	check(decoded.state.previous_plans.get(20) == 17, "previous plan save round trip")
	page.state.erase("previous_plans")
	check(decoded.has("state") and decoded.state.worn_slots[20][578] == [1] and decoded.state.marks[20][578] == [1], "save round trip")
	page.state.erase("worn_slots")
	page.state.marks = JSON.from_native({20: {578: true}})
	check(not PortSave._values(JSON.parse_string(JSON.stringify(page))).is_empty(), "old save marks")
	page.state.worn_slots = JSON.from_native({20: {578: ["bad"]}})
	check(PortSave._values(JSON.parse_string(JSON.stringify(page))).is_empty(), "reject invalid slots")
	check(PortBag.add(s, data, 20, 578, -1) == 1, "remove unworn first when second worn")
	check(PortBag.wearing(s, 20, 578) == [0] and PortBag.marked(s, 20, 578) == [0], "both flags shift")
	PortBag.add(s, data, 20, 578, 1)
	PortBag.put_at(s, 20, 578, 0)
	check(PortBag.wearing(s, 20, 578) == [1] and PortBag.marked(s, 20, 578) == [1], "exchange preserves flags")
	var air := PortAir.new()
	air.sky = Vector3.ONE
	air.fade(Vector3.ZERO, 0, true)
	air.fade(Vector3.ONE, 2, true)
	check(air.sky == Vector3.ZERO and air._sky_fade[0] == Vector3.ZERO, "instant sky")
	air.fade(Vector3.ZERO, 0)
	check(air.light == Vector3.ZERO, "instant light")
	var blows := PortBlows.new()
	blows.combo = [2, 3]
	check(blows.at(-1) == -1 and blows.at(0) == 2 and blows.at(1) == 3 and blows.at(2) == -1, "combo bounds")
	var a := PortArc.to_place(Vector3(0,0,1), true, 60, 980)
	check(a.step() == Vector3.ZERO and a.step() == Vector3.ZERO and a.over, "exact arc")
	var b := PortArc.to_place(Vector3(0,0,1), true, 61, 980)
	b.step()
	check(is_equal_approx(b.step().z, 1.0) and b.over, "overshoot lands")
	# Float32 Arc_Step overshoots at three ticks but hits exactly at six and fifteen.
	for distance in [3, 6, 15]:
		var arc := PortArc.to_place(Vector3(0, 0, distance), true, 60, 980)
		var position := Vector3.ZERO
		for tick in range(distance + 1):
			position += arc.step()
		check(arc.over and is_equal_approx(position.z, distance if distance == 3 else distance - 1), "arc clock %d" % distance)
	var literal := PortTextWords.fill({text="{bad token} {1 0}"}, func(_i): return 42, Callable(), Callable())
	check(literal.text == "{bad token} 42", "malformed insert advances")
	days.people.message.free()
	days.people.sound.free()
	days.people.free()
	print("parity55 ", wrong, " WRONG")
	quit(int(wrong > 0))
