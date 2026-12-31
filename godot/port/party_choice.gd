class_name PortPartyChoice
## Who comes along (window 13, "List of Friends"): the rules without the page. A draft of the party is changed; only `apply` makes it real.
## PartyList_Fill, _Sort, _IsIn, _CanLeave, _Replace, _HasChanged and _Apply of the game.

const PLACES := 4                  # the party has five, the page knows four; whoever is on the fifth (put there by the story) stays there
const NOBODY := 0                  # first line of the list: the place becomes free
enum {BY_LEVEL, BY_HP, BY_STRENGTH, BY_DEFENCE, BY_EVASION, BY_LUCK, BY_RACE, BY_NAME, ORDERS}  # +1168 of the page; ORDERS = how many there are
const FRIEND := 0x0d               # number of the value "is a friend now" (ActorValue_IsFriend)
const GROUP := 0x14                # and of the group he belongs to

static var _fixed := {}            # person -> [place by name, place within his group] (tools/export_friends.py)

var state: PortState
var data := ""                     # folder of the converted data
var draft: Array = []              # the new party: [person, must stay], at most PLACES
var friends: Array = []            # NOBODY and all friends, by number; `lines` has them in order
var lines: Array = []              # as the list shows them
var order := BY_LEVEL              # of the list


## The party as it is, and everybody who is a friend now. PartyList_Fill.
static func of(for_state: PortState, folder: String) -> PortPartyChoice:
	var c := PortPartyChoice.new()
	c.state = for_state
	c.data = folder
	c.draft = for_state.first_four().duplicate(true)
	c.friends = [NOBODY] + range(1, PortRecords.PEOPLE).filter(func(who: int) -> bool: return PortRecords.value(for_state, folder, who, FRIEND) != 0)
	c.sort(BY_LEVEL)
	return c


## Is he in the draft? PartyList_IsIn.
func is_in(who: int) -> bool:
	return who != NOBODY and draft.any(func(p: Array) -> bool: return p[0] == who)


## Who stands at place n of the draft (0 to 3), NOBODY = it is free.
func at(n: int) -> int:
	return draft[n][0] if n < draft.size() else NOBODY


## May this place be given to somebody else? Not the leader's, nor that of somebody the story keeps; a free one always. PartyList_CanLeave.
func can_leave(who: int) -> bool:
	if who == state.leads:
		return false
	if who == NOBODY:
		return draft.size() < PLACES
	return draft.any(func(p: Array) -> bool: return p[0] == who and not p[1])


## Puts one into the place of another. old NOBODY: at the end; comes NOBODY: the place is closed and the others move up. false = nothing was done. PartyList_Replace.
func replace(comes: int, old: int) -> bool:
	if comes == old or old == NOBODY and draft.size() >= PLACES:
		return false
	if old == NOBODY:
		draft.append([comes, false])
		return true
	for i in draft.size():
		if draft[i][0] == old and not draft[i][1]:
			if comes == NOBODY:
				draft.remove_at(i)
			else:
				draft[i] = [comes, false]
			return true
	return false


## Is the draft another party than the one there is? The order counts too. PartyList_HasChanged.
func changed() -> bool:
	return draft.map(func(p: Array) -> int: return p[0]) != state.first_four().map(func(p: Array) -> int: return p[0])


## Makes the draft real: first those leave who are not in it, then the new ones join, each with what he wears and can (PortDays.party), then the places are put in order.
## PartyList_Apply. HP, affection and plans are the business of the script that opened the window.
func apply(days: PortDays) -> void:
	var fifth := state.party.size() > state.first_four().size()
	for p: Array in state.first_four():
		if not is_in(p[0]):
			days.party(p[0], 0, true)
	for p: Array in draft:
		days.party(p[0], 1, p[1])                        # who is in it already is passed over
	var rest := state.party.filter(func(p: Array) -> bool: return not is_in(p[0]))
	state.party.assign(draft.map(func(p: Array) -> Array: return state.party[state.party.find_custom(func(q: Array) -> bool: return q[0] == p[0])].slice(0, 2)) + rest)
	if fifth and rest and draft.size() < PLACES:                  # he does not move up: the place in front of him stays free until somebody joins
		rest[0].resize(2)
		rest[0].append(PLACES)


## Orders the list: levels and values the largest first, race and name the smallest first; nobody stays in front. PartyList_Sort.
func sort(by: int) -> void:
	order = by
	var keys := friends.map(func(who: int) -> int: return _key(who, by))
	var down := by != BY_RACE and by != BY_NAME
	keys[0] = -1 if not down else 1 << 40
	lines = friends.duplicate()
	var gap := lines.size() / 2                          # the way of the original (SortKeys_Up, SortKeys_Down), so that equal ones stand as they do there
	while gap > 0:
		for i in range(gap, lines.size()):
			var j := i - gap
			while j >= 0 and (keys[j + gap] > keys[j] if down else keys[j + gap] < keys[j]):
				var k: int = keys[j]
				keys[j] = keys[j + gap]
				keys[j + gap] = k
				var who: int = lines[j]
				lines[j] = lines[j + gap]
				lines[j + gap] = who
				j -= gap
		gap /= 2


## By what somebody is ordered. The values are those with what he wears and his ability, also for those who are not in the party.
func _key(who: int, by: int) -> int:
	if who == NOBODY:
		return 0
	if by == BY_RACE or by == BY_NAME:
		if not _fixed:
			var path := data.path_join("scripts/friends_order.json")
			_fixed = JSON.parse_string(FileAccess.get_file_as_string(path)) if FileAccess.file_exists(path) else {none = []}
		var at_: Array = _fixed.get(str(who), [who, who])
		return int(at_[0]) if by == BY_NAME else PortRecords.value(state, data, who, GROUP) << 16 | int(at_[1])
	var v := PortMenu.values_of(state, data, who)
	if not v.record:
		return 0
	match by:
		BY_LEVEL: return int(v.record["level"])
		BY_HP: return v.most_hp()
		BY_STRENGTH: return v.attack
		BY_DEFENCE: return PortShopPage.worn_defence(v)
		BY_EVASION: return v.with_bonus("eva")
	return v.with_bonus("luk")
