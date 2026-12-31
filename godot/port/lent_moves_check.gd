extends SceneTree
## Do lent movements fit the body that gets them?  --headless -s port/lent_moves_check.gd
## Every mage with every spell he learns of somebody else: at each moment the face and the bones are as far from what they hang on as in his own stance, his feet are at the height
## of his own, and his arms do what those of the donor do.

const WHOLE := ["MorphObject", "LOOK", "Bip01 Head", "Bip01 L Forearm", "Bip01 R Forearm", "Bip01 L Hand", "Bip01 R Hand", "Bip01 L Calf", "Bip01 R Calf"]      # their places never move

var wrong := 0  # faults


## All pairs of a mage and a donor, one after the other.
func _initialize() -> void:
	var data := ProjectSettings.globalize_path("res://").path_join("../data").simplify_path()
	var sets: Dictionary = PortKnown.json(data.path_join("battle/sets.json"))
	var done := {}
	var pairs := 0
	for r: Array in PortSpellList.ROWS:
		var who: int = r[0]
		var donor: int = r[8]
		if who == donor or done.has([who, donor, r[9]]):
			continue
		done[[who, donor, r[9]]] = true
		var m := PortMoves.open(data, PortPeople.figure_of(data, who, 1))
		m.add(data, 0, "%d_3_%s" % [PortPeople.file_of(who), sets.get(str(who), {"1": 0}).keys()[0]])
		for n: String in sets.get(str(donor), {"1": 0}):
			if m.add(data, 40, "%d_3_%s" % [PortPeople.file_of(donor), n]) and m.has(40 * PortMoves.SET + r[9]):
				break
		if not m.has(40 * PortMoves.SET + r[9]):
			continue
		pairs += 1
		var lent: PortMoves.Move = m.moves[40 * PortMoves.SET + r[9]]
		m.moves[225] = PortLentMove.fit(lent, m.moves[1], m.moves[40 * PortMoves.SET + 1], m.node_names())
		m.begin(1)
		m.pose()
		var own := m.place.duplicate()
		var way := m.numbered(PortMoves.WAY)
		var disc := m.numbered(PortLentMove.DISC)
		var hips := m.numbered(PortLentMove.HIPS)
		var over: float = own[hips].y - own[disc].y if disc >= 0 else 0.0
		m.begin(225)
		m.pose()
		_tell("%d with %d of %d: as tall as he is" % [who, r[9], donor], absf(m.place[way].y - own[way].y) < 0.15 * absf(own[way].y))
		if disc >= 0:
			_tell("%d with %d of %d: on his disc, not in it: %.0f, in his stance %.0f" % [who, r[9], donor, m.place[hips].y - m.place[disc].y, over], absf(m.place[hips].y - m.place[disc].y - over) < 25)
		var off := {}
		var arm := m.numbered("Bip01 R UpperArm")
		for t in int(lent.length):
			m.step()
			m.pose()
			for n: String in WHOLE:
				var i := m.numbered(n)
				if i >= 0 and m.place[i].distance_to(own[i]) > 1:
					off[n] = maxf(off.get(n, 0.0), m.place[i].distance_to(own[i]))
			if m.time < lent.length and not m.turn[arm].is_equal_approx(lent.turns[arm].turn(m.time)):
				off["arm"] = m.time
		_tell("%d with %d of %d: nothing leaves its place, the arm does what it should %s" % [who, r[9], donor, off], off.is_empty())
	_tell("%d spells of others" % pairs, pairs > 50)
	print("lent_moves_check: %d WRONG" % wrong)
	quit()


## One thing that has to be so.
func _tell(what: String, right: bool) -> void:
	wrong += int(not right)
	if not right or what.ends_with("others"):
		print("right  " if right else "WRONG  ", what)
