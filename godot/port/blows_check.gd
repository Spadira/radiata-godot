extends SceneTree
## Flights of the original (tools/blows_flights.py makes the list from recordings) against throw.gd: speed and place record by record.
## A record is two rounds of 1/60 s. A hit in the air or a new throw begins the comparison anew, since the push of a hit is not part of the flight.

## Behind "--": the list of flights; a second word prints every record that differs. Right is a height within 1 cm, a speed within 0.1 and the same part of the flight.
func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var flights: Array = JSON.parse_string(FileAccess.get_file_as_string(args[0]))
	var wrong := 0
	var all := 0
	var worst := 0.0
	var sum := 0.0
	var worst_speed := 0.0
	var bounce_sum := 0.0
	var bounce_n := 0
	var bounce_worst := 0.0
	for e: Dictionary in flights:
		var rows: Array = e.rows
		var t := PortThrow.new()
		var at := Vector3.ZERO
		var floor := float(rows[-1][5])
		var fresh := true
		var off_most := 0.0
		var side_most := 0.0
		for i in rows.size():
			var r: Array = rows[i]
			var v := Vector3(r[1], r[2], r[3])
			var place := Vector3(r[4], r[5], r[6])
			if not fresh:
				for half in 2:
					var way := t.step(floor - at.y)
					at += way
					at.y = minf(at.y, floor)
				var jump: bool = r[7] == 1 or (int(r[0]) == 2 and t.state != PortThrow.RISES) or (v - t.speed).length() > 3.0 and int(r[0]) != 0 and i < rows.size() - 1 and _turned(v, t.speed)
				if jump:
					fresh = true
				else:
					all += 1
					var d := absf(at.y - place.y)
					side_most = maxf(side_most, Vector2(at.x - place.x, at.z - place.z).length())
					var dv := (v - t.speed).length() if int(r[0]) != 0 else 0.0
					sum += d
					worst = maxf(worst, d)
					worst_speed = maxf(worst_speed, dv)
					off_most = maxf(off_most, maxf(d, dv))
					if int(r[0]) in [4, 5]:
						bounce_sum += d
						bounce_n += 1
						bounce_worst = maxf(bounce_worst, d)
					if d > 1.0 or dv > 0.1 or int(r[0]) != (0 if t.state == PortThrow.GROUND else t.state):
						wrong += 1
						if args.size() > 1:
							print("   record %d: state %d / %d, speed %s / %s, height %.2f / %.2f" % [e.first + i, r[0], t.state, v, t.speed, place.y, at.y])
			if fresh:
				fresh = false
				t = PortThrow.new()
				t.weight = e.weight
				t.drag = e.drag
				t.speed = v
				t.state = int(r[0])
				t.bounces = int(r[8]) >> 1 & 1 == 1
				at = place
		print("%s %s from %d: %d records, height and speed worst %.2f, along the ground %.2f%s" % [e.file, e.who, e.first, rows.size(), off_most, side_most, " (a wall or somebody in the way)" if side_most > 2 else ""])
	print("flights %d; height mean %.3f worst %.2f; in the bounce mean %.3f worst %.2f (%d); speed worst %.3f" % [flights.size(), sum / maxi(all, 1), worst, bounce_sum / maxi(bounce_n, 1), bounce_worst, bounce_n, worst_speed])
	print(preload("res://port/verdict.gd").line("blows_check", all, wrong, "records"))
	OS.kill(OS.get_process_id())


## The direction along the ground is another, to whichever side: a hit in the air.
func _turned(a: Vector3, b: Vector3) -> bool:
	return absf(Vector2(a.x, a.z).angle_to(Vector2(b.x, b.z))) > 0.2 or Vector2(a.x, a.z).length() > Vector2(b.x, b.z).length() * 1.3
