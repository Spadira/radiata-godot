class_name PortQuestion
extends PortPage
## A short question or a note over the page. The answer is the number of the line, -1 = left.


const WIDE := 46                   # letters in a line of a note of our own; what the game says is shorter

var text := ""  # what is asked
var style := "menu"                # how it looks, see PortLookAsk
var silent := -1                   # the answer without a noise of its own, because what follows it makes one
var stays := Callable()            # called with the line instead of closing: the box stands on below what it opens
var beside := false                # stands where the game has it, not in the middle


## answers: words, or [word, "", can be chosen].
static func ask(text: String, answers: Array, at := 0, style := "menu", beside := false) -> PortQuestion:
	var q := PortQuestion.new()
	q.text = folded(text)
	q.style = style
	q.beside = beside
	q.small = true
	q.list = Rows.new(answers.size(), 240)
	q.list.ring = false                                  # the answers stop at both ends (BoxAsk_FillEntries, ShopSure_Enter, SaveAsk_FillEntries)
	var about := words(q.text, 22)
	about.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	q.list.fill(answers.map(func(a: Variant) -> Array: return a if a is Array else [a, "", true]), at)
	q.ground(box(column([about, q.list], 14), 0.97), 0.45)
	return q


## Long lines go on in the next one, broken between words.
static func folded(said: String) -> String:
	var out := PackedStringArray()
	for line in said.split("\n"):
		var now := ""
		for word in line.split(" ") if line.length() > WIDE else PackedStringArray([line]):
			if now and now.length() + 1 + word.length() > WIDE:
				out.append(now)
				now = ""
			now = now + " " + word if now else word
		out.append(now)
	return "\n".join(out)


## Only up and down lead from answer to answer; the shoulder buttons and square do nothing (ShopSure_Enter, ShopSure_Button).
func act(what: String) -> void:
	if above or not what in ["L1", "R1", "page up", "page down"]:
		super(what)


## The noise of the answer; -1 = none.
func _noise_of_yes() -> int:
	return -1 if list.at == silent else super()


## Closes with the line, unless it stays.
func _chosen(n: int) -> void:
	if stays.is_valid():
		stays.call(n)
	else:
		close(n)


## Closes with -1.
func _left() -> void:
	close(-1)


## The paper with the face.
func _picture() -> PortLook:
	return PortLookAsk.new()
