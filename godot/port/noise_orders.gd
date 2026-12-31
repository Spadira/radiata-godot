class_name PortNoiseOrders
## Commands 75 (a noise begins) and 76 (noises end) for whatever is no script of a scene: the scripts beside the movements of fighters, and the figures of a fight.
## The number a noise is stopped by says whose it is, so both commands have to work it out in the same way (Cmd75_Sound, Cmd76_SoundStop).

const BESIDE := 0xe                # kind of every script beside a movement; its number is that of the movement, so all who make the same movement share it (Player_Next)
const OF_FIGURE := 2               # kind of a figure's own script
const SCRIPT := 1                  # whose noise: the script's
const ACTOR := 3                   # or the actor's


## The number a noise is stopped by. first: first word of command 75; who: actor below, copy in the upper half; kind, number: of the script.
static func mark_of(first: int, who: int, kind: int, number: int) -> int:
	var whose := first >> 21 & 7
	var of := (kind << 16 | number) if whose == SCRIPT else PortPeople._mark_of(who) if whose == ACTOR else 0
	return first >> 24 & 255 | whose << 28 | of << 8


## Command 75 for a figure: a noise of a set, at `place` (a function) or, if the order says so, from a side. bits, a: as in the script.
static func begin(sound: PortSound, bits: int, a: PackedInt64Array, who: int, kind: int, number: int, place: Callable) -> void:
	if a.size() < 3:
		return
	var here := bits >> 6 == 1
	var side := a[3] & 0xffff if not here and a.size() > 3 else 64
	var pitch := a[0] & 0xffff
	sound.noise(a[0] >> 16 & 31, a[1], a[2] & 0xffff, mark_of(a[0], who, kind, number), place if here else Callable(), side, pitch - 65536 if pitch > 32767 else pitch, a[2] >> 16 & 0xffff, who)


## Command 76: the noises of this script or actor fade. The first word holds the rounds that takes (lower half), the number to stop by (byte 2, counts only with bit 0 of the command)
## and whose noises are meant (byte 3: 2 its own, 1 those of the one in the next word, 0 everybody's).
## A slip of the original stays: with 1 and noises of scripts the number is lost, only number 0 is stopped then.
static func end(sound: PortSound, bits: int, a: PackedInt64Array, who: int, kind: int, number: int) -> void:
	if not a:
		return
	var whose := bits >> 4
	var fits := 255 if bits & 1 else 0
	var mark := a[0] >> 16 & 255
	var named := a[0] >> 24 & 3
	if named in [1, 2]:
		fits |= 0xfffff00
		if whose == SCRIPT:
			mark = (a[1] & 0xfffff) << 8 if named == 1 and a.size() > 1 else mark | (kind << 16 | number) << 8
		elif whose == ACTOR:
			mark |= PortPeople._mark_of(a[1] if named == 1 and a.size() > 1 else who) << 8
	sound.stop(whose, mark, fits, a[0] & 0xffff)
