extends SceneTree
## Hair and cloth against the original:  -s port/hair_check.gd -- RECORDING [PACE]
## RECORDING.json and .bin hold, for every round of the original, where each node of some figures was under its parent and in the room
## (made outside the repository from saved states). The figure's own bones are taken from there, the bones of hair and cloth are worked
## out by PortHair from the first round on, and compared: how far each is from the original's, in centimetres.
## "before" is the same without PortHair: those bones as the file has them. Ends with "N figures, N WRONG".
## If a figure has "plays" (for each round its set, movement, time and glide), how strictly the hair follows comes from data/moves_hair.json, as in the game,
## and is compared with the recorded value too. Otherwise the recorded one is taken.
## Where the original put a figure elsewhere in a round (the recording says so) the hair is shifted with it, as there.

const LIMIT := 1.0                 # mean distance in cm that still counts as the same

const NEAR := 0.002                # and how strictly it follows a movement: this far apart is still the same


## Works out the hair of every figure of the recording, round by round, and tells how far it is from the original's.
func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var data := ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	var head: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(args[0] + ".json"))
	var all := FileAccess.get_file_as_bytes(args[0] + ".bin").to_float32_array()
	var pace := float(args[1]) if args.size() > 1 else float(head["step"])
	var rounds := int(head["rounds"])
	var wrong := 0
	var spent := 0
	for f: Dictionary in head["figures"]:
		var m := PortMoves.open(data, f["name"])
		var h := m.hair
		if not h:
			print(f["name"], ": no hair")
			wrong += 1
			continue
		var n := int(f["nodes"])
		var from := int(f["at"])
		var rest_turn := m.turn.duplicate()
		var rest_place := m.place.duplicate()
		h.pace = pace
		h.damp = float(f["hairs"][0]["damp"])
		h._begun = true
		h._m = m
		for k in h.chains.size():
			var c := h.chains[k]
			var points: Array = f["hairs"][k]["points"]
			for i in points.size():
				var p: Array = points[i]
				c.at[i] = Vector3(p[0], p[1], p[2])
				c.was[i] = Vector3(p[3], p[4], p[5])
				c.speed[i] = Vector3(p[6], p[7], p[8])
				c.last[i] = Quaternion(p[9], p[10], p[11], p[12])
				c.normal[i] = Quaternion(p[13], p[14], p[15], p[16])
				c.goal[i] = Quaternion(p[17], p[18], p[19], p[20])
		var before := [0.0, 0.0]
		var after := [0.0, 0.0]
		var still := [0.0, 0.0, 0.0]
		var count := 0
		var asked := 0                                   # values of a movement for a hair, and how many are not the original's
		var other := 0
		var bones := {}
		for b: int in h._bones:
			bones[b] = true
		for r in range(1, rounds):
			var at := from + r * n * 22
			for i in n:
				var o := at + i * 10
				m.place[i] = Vector3(all[o], all[o + 1], all[o + 2])
				m.turn[i] = Quaternion(all[o + 3], all[o + 4], all[o + 5], all[o + 6])
				m.size[i] = Vector3(all[o + 7], all[o + 8], all[o + 9])
			for b: int in bones:
				m.turn[b] = rest_turn[b]
			var w := at + n * 10
			var root := Transform3D(Basis(Vector3(all[w], all[w + 4], all[w + 8]), Vector3(all[w + 1], all[w + 5], all[w + 9]), Vector3(all[w + 2], all[w + 6], all[w + 10])), Vector3(all[w + 3], all[w + 7], all[w + 11]))
			var kept := m.place.duplicate()
			for b: int in bones:                         # before: the bones of the hair as the file has them
				m.place[b] = rest_place[b]
			h._m = m                                     # give_back() has let go of them
			h._w[0] = root
			for i: int in h._needed:
				if i:
					h._w[i] = h._w[m.parent[i]] * Transform3D(Basis(m.turn[i].inverse()).scaled_local(m.size[i]), m.place[i])
			for b: int in bones:
				var d := h._w_of(b).origin.distance_to(Vector3(all[w + b * 12 + 3], all[w + b * 12 + 7], all[w + b * 12 + 11]))
				before[0] += d
				before[1] = maxf(before[1], d)
			m.place = kept
			if f.has("plays"):                           # the recording says what he plays: the port finds for itself how strictly the hair follows that
				for k in h.chains.size() if r == 1 else 0:
					h.chains[k].stiff = f["hairs"][k]["stiff"][0]    # what an earlier movement has left behind
				for k: int in _lead(m, data, f["plays"][r]):
					asked += 1
					other += 1 if absf(h.chains[k].stiff - f["hairs"][k]["stiff"][r]) > NEAR else 0
			for k in h.chains.size():                    # what the motion wants of a chain that follows it stands in the recording
				if not f.has("plays"):
					h.chains[k].stiff = f["hairs"][k]["stiff"][r]
				var goals: Array = f["hairs"][k]["goals"]
				if goals:
					for i in h.chains[k].bone.size():
						m.turn[h.chains[k].bone[i]] = Quaternion(goals[r][i * 4], goals[r][i * 4 + 1], goals[r][i * 4 + 2], goals[r][i * 4 + 3])
			if f.has("damps") and f["damps"][r] > h.damp:         # a script asked for calm hair again (command 3b)
				h.damp = f["damps"][r] + h.pace
			var by: Array = f["shifts"][r]               # the original put him elsewhere and took the hair along (Actor_SetPosition)
			if by[0] or by[1] or by[2]:
				h.shift(Vector3(by[0], by[1], by[2]))
			h._stood = Vector3.INF
			for node: int in h._bodies.keys() + h._walls.keys():     # bodies and walls stand where the original had them: some hang on bones that are placed by more than their parents
				var g := w + node * 12
				h.given[node] = Transform3D(Basis(Vector3(all[g], all[g + 4], all[g + 8]), Vector3(all[g + 1], all[g + 5], all[g + 9]), Vector3(all[g + 2], all[g + 6], all[g + 10])), Vector3(all[g + 3], all[g + 7], all[g + 11]))
			var t := Time.get_ticks_usec()
			if head["seconds"][r] > 0:                   # while the game stands still nothing hangs or swings
				h.step_at(m, root)
			spent += Time.get_ticks_usec() - t
			for b: int in bones:
				var d := h._w_of(b).origin.distance_to(Vector3(all[w + b * 12 + 3], all[w + b * 12 + 7], all[w + b * 12 + 11]))
				if head["seconds"][r] <= 0:              # a picture in which the fight stands still after a blow: counted apart
					still[0] += d
					still[1] = maxf(still[1], d)
					still[2] += 1
					continue
				after[0] += d
				after[1] = maxf(after[1], d)
				if d > float(args[2] if args.size() > 2 else "1e9"):
					print("  round %d bone %d: %.1f cm" % [r, b, d])
				count += 1
			h.give_back()
		if asked:
			print("%s: how strictly the hair follows, %d of %d not as the original%s" % [f["name"], other, asked, "  WRONG" if other else ""])
			wrong += 1 if other else 0
		var good: bool = after[0] / count <= LIMIT
		wrong += 0 if good else 1
		print("%s: %d bones, %d rounds; before mean %.2f worst %.2f cm; after mean %.2f worst %.2f cm%s%s" % [f["name"], bones.size(), rounds - 1, before[0] / count, before[1], after[0] / count, after[1],
				("; in %d pictures that stand still mean %.2f worst %.2f" % [still[2] / bones.size(), still[0] / still[2], still[1]]) if still[2] else "", "" if good else "  WRONG"])
	print("time for a figure and round: %.0f millionths of a second" % (spent / float(maxi(1, (rounds - 1) * head["figures"].size()))))
	print(preload("res://port/verdict.gd").line("hair_check", head["figures"].size(), wrong, "figures"))
	OS.kill(OS.get_process_id())


## What a movement says about the hair at this time, and which hairs it names: plays = [set, number, time, glide], as hair recordings with "plays" have it for each round.
func _lead(m: PortMoves, data: String, plays: Array) -> Array:
	if not plays[0]:
		return []
	var in_place := m.sets.values().find(plays[0])
	if in_place < 0:
		in_place = m.sets.size()
		if not m.add(data, in_place, plays[0]):
			return []
	else:
		in_place = m.sets.keys()[in_place]
	var number := in_place * PortMoves.SET + int(plays[1])
	if not m.moves.has(number):
		return []
	m._lead_hair(number, m.moves[number], plays[2], plays[3])
	return m.moves[number].leads.map(func(x: Array) -> int: return x[0])
