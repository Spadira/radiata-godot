class_name PortFriendsPicture
extends PortPage
## The large picture of the book of friends, once everybody is a friend (FriendBook_ShowPicture, FriendPicture_Build). Yes or no leaves it.
## The book gets dark, the picture comes out of the dark, and the same back.

var darkens := 20.0                # rounds until it is dark
var clears := 15.0                 # rounds until it is bright again
var stage := 0                     # 0 the book darkens, 1 the picture comes, 2 it stands, 3 it darkens, 4 the book comes back
var dark := 0.0                    # how dark it is, 0 to 1


## It lies over the book, which is seen while it darkens.
func _init() -> void:
	small = true


## Only the time runs.
func _process(delta: float) -> void:
	super(delta)
	if stage == 2 or is_queued_for_deletion():
		return
	var out := stage in [0, 3]
	dark = move_toward(dark, float(out), delta * 60 / (darkens if out else clears))
	if not is_equal_approx(dark, float(out)):
		return
	stage += 1
	if stage == 5:
		close(null)


## Yes or no, as soon as the picture stands.
func act(what: String) -> void:
	if not picture:
		close(null)
	elif stage == 2 and what in ["yes", "no"]:
		stage = 3


## The page as the game draws it.
func _picture() -> PortLook:
	return PortLookFriendsPicture.new()
