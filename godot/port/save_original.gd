class_name PortSaveOriginal
## Reads a saved game of the original, as it lies on the memory card (docs/save-data.md of radiata-decomp), into the form of PortSave. It is only read, never written.

const SIZE := 0x2b300  # bytes of a file
const SAVED := 0x80                # the saved part
const PEOPLE := 0x8f4  # where the first person stands
const PERSON := 0x23c  # bytes for each
const POLY := 0x4c11db7  # of the checksum
const MARK := 0x52537364  # every good file has it
const STRETCHES := [[0, 0x70], [0x80, 0x8f0], [PEOPLE, 0x2b270]]      # each with its start value behind it

static var _table := PackedInt64Array()  # of the checksum, made once


## Files of saved games below this folder.
static func files(folder: String) -> PackedStringArray:
	var out := PackedStringArray()
	var dir := DirAccess.open(folder)
	if not dir:
		return out
	for name in dir.get_files():
		if name.begins_with("BASLUS-21262-"):
			out.append(folder.path_join(name))
	for name in dir.get_directories():
		if name.begins_with("BASLUS-21262-") and FileAccess.file_exists(folder.path_join(name).path_join(name)):
			out.append(folder.path_join(name).path_join(name))
	return out


## Save_Scramble: the same way in and out.
static func _plain(b: PackedByteArray, stretches: Array) -> void:
	for s: Array in stretches:
		var key := b.decode_u32(s[1])
		for o in range(s[0], s[1], 4):
			b.encode_u32(o, b.decode_u32(o) ^ key)
			key = key + POLY & 0xffffffff


## The original's checksum over these bytes. sum: value to go on from.
static func _checksum(b: PackedByteArray, sum := 0xffffffff) -> int:
	if not _table:
		for n in 256:
			var c := n << 24
			for i in 8:
				c = (c << 1 ^ (POLY if c >> 31 & 1 else 0)) & 0xffffffff
			_table.append(c)
	for x in b:
		sum = (sum << 8 & 0xffffffff) ^ _table[sum >> 24 ^ x]
	return sum


## Mark, version and checksum of the head are right.
static func _begins_well(b: PackedByteArray) -> bool:
	return b.decode_u32(0x40) == MARK and b.decode_u32(0x44) == 5 and _checksum(b.slice(0, 0x74)) ^ 0xffffffff == b.decode_u32(0x74)


## When it was saved.
static func _date(b: PackedByteArray) -> String:
	return "%04d-%02d-%02d %02d:%02d:%02d" % [b.decode_u16(0x4e), b[0x4d], b[0x4c], b[0x4b], b[0x4a], b[0x49]]


## What the list shows of it, as PortSave.head; the people are left alone, which is quicker.
static func head(path: String) -> Dictionary:
	var b := FileAccess.get_file_as_bytes(path)
	if b.size() != SIZE:
		return {}
	_plain(b, STRETCHES.slice(0, 2))
	if not _begins_well(b):
		return {}
	var party := range(5).map(func(i: int) -> int: return b.decode_u16(0x5c + 4 * i)).filter(func(n: int) -> bool: return n > 0)
	return {room = "%x" % (b.decode_u16(SAVED + 0x84a) & 0x3ff), date = _date(b), clock = b.decode_u32(SAVED + 8 + 4 * (b.decode_u32(SAVED) >> 29 & 1)), rounds = b.decode_u32(0x54) * 60, level = b[0x5b], party = party, bed = b.decode_u16(0x58), finished = b[0x5a] & 0x80 != 0}


## A table of data/, {} if it is not there.
static func _people(path: String) -> Dictionary:
	var all: Variant = JSON.parse_string(FileAccess.get_file_as_string(path)) if FileAccess.file_exists(path) else null
	return all if all is Dictionary else {}


## Shop_FillList and LeftItems_VisitPerson both test the two-bit field after the wear bit.
static func _marked(flags: int) -> bool:
	return (flags & 6) != 0


