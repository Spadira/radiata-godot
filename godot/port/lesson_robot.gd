class_name PortLessonRobot
extends RefCounted
## For tests: goes through the lessons of the story with the buttons a player has. Only whom he aims at is set, not walked for.

const HERB := 823  # thing used in the lesson about things
const DUMMY := 1139  # figure that is struck in the lesson

var topics: Array = []             # what to ask for, one after the other; then the way out
var _was := false  # a page of text was up in the round before
var _asked := ""  # the question it has answered last, while that one stays up; the first press may only end the writing of it


## Once per round, before the round of the field.
func step(field: PortField, i: int) -> void:
	field.hand_guards = false
	field.hand_volty = false
	var fight := field.fight
	var beside := field.fight_scene
	if not fight or not beside or not beside.number_of in PortFightScene.LESSONS:
		return
	var m := field.people.message
	if m.up:
		if i % 20 == 19:
			field._on = true
			if m._choices() and m._pages[m._page]["text"] != _asked:
				_asked = m._pages[m._page]["text"]
				_answer(m)
		return
	_asked = ""
	if fight.forbidden == 0xffff:
		if field.page:
			field.page.close(null)
		return
	var me := fight.led.actor as PortFighter
	var dummy := _find(fight, DUMMY, 100)
	if not dummy:
		dummy = _find(fight, DUMMY, 0)
	var at: PortScripts.Run = null
	for r in beside.scripts.runs:
		if r.number > 1:
			at = r
	if not at:
		return
	if beside.number_of == 7 and at.number == 2:
		_link(field, i, dummy)
	elif beside.number_of == 5 and at.number == 3:
		if at.pc < 230:                                  # guard, and no more
			field.hand_guards = true
		elif me._guarded > 0:
			fight.strike = i % 3 == 0
		else:
			field.hand_guards = not me.plan and not me.striking
	elif not fight.forbidden & 0x200 and at.number == (3 if beside.number_of == 6 else 5):
		if beside.number_of == 6:
			me.target = dummy
		_menu(field, i)
	elif dummy and not (at.number == 4 and beside.value(1, 0x46) != 1):
		me.target = dummy
		me.holds = true
		if not fight.forbidden & 1:
			fight.strike = i % 12 == 0
		elif not fight.forbidden & 2:
			field.hand_volty = i % 40 < 3


## The lesson about links: puts the first four on the buttons, as the page of the menu would, begins one after another, and strikes the figure for practice.
func _link(field: PortField, i: int, dummy: PortFighter) -> void:
	var fight := field.fight
	var me := fight.led.actor as PortFighter
	for button in 4:
		if PortLinksPage.on_button(field.state, button) == 0:
			var known := PortLinksPage.known(field.state)
			if button < known.size():
				field.state.set_flag(PortLinksPage.CROSS + 8 * button, 7, known[button])
	if fight.forbidden & 0x800 == 0 and field.link_choice and i % 20 == 0 and not me.link and field.link_choice.may_open():
		field.link_choice.choose(i / 20 % 4)
	if dummy:
		me.target = dummy
		me.holds = true
		if not fight.forbidden & 1 and me.link and me.link.taken_in:      # who strikes without a link is scolded
			fight.strike = i % 12 == 0


## Chooses an answer: the next topic that is wanted, else the last line, which ends the lesson; Yes to everything else.
func _answer(m: PortMessage) -> void:
	var said: String = m._pages[m._page]["text"]
	var rows := m._choices()
	if rows > 2 or "What do" in said or "Next is" in said:
		m._choice = topics.pop_front() if topics else rows
	else:
		m._choice = 1


## The fighter with that number and copy who is to be seen, null = none.
func _find(fight: PortFight, who: int, copy: int) -> PortFighter:
	for f in fight.fighters:
		if f.id == who and f.copy == copy and f.actor.shown:
			return f.actor
	return null


## Uses the menu of the fight as a player would, one step every ten rounds: a herb in the first lesson, a command to Jarvis in the second.
func _menu(field: PortField, i: int) -> void:
	if i % 10:
		return
	var page := field.page as PortFightMenu
	if not page:
		if (field.fight.led.actor as PortFighter).orders.giving == -1 and field.fight_scene.value(20, 0x46) != PortOrders.ATTACK_ENEMY and PortFightMenu.may_open(field):
			field._show_page(PortFightMenu.open(field))
		return
	var wants: Variant
	match page.step:
		PortFightMenu.TO_WHOM:
			if field.fight_scene.number_of == 5:
				page.act("right")
				return
			wants = _find(field.fight, 20, 0)
		PortFightMenu.WHICH_COMMAND: wants = PortOrders.ATTACK_ENEMY
		PortFightMenu.WHICH_THING: wants = HERB
		PortFightMenu.USE_ON: wants = field.fight.led.actor
	page.list.at = maxi(page._of_line.find(wants), 0)
	page.act("yes")
