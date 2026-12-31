class_name PortPageNames
## Whose name stands over a page of speech when it is not simply the speaker's: "Lucian", "Trio", three question marks, or none (MessageCmd_Plate).
## data/scripts/plates.json is made by tools/export_plates.py; without it every page has the name of who speaks.


## Writes the names into texts just read. file: where they lie below data. texts: what was in it; a page gets "name", a text or the number of a speaker of its line. Gives the texts back.
static func put(data: String, file: String, texts: Dictionary) -> Dictionary:
	var all: Dictionary = PortKnown.json(data.path_join("scripts/plates.json"))
	for p: Array in all.get(file, []):
		var at: Variant = texts
		for key: String in p.slice(0, -2):                # script or plan, "text", line
			at = at.get(key, {}) if at is Dictionary else {}
		if at is Array and at.size() > 1 and int(p[-2]) < at[1].size():
			at[1][int(p[-2])]["name"] = p[-1]
	return texts