## Everything of it, or {} when it is damaged or none at all.
static func read(path: String, data: String) -> Dictionary:
	var b := FileAccess.get_file_as_bytes(path)
	if b.size() != SIZE:
		return {}
	_plain(b, STRETCHES)
	if not _begins_well(b):
		return {}
	if _checksum(b.slice(0x2b278, 0x2b298), _checksum(b.slice(0, 0x2b274))) ^ 0xffffffff != b.decode_u32(0x2b274):
		return {}
	var g := b.slice(SAVED, PEOPLE)
	var state := PortState.new()
	for n in 8192:
		state.flags[n] = g.decode_u32(0x10 + 4 * (n >> 5)) >> (n & 31) & 1
	for n in 256:
		state.vars[n] = g.decode_s32(0x410 + 4 * n)
	var which := g.decode_u32(0) >> 29 & 1                      # which of the two calendars counts
	state.clock = g.decode_u32(8 + 4 * which)
	state.clock_stands = g.decode_u32(0) >> (30 + which) & 1 == 0
	state.rounds = b.decode_u32(0x54) * 60
	state.leads = g.decode_u16(0x830)
	state.marked = 0                                     # bit 0 of an entry; the fifth cannot have the mark (Save_Apply)
	for i in 5:
		var who := g.decode_u16(0x834 + 4 * i)
		if who:
			state.party.append([who, g[0x836 + 4 * i] & 2 != 0])
			if g[0x836 + 4 * i] & 1:                      # Party_Join puts each into the first free place, so nobody stands behind an empty one
				state.marked = who if state.party.size() < 5 else 0
	state.after = [g.decode_u16(0x84c), g.decode_u16(0x84e) & 0x7fff]
	var plans := {}
	var book := {}
	var start := [_people(data.path_join("battle/persons.json")), _people(data.path_join("battle/rewards.json")).get("people", {})]
	for who in range(1, 305):
		var r := b.slice(PEOPLE + who * PERSON, PEOPLE + (who + 1) * PERSON)
		var has := {}
		var equipped := {}
		var lies := []                                       # place by place
		var on := {}
		var marks := {}                                      # bits 1-2: may be lost in a fight, and is not for sale
		var second := {}                                     # an ornament at the second of its two places (bit 7), after the others
		for o in range(0x84, PERSON, 4):                     # ten places for skills, a hundred for things
			var item := r.decode_u16(o)
			if item:
				has[item] = has.get(item, 0) + r[o + 2]
				var occurrence := lies.count(item)
				lies.append(item)
				if _marked(r[o + 3]):
					marks.get_or_add(item, []).append(occurrence)
				if r[o + 3] & 1:
					equipped.get_or_add(item, []).append(occurrence)
					var at := second if r[o + 3] & 0x80 else on
					at[item] = at.get(item, 0) + 1
		for item: int in second:
			on[item] = on.get(item, 0) + second[item]
		if has:
			state.things[who] = has
			state.lies[who] = lies
		if on:
			state.worn[who] = on
			state.worn_slots[who] = equipped
		if marks:
			state.marks[who] = marks
		var previous := r.decode_u16(0x72)
		if previous:
			state.previous_plans[who] = previous
		plans[str(who)] = [r.decode_u16(0x70), r[0x76], r.decode_u16(0x74), r[0x77]]
		book[who] = {
			0x06: r.decode_s32(0x5c), 0x09: r.decode_s16(0x7a), 0x0d: r[0x10] >> 4 & 1, 0x48: r[0x11] >> 3 & 3, 0x0f: r[0x7c], 0x10: r[0x7d], 0x11: r[0x7e],
			0x12: r[0x81], 0x13: r.decode_s32(0x60), 0x1d: r[0x82], 0x1e: r[0x83], 0x14: r[0x55], 0x0c: r[0x54], 0x43: r[0x25], 0x44: r.decode_s32(0x50),
			0x00: r.decode_s32(0), 0x01: r.decode_s32(4), 0x02: r.decode_s32(0xc),
		}
		for n: int in book[who].keys():                      # what is not noted counts as 0
			if not book[who][n]:
				book[who].erase(n)
		# A saved script override of ActorValue_IsWoman may also be zero.
		if (r[0x10] & 1) != PortPersonValues.woman(data, who):
			book[who][0x38] = r[0x10] & 1
		var own := {}
		for from: Dictionary in start:                       # what the game has of everybody beside that
			var first: Dictionary = from.get(str(who), {})
			for k: String in first:
				if first[k] is float:
					own[k] = int(first[k])
				elif k == "name":
					own[k] = first[k]
		if own:
			own.merge({hp = r.decode_s32(0), hp_most = r.decode_s32(4), hp_limit = r.decode_s32(0xc), atk = r.decode_s16(0x14), def = r.decode_s16(0x18), eva = r.decode_s16(0x1c), luk = r.decode_s16(0x20),
				level = r[0x25], experience = r.decode_s32(0x50), ability = r[0x58], ability_level = r[0x59], ability_points = r[0x5a], links = r[0x5b], volty = r[0x24],
					hp_bonus = 0, atk_bonus = 0, def_bonus = 0, eva_bonus = 0, luk_bonus = 0, money = r.decode_s32(0x5c), affection = r.decode_s16(0x7a), friend = r[0x10] >> 4 & 1, won_over = r[0x11] >> 3 & 3, group = r[0x55], ailment = r[0x54]}, true)
			state.records[who] = own
	for who: int in [1, state.leads] + state.party.map(func(x: Array) -> int: return x[0]):      # what they wear counts from the first moment on: the HP above are with it, the most HP without
		PortBonus.renew(state, data, who)
	var out := {}
	for name: String in PortSave._kept(state):
		out[name] = JSON.from_native(state.get(name))
	var turn := Quaternion(g.decode_float(0x820), g.decode_float(0x824), g.decode_float(0x828), g.decode_float(0x82c))
	var d := {
		format = PortSave.FORMAT, version = float(PortSave.VERSION), date = _date(b),
		room = "%x" % (g.decode_u16(0x84a) & 0x3ff), at = [g.decode_float(0x810), g.decode_float(0x814), g.decode_float(0x818)], heading = 2 * atan2(turn.y, turn.w),
		level = b[0x5b], music = [g.decode_s16(0x850), g.decode_u16(0x852)], state = out, plans = plans, book = JSON.from_native(book),
		days = JSON.from_native({last_fight = 0, fight_room = 0, back = -1, marks = {}}), original = path.get_file(),
	}
	return d
