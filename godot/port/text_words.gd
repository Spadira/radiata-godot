class_name PortTextWords
## Words that are put into a text when its page is opened: the name of a person or thing, or a number (text command 15.6, MessageCmd_Insert, Message_GetName).
## The exporter leaves them in the text as {what n}. Low byte of what: 0 person, 1 number, 2 thing.
## High byte: for names 1 = n is a variable of the game that holds the number, 0 = n is the number itself; for a number (always out of variable n) how many places it takes at least, filled up with blanks.

const PERSON := 0                  # low bytes of `what`
const NUMBER := 1
const THING := 2
const MOST := 32                   # letters that are put in at most
const FIRST_SIGN := 0xe000         # a sign of a button is one letter of its own in the texts, from here on
const BUTTONS := ["circle", "cross", "square", "triangle", "R1", "R2", "L1", "L2"]      # in the order of the third set of letters
const BUTTON := " button"          # behind a sign,
const KEY := " key"                # and what the keyboard has
## The lesson about links speaks of the direction buttons, which walk on the keyboard: there a key of its own opens the links (%). Words of the original -> ours.
const BY_KEYS := {"directions on the directional button": "four directions", "the direction\nbutton to bring up the": "% to bring up\nthe", "your directional button": "the four directions",
		"Press the directional button again": "Then press a direction", "Use the directional\nbutton": "Press % and a\ndirection"}


## The page with its words put in. variable, person, thing: Callables that give the value of a variable (int) and the name for a number (String).
## A page without such words comes back as it is; else a copy, whose waits, faces and times are moved behind what has grown.
static func fill(page: Dictionary, variable: Callable, person: Callable, thing: Callable) -> Dictionary:
	var text: String = page["text"]
	if not "{" in text:
		return page
	var out := page.duplicate(true)
	var at := text.find("{")
	while at >= 0:
		var end := text.find("}", at)
		var two := text.substr(at + 1, end - at - 1).split(" ") if end > 0 else PackedStringArray()
		if two.size() != 2 or not two[0].is_valid_int() or not two[1].is_valid_int():
			# Preserve literal braces and always advance past malformed tokens.
			at = text.find("{", at + 1)
			continue
		var what := int(two[0])
		var limit := MOST
		# Message_GetName reads fixed-size tables. Keep room for longer mod names.
		if Mods.content.layers.is_empty() and Mods.content.guests.is_empty() and Mods.content.dialogues.is_empty():
			match what & 255:
				PERSON: limit = 16
				THING: limit = 21
		var word := _word(what, int(two[1]), variable, person, thing).left(limit)
		text = text.substr(0, at) + word + text.substr(end + 1)
		_move(out, at, word.length() - (end + 1 - at))
		at = text.find("{", at + word.length())
	out["text"] = text
	return out


## One such word.
static func _word(what: int, n: int, variable: Callable, person: Callable, thing: Callable) -> String:
	var more := what >> 8
	match what & 255:
		PERSON: return person.call(variable.call(n) if more else n)
		NUMBER: return str(int(variable.call(n))).lpad(more, " ")
		THING: return thing.call(variable.call(n) if more else n)
	return ""


## Everything of the page that comes behind so many letters stands `by` letters further on: waits, times of letters, faces.
static func _move(page: Dictionary, behind: int, by: int) -> void:
	for list: Array in [page.get("rests", []), page.get("pace", []), page.get("looks", [])]:
		for x: Array in list:
			if x[0] > behind:
				x[0] += by
	for f: Array in page.get("faces", []):
		if f.size() > 2 and f[2] > behind:
			f[2] += by


## The button a letter stands for, "" = it is a usual letter.
static func button(letter: String) -> String:
	var n := letter.unicode_at(0) - FIRST_SIGN
	return BUTTONS[n] if n >= 0 and n < BUTTONS.size() else ""


## Does the text say something else for a controller than for the keyboard?
static func has_signs(text: String) -> bool:
	for l in text:
		if button(l):
			return true
	return BY_KEYS.keys().any(func(x: String) -> bool: return x in text)


## The text as it is written: each sign as the name of that button on what the player has in hand. On the keyboard it is a key, and links are opened with another one.
static func named(text: String, by_pad: bool) -> String:
	return _written(text, 0, by_pad)[0] if has_signs(text) else text


## So many letters of the text are written: how many that are with the names in it. A name comes all at once, for the original counts one letter.
static func letters_named(text: String, many: int, by_pad: bool) -> int:
	return _written(text, many, by_pad)[1] if has_signs(text) else many


## [the text as it is written, how many of its letters are seen once so many of the original's are]
static func _written(text: String, many: int, by_pad: bool) -> Array:
	var out := ""
	var seen := 0
	var i := 0
	while i < text.length():
		var took := 1                                    # letters of the original
		var word := text[i]                              # and what stands in their place
		if button(word):
			word = PortControls.short(button(word), by_pad)
		elif not by_pad:
			if i and button(text[i - 1]) and text.substr(i, BUTTON.length()) == BUTTON:
				took = BUTTON.length()
				word = KEY
			for x: String in BY_KEYS:
				if text.substr(i, x.length()) == x:
					took = x.length()
					word = BY_KEYS[x].replace("%", PortControls.short("link", false))
		seen += word.length() if i + took <= many else mini(maxi(many - i, 0), word.length())
		out += word
		i += took
	return [out, seen]
