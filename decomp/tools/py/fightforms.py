"""fightforms.py ISO OUT.csv | -where FORM ISO -- every form that the scripts and records of the fights use, with its meaning and how often (docs/fight-forms.csv); the story scripts are in scriptforms.py.
OUT.csv gets one row for each form. FORM is one of the column `form`, in quotes, with its kind in front where several kinds share it: -where "battle question 16" ISO. Reads only; docs/things.csv says which things can be had.
Kinds: what a battle script asks, orders, looks for and waits for; the commands of the scripts beside the motions of a fight (`motion ...`) and of the scripts that belong to a figure, helper or fighter
himself (`own ...`: the scripts of missiles, and set 20 of everybody else), written as in script-forms.csv; the attack records of file 183; what brings which effect; how a fight ends; the words of the orders 16 and 17.
`uses` is what can happen in fights that an order of the game brings about: the persons and creatures named in a command 17 that can be reached, the companions, and the figures that their scripts make.
Their battle scripts are those the orders name (the usual one is 1), from their own files and from the bundles such an order loads. `other` is all the rest: people without a fight, scripts, commands and orders nothing leads to,
rooms of the developers, things nobody can have. `scripts` says in how many scripts (or people, records, orders, things) the uses stand. Every different script counts once, however many people have it.
Forms the program knows and nobody uses have 0. One place can stand in several rows: a question is also an instruction and names somebody.
Whether a figure strikes is read in the order of the script, not along its jumps.
No row says it: every fight also ends when the player's own fighter is defeated; the program does that by itself.
What this test cannot know: which weapon, look or variant a person really has in a fight (all his sets count), whether a condition ever holds, whether a player ever meets an order. The motions that ten bundles nobody orders hold in another make
are left out. The sort of an attack that is handed on in a variable is the one set last before the change of state. What the program does by itself, without script or record, is only named under `effect from a link`."""
import collections, csv, hashlib, multiprocessing, os, re, struct, sys
import battlescript, disc, scriptforms, storyscript

SHARES, PROCESSES, TOLD = 48, 6, '; see script-forms.csv'
S = struct.unpack_from
EVERYBODY = [n for a, b in ((1, 304), (1001, 1176), (4001, 4299)) for n in range(a, b + 1)]
HELPERS = {4043, 4134, 4234, 4237, 4238, 4136, 4050}              # made by the program itself: commands, links, what leaps and explodes in the Kamikaze Link
THINGS = os.path.join(os.path.dirname(os.path.abspath(scriptforms.__file__)), '..', '..', 'docs', 'things.csv')

# ---- Battle scripts. "He" is the fighter whose script runs.
ORDERS = {
    0x0000: 'The block is over', 0x0001: 'He leaves the state, stops walking and turning, and his script starts again; an attack that runs goes on', 0x0002: 'Goes on to the next step of the state', 0x0003: 'Goes to a certain step of the state', 0x0004: 'Goes to a certain mode and state, often of the same mode, at its first step', 0x0005: 'Changes to a mode and state that are worked out',
    0x0006: 'Gives a random number from the lower limit up to the upper one, the upper one not included', 0x0007: 'Gives one of the 256 counters of the saved game', 0x0008: 'Gives a flag of the story', 0x0009: 'Gives the number of the scene of the fight', 0x000a: 'Gives how long the fight has lasted', 0x000b: 'Gives how long the script has run', 0x000c: 'Gives day and time of the game',
    0x000d: 'Says which script of this person is loaded; only for a script that does nothing but choose', 0x000e: 'Asks whether the script is in a certain mode, state and step', 0x000f: 'Lets parts of the script rest for a time', 0x0010: 'Puts the values of the event aside (only two of them survive)', 0x0011: 'Brings the values of the event back (only two of them whole)',
    0x0012: 'Chooses one of the tables of variables that his whole side shares', 0x0013: 'Asks which sort of attack fits, without attacking', 0x0014: 'Gives the mode that belongs to an order of his leader', 0x0015: 'He, a leader, runs his block for choosing a command', 0x0016: 'He, a leader, runs his block for choosing a link',
    0x1000: 'Sets a variable or one bit of it', 0x1001: 'Adds to a variable', 0x1002: 'Takes away from a variable', 0x1003: 'Multiplies a variable', 0x1004: 'Divides a variable', 0x1005: 'Keeps only the bits that both sides have', 0x1006: 'Joins the bits of both sides', 0x1007: 'Compares a variable with a value and keeps the answer',
    0x1008: 'Sets the point for walking by three numbers', 0x1009: 'Jumps when a value is, or is not, 0', 0x100a: 'Gives a number without its sign', 0x100b: 'Gives the angle between two directions',
    0x2000: 'He stops walking and turning', 0x2001: 'He walks to somebody', 0x2002: 'He walks to a place', 0x2003: 'He walks along the way that was prepared', 0x2004: 'He walks in a direction of the room', 0x2005: 'He attacks his target', 0x2006: 'He turns to somebody or to an angle', 0x2007: 'He stops and rests',
    0x2008: 'He gets up when he lies', 0x2009: 'He dodges', 0x200a: 'He lets himself fall down', 0x200b: 'He takes somebody as his target, or drops it', 0x200c: 'Gives the target of a fighter', 0x200d: 'He remembers somebody', 0x200e: 'Gives the one whom another fighter remembers', 0x200f: 'He begins or stops to guard',
    0x2010: 'Asks whether he wants to guard', 0x2011: 'Does nothing', 0x2012: 'Does nothing', 0x2013: 'Sets the point for walking near somebody', 0x2014: 'Gives the direction somebody looks', 0x2015: 'Asks what a fighter is doing', 0x2016: 'Asks one question about a fighter', 0x2017: 'Asks one question about all in the list and gives the average',
    0x2018: 'Asks for the side of a fighter, whether he leads and how many are on it', 0x2019: 'Asks for the last attack of a fighter, also one that met nobody', 0x201a: 'Asks for the last hit a fighter took', 0x201b: 'Gives the distance to somebody, from body to body', 0x201c: 'Gives the direction in which somebody stands', 0x201d: 'Gives how far he must turn to face somebody',
    0x201e: 'Gives how far he must turn to show somebody his back', 0x201f: 'Looks for fighters, or narrows and sorts the list', 0x2020: 'Asks which order of the leader a fighter has', 0x2021: 'He, a leader, gives a command', 0x2022: 'He says that an order of his leader is carried out', 0x2023: 'He, a leader, wants a link or ends it',
    0x2024: 'Sets how high he flies', 0x2025: 'Keeps a number that nothing reads', 0x2026: 'He begins to watch for something by himself, or forgets all watches', 0x2027: 'Asks whether what he watches for is so', 0x2028: 'He marks the time, as bait does', 0x2029: 'Raises the chance that his next blow follows; a smaller number than the one at hand changes nothing', 0x202a: 'Chooses the level of his big spell',
    0x202b: 'Gives a fighter HP in percent of the most', 0x202c: 'Sets how close counts as arrived when he walks', 0x202d: "Heals a fighter's ailment", 0x3000: 'Sets the point for walking to a place of the room', 0x3001: 'Asks whether he has room at the point', 0x3002: 'Gives the number of the room', 0x3003: 'Gives distance and direction of the nearest wall or edge',
    0xe000: 'Does nothing', 0xe001: 'Asks whether two are the same fighter', 0xe002: 'Asks whether two are on the same side'}
CHANGES = range(1, 6)
QUESTIONS = {
    0: 'HP of the fighter in percent of the most; never 0 while he lives', 1: 'Number of the person and which copy he is', 2: 'The ailment of the fighter, as a bit', 3: 'His volty gauge in percent, 0 while no volty blast could begin', 4: 'His volty gauge in points', 5: 'What his running attack has done so far: 0 met nobody, 1 was guarded, 2 broke the guard, 3 hit, 4 threw or knocked down, 5 defeated',
    6: 'Whether he has only blows, only shots, both or neither; a miracle that attacks counts as a shot', 7: 'Whether he has an attack of kind 4, 5 or 10', 8: 'Whether he may give a command now', 9: 'Whether he may begin a link and none runs', 10: 'Whether he has a miracle that attacks and may use it now', 11: 'Whether he may guard', 12: 'Whether he has something that gives HP',
    13: 'Which ailments he can cure', 14: 'Whether he has something that gives HP to others', 15: 'Which ailments of others he can cure', 16: 'Something of its own for three persons: 159 prepares the way round the room (places 160 to 179) that he then walks along, 1005 asks whether the one the player leads can carry one more of thing 865, 1089 whether half his HP are gone (his own script then lays motion 3 over his motion)', 17: 'How long he has been lying',
    18: 'Whether he is walking', 19: 'Whether he is more than 10 away from the height he should fly at', 20: 'How long ago the asker last ran his block for choosing a command', 21: 'How many blows of the combo he has made', 22: 'His percent for guarding after so many hits taken in a row, 0 when he cannot guard; when he leads a link the hits of all members are added',
    23: 'His percent by the hits taken in a row, those of his whole link when he leads one, for the dice of the script', 24: 'His percent by the hits guarded in a row, those of his whole link when he leads one, for the dice of the script', 25: 'Whether he is giving a command', 26: 'His place in the room as the order of the fight gave it', 27: 'Which link he leads, 0 for none', 28: 'How long that link has run', 29: 'The direction away from the places of the others in his link'}
EVENTS = {'every picture': 'Runs every picture, last of all', 'start': 'Runs when the script starts and whenever it starts again', 'once': 'Runs once, right after the script was loaded', 'target lost': 'Runs when his target is lost, was changed by somebody else or cannot be fought now', 'order': 'Runs when the order of his leader has changed',
          'other motions': 'Runs when he has changed to his other set of motions', 'lying': 'Runs every picture while he lies', 'unused': 'Never runs: the program does not know this place', 'hit': 'Runs when he was hit, for the leader of a link also when another member was', 'choose command': 'Runs when his script asks him, a leader, for a command',
          'choose link': 'Runs when his script asks him, a leader, for a link', 'mode entry': 'Runs when he comes into the mode, but not when his script started again and he is back in the same one', 'mode picture': 'Runs every picture while he is in the mode', 'state entry': 'Runs when he comes into the state', 'state picture': 'Runs every picture while he is in the state', 'state leave': 'Runs when he leaves the state', 'step': 'One step of a state: runs every picture until the next one is chosen'}
HEADS = (0x10, 'every picture'), (0x14, 'start'), (0x18, 'once'), (0x1c, 'target lost'), (0x20, 'order'), (0x24, 'other motions'), (0x28, 'lying'), (0x2c, 'unused'), (0x30, 'hit'), (0x34, 'choose command'), (0x38, 'choose link')
SEARCHES = {0: ('nearest', 'The nearest first'), 1: ('hp percent', 'Those with the lowest HP in percent first'), 2: ('ailment', 'Only those with certain ailments, the worst first'), 3: ('mixed', 'All, in random order'), 4: ('defence', 'Those with the highest defence first'), 5: ('person', 'Sorted by the number of the person'), 6: ('nearest', 'The nearest first, the same as 0'),
            7: ('hp', 'Those with the lowest HP first'), 10: ('one person', 'Only one certain person, or one copy of him'), 11: ('aims at him', 'Only those who aim at the one it is seen from'), 13: ('friends', 'Only his own side without himself'), 14: ('own side', 'Only his own side with himself'), 15: ('enemies', 'Only those of other sides'),
            16: ('least aimed at', 'Only those whom the fewest aim at'), 17: ('has order', 'Only those who have a certain order of their leader'), 18: ('free to act', 'Only those who are not confused, frozen, petrified or defeated'), 19: ('watches for', 'Only those who watch for a certain thing'), 20: ('can help', 'Meant: only those who can help the one it is seen from. By a slip the number of his ailment is tested against bits, so wrong ones stay in the list too'),
            21: ('player', 'Only the one whom the player leads'), 22: ('direction', 'Only those in a certain direction, counted from where he looks; half of the given angle lies to each side of it'), 23: ('in a link', 'Only those who are in a link'), 24: ('model', 'Only those with a certain look (kind of model)')}
SEARCH_BITS = {1: 'Goes on with the list of the last search instead of all fighters', 2: 'Turned round: keeps the others, or sorts the other way; searches 3, 16 and 20 take no notice of it', 4: 'Seen from the fighter in event0 instead of himself', 8: 'Those who lie or hold somebody count too'}
SORTS = {100: 'Any one of his blows', 101: 'Any one of his shots', 102: 'His first move that helps', 103: 'Any one of his attacks of kind 4, 5 or 10', 104: 'Any one of his miracles that attack', 105: 'His first miracle that helps', 106: 'His volty blast', 107: 'The motion of being thrown out of his guard',
         108: 'Any one of his blows and shots', 200: 'What cures the ailment of the one he remembers; nothing when that one has none', 201: 'What gives HP to the one he remembers'}
WHOM = {'0': 'The fighter of the leader of the party', '-1': 'Nobody', '-2': 'He himself', '-3': 'His target', '-4': 'The one he remembers', '-5': 'Another leader of his own side', 'person': 'One person by number', 'event': 'Whoever stands in a variable of the event, as the one who struck him', 'r': 'Whoever the last answer named', 'kept': 'Whoever he keeps in a variable for sums'}
NAMES_OF = {0x2001: (3,), 0x2006: (1,), 0x200b: (0,), 0x200c: (0,), 0x200d: (0,), 0x200e: (0,), 0x2013: (0,), 0x2014: (0,), 0x2015: (0,), 0x2016: (1,), 0x2018: (0,), 0x2019: (0,), 0x201a: (0,), 0x201b: (0,), 0x201c: (0,), 0x201d: (0,), 0x201e: (0,), 0x2020: (0,), 0x2021: (1, 2), 0x202b: (1,), 0x202d: (0,), 0xe001: (0, 1), 0xe002: (0, 1)}
WATCHES = {'0': ('forget', 'He forgets everything he watches for'), '1': ('from behind', 'He watches for a hit from behind; by a slip of the program it never comes true'), '2': ('near enemy', 'He watches for a hit by an enemy who stands near, with so many enemies near; by a slip of the program it never comes true'), '3': ('side falls', 'He watches for so many of his side having fallen'), '4': ('bait', 'He watches for an enemy who marks the time, as bait does'),
           'then 0': ('nothing', 'When it comes true nothing happens by itself'), 'then 1': ('confuse', 'When it comes true he confuses himself, at 30 percent HP or less'), 'then 2': ('bind', 'When it comes true he binds himself, at 30 percent HP or less'), 'then 3': ('start again', 'When it comes true his script starts again')}
WALKS = {'way': 'The way he walks, a number that nothing reads', '0': 'He walks straight on, round nobody and nothing', '& 1': 'He goes round other fighters', '& 2': 'He goes round walls', '& 8': 'Of the fighters he goes round enemies only; without & 1 it does nothing'}
WALK_BITS = {0x2001: 4, 0x2002: 4, 0x2003: 2, 0x2004: 3}
VARIABLES = {'own': 'One of twelve variables of the script, kept as long as it runs', 'state': 'One of eight variables that a change of the mode clears', 'timer': 'The timer, which counts down by itself', 'shared': 'One of eight variables his whole side shares', 'event': 'A value that an event brought, or free for use', 'r': 'An answer of the last instruction', 'kept': 'A variable for sums and comparisons'}
COMMANDS = {1: 'Attack Enemy', 2: 'Cure Friend', 3: 'Backup', 4: 'Be Bait', 5: 'Back Away', 6: 'Play Dead', 7: 'Go Nuts', 8: 'Use Volty', 9: 'Everyone Go Nuts', 13: 'Power Injection', 15: 'Fast Speed', 16: 'Endurance', 18: 'Last Resort', 20: "Heaven's Gate", 21: 'Circle Song', 22: 'Life Song', 23: 'Black Magic Song',
            24: 'Toadstool Song', 25: 'Mint Song', 26: 'Crush Song', 27: 'Goblin Song', 29: 'Earthquake', 30: 'Stop'}
LINKS = {0: 'none', 1: 'Wave', 2: 'Box', 3: 'Line', 4: 'Guard', 5: 'Circle', 6: 'Wide', 7: 'Arrow', 8: 'Kamikaze', 9: 'Square', 10: 'Attack'}

# ---- Marks a script sets on an actor in a fight
BODY = {0: ('bumps into others', 'no longer bumps into others'), 1: ('is held by the ground', 'is no longer held by the ground'), 2: ('is held by walls', 'goes through walls'), 3: ('starts events', 'no longer starts events'), 4: ('goes through doors', 'no longer goes through doors'), 6: ('can be kicked', 'cannot be kicked'), 8: ('slides along walls', 'no longer slides along walls'),
        **{12 + n: ('finds ground piece %d switched on for him alone' % (90 + n), 'no longer finds ground piece %d switched on for him alone' % (90 + n)) for n in range(4)},
        16: ('can be touched by missiles', 'can no longer be touched by missiles'), 22: ('begins to strike with the first striking part of its figure', 'no longer strikes with the first striking part of its figure'), 23: ('begins to strike with the other striking part of its figure', 'no longer strikes with the other striking part of its figure')}
MARKS = {7: 'The foot of his kick is out', 8: 'Nobody can talk to him', 9: 'Nobody can kick him', 12: 'Hits pass through him'}
PARTS = ('brain', 'figure', 'mind', 'body', 'movement', 'touch')
LISTS = {1: 'His own side with himself', 2: 'All his enemies', 3: 'The target of his blows', 4: 'The one his battle script remembers', 5: 'Those for whom the thing he is using is meant'}
PLACES = {1: 'One free place by chance among the places 96 to a9 of the room', 2: 'One free place by chance among the places f0 to f9 of the room', 3: 'One free place by chance among both rows of places', 4: 'The free place among a0 to a9 that is nearest to his target'}

# ---- Attack records
KINDS = {0: ('blow', 'A blow: he walks up to the target and strikes'), 1: ('shot', 'A shot: he strikes from afar'), 2: ('volty blast', 'A volty blast'), 3: ('help', 'Help: gives HP or cures'), 4: ('attack 4', 'An attack that a battle script asks for with sort 103, as 5 and 10'), 5: ('attack 5', 'An attack that a battle script asks for with sort 103, as 4 and 10'),
         6: ('miracle, attack', 'A miracle that attacks'), 7: ('miracle, help', 'A miracle that helps'), 8: ('named only', 'An attack that never comes by chance: a script has to name it'), 9: ('crystal ball', "An attack that never comes by chance; the only one that gets through the Archdemon's barrier"), 10: ('attack 10', 'An attack that a battle script asks for with sort 103, as 4 and 5; an ailment that forbids blows forbids it too')}
TARGETS = {0: 'Strikes only the one he aims at', 1: 'Works only on himself', 2: 'Strikes everybody but himself', 3: 'Strikes everybody of the other sides', 4: 'Works on his own side with himself'}
ELEMENTS = {0: 'No element', 1: 'Earth', 2: 'Water', 3: 'Fire', 4: 'Wind', 5: 'The element of his weapon'}
HIT_BITS = {0: 'The hit throws the target down', 1: 'The hit breaks a guard', 2: 'The length of his weapon counts for the reach of the blow', 3: 'The target makes no motion of being struck', 4: 'The hit cannot be guarded', 5: 'Strikes only those who stand on the ground', 6: 'Strikes those too whom hits pass through', 7: 'The hit never misses, and what the weapon brings does not count'}
DAMAGE = {0: 'The hit does no damage', 1: 'The usual damage: attack against defence', 3: 'Always the same small damage, so many percent of the HP', 4: 'The damage is the number of the record itself', 5: 'The damage of the attack alone, the defence does not count'}
DAMAGE[3] = 'One point of damage in 60 of 100 cases, else none'
FIELDS = {}
def field(form, name, text): FIELDS[form] = name, text
field('attack +0 25-34', 'motion', 'The attack is one of the ten that can be chosen'); field('attack +0 14', 'motion', 'The attack is the big spell'); field('attack +0 other', 'motion', 'The attack belongs to another motion, which only a script or the program begins')
field('attack +2', 'hits', 'How many hits the attack has: one'); field('attack +2 more', 'hits', 'How many hits the attack has: several, each with values of its own'); field('attack +4 number', 'reach', 'How near he must stand to begin, 0 = touching; only blows and shots (kinds 0 and 1) ask it, all others begin at once'); field('attack +4 ffff', 'reach', 'He may begin from anywhere')
field('attack +8 0', 'helper', 'The attack names no person as helper'); field('attack +8 number', 'helper', 'The attack names a person as helper'); field('attack +a 0', 'script', 'The attack starts no script of its own'); field('attack +a 10-12', 'script', 'The attack starts the script of a miracle')
field('attack +a 15-18', 'script', 'The attack names the scene of a volty blast; only attack 12 starts it'); field('record +0 0', 'weapon', 'The set of attacks fits every weapon and look'); field('record +0 number', 'weapon', 'The set of attacks is only for one kind of weapon or look'); field('record combo', 'combo', 'The set names the attacks of its combo; persons 1 and 264 take theirs from flags of the story')
field('record links', 'links', 'The set has a table of the times for blending from one attack into the next')
field('hit +3 0', 'figure motion', 'The hit names no motion for a figure, so it shows none'); field('hit +3 number', 'figure motion', 'The motion of the figure that shows the hit'); field('hit +4 0', 'figure', 'The hit shows no figure'); field('hit +4 number', 'figure', 'The hit shows a figure of its own')
field('hit +6 0', 'lift', 'The hit pushes along the ground'); field('hit +6 number', 'lift', 'The push points up by so many degrees; this counts only when the target is thrown down or flies, else it slides along the ground'); field('hit +8 ffff', 'radius', 'The striking part has no limit in size'); field('hit +8 number', 'radius', 'So large is the ball round the striking part, its radius')
field('hit +a 0', 'arc', 'The arc is 0, as with missiles and spells, which do not ask it; an ordinary blow with it would meet nobody'); field('hit +a number', 'arc', 'So many degrees wide is the arc in front of him in which an ordinary blow strikes, half to each side; missiles do not ask it'); field('hit +c ffff', 'repeat', 'The same blow never strikes the same target again'); field('hit +c number', 'repeat', 'After so many 1/60 s the same blow can strike the same target again')
field('hit parts 4', 'striking parts', 'The first striking part of the figure strikes'); field('hit parts 8', 'striking parts', 'The other striking part of the figure strikes'); field('hit push 0', 'push', 'The hit does not push'); field('hit push number', 'push', 'So hard the hit pushes the target away')
field('hit power number', 'power', 'The damage is multiplied by it; with damage 4 it is the damage itself'); field('hit power 0', 'power', 'The hit has no strength'); field('hit sound ffff', 'sound', 'The hit makes no sound of its own'); field('hit sound number', 'sound', 'The sound of the hit'); field('hit standstill 0', 'standstill', 'The world does not stop at the hit'); field('hit standstill number', 'standstill', "So many 1/60 s the world stands still at the hit, when the player's own fighter strikes or is struck")

# ---- Effects, and which sources the program lets each of them have
AILMENTS = {1: 'paralysis', 2: 'confusion', 3: 'freeze', 4: 'blaze', 5: 'petrification', 6: 'poison', 7: 'binding', 8: 'blindness', 9: 'the curse'}
EFFECTS = {**{n: 'The one it takes hold of gets %s' % t for n, t in AILMENTS.items()}, **{n + 9: 'The one it is for is cured of %s' % t for n, t in AILMENTS.items()}, 19: 'The one it is for is cured of every ailment', 20: 'The target can die at once', 21: 'The attacker can steal a thing', 22: 'The one it is for gets HP in points', 23: 'The one it is for gets HP in percent of the most',
           24: 'He gets back a part of the damage he does as HP', 25: 'His attack goes up by points, but his blows hit everybody', 26: 'His attack goes up by points', 27: 'His attack goes up in percent', 28: 'His evasion goes up by points', 29: 'His evasion goes up in percent', 31: 'His defence goes up by points', 32: 'His luck goes up by points', 35: 'All his values go up by day', 36: 'All his values go up by night',
           38: 'He takes less damage from fire', 39: 'He takes less damage from water', 40: 'He takes less damage from wind', 41: 'He takes less damage from earth', 44: 'His attack goes up for good', 46: 'His defence goes up for good', 47: 'His evasion goes up for good', 48: 'His luck goes up for good', 49: 'His highest HP go up for good', 51: 'All four of his values go up for good', 52: 'One of his values, by chance, goes up for good',
           54: 'His ailment ends by itself after a time', 55: 'He gets or loses HP every second', 56: 'He gets a few HP again and again for a time', 57: 'He walks faster', 59: 'His big spell is ready sooner', 60: 'His miracles are ready sooner', 61: 'No ailment takes hold of him', 62: 'His volty gauge fills faster', 63: 'His hits push harder', 64: 'The party gets more dagols after a fight', 65: 'The party finds things more often after a fight',
           **{n: 'Jack gets more practice with %s for each opponent he defeats' % t for n, t in ((66, 'one-handed swords'), (67, 'two-handed swords'), (68, 'axes'), (69, 'spears'))}, 73: 'He can keep 1 HP when he would lose the last', 74: 'Who strikes him can catch the ailment he has', 75: 'Stealing from him can fail', 76: 'He guards against blows from every side, and a blow that breaks guards may not break his', 77: 'He may not be knocked down', 78: 'He may take no damage while he guards',
           83: 'The attacker can grab the target', 84: 'The target moves at half speed for a time', 86: 'The leader learns a command', 88: 'His defence goes up in percent', 89: 'His defence is 0', 90: 'The one it is for gets as many HP as the last hit of the same attacker took', 91: 'The one who is struck gets a thing', 92: 'He gets HP in percent and points in the gauge', 93: 'Nobody can aim at him', 94: 'Barrier: only one kind of attack still works on him', 95: 'He gets points in the gauge',
           96: 'He cannot be defeated, 1 HP stays', 97: 'He guards without doing anything', **{97 + n: 'He resists %s' % t for n, t in AILMENTS.items()}, 107: 'He resists every ailment', 108: 'His highest HP go up', 109: 'Hits on him in a link cost less of the gauge', 110: 'His volty blast is stronger', 111: 'He strikes critical hits more often', 112: 'Commands, links and volty cost less of the gauge', 113: 'His luck goes up, and the slot machine is easier',
           114: 'The party pays less in shops', 115: 'A surprise attack on the party can be called off', 116: 'Jack walks as if the stick were pushed halfway', 117: 'The party gets more experience after a fight', 118: 'His ailment is gone after the fight', 119: 'Tsuchinokos are met more often', 120: 'He gets HP while the leader walks about', 121: 'His kicks sound different', 122: 'The target and all of his side can flee', 123: 'The data of an enemy are shown', 124: 'One who was defeated in this fight comes back',
           125: 'He steals more easily', 126: 'People, hunters and birds take no notice of Jack', 128: 'His small hits make the target flinch too', 129: 'All his values and his highest HP go up', 130: 'Person 45 changes her name and look'}
SOURCES = {0: ('attack', 'comes with a hit'), 1: ('attack back', 'comes with a hit, and the attacker is the one who does it or gains by it'), 2: ('thing worn', 'as long as a thing is worn'), 5: ('weapon', 'on those whom the weapon hits'), 9: ('thing used', 'when a thing is used'), 11: ('command', 'by a command of the leader'), 12: ('ability', 'by the ability he has'), 13: ('link', 'as long as the link runs'), 14: ('script', 'counts as done by the fighter himself')}
def allowed(n):
    """the sources with which Effect_Start begins this effect"""
    if n < 10: return 0, 5, 9, 11, 14
    if n < 19: return 0, 9, 11
    for of, L in (((26, 31), (0, 2, 11, 12)), ((27,), (0, 2, 11, 13)), ((28, 32), (0, 2, 12)), ((25, 35, 36, 38, 39, 40, 41, 54, 55, 62, 63, 73, 74, 75, 108), (2, 12)), ((29,), (0, 2)), ((88,), (2, 11, 13)), ((57,), (2, 11, 13)), ((76,), (2, 12, 13, 14)), ((77,), (2, 12, 13)), ((78,), (2, 12, 14)), ((22, 23), (0, 9, 11)), ((20,), (0, 5)), ((24,), (1, 12)), ((21, 83, 84), (1,)),
                  ((44, 46, 47, 48, 49, 51, 52, 56, 86, 92, 122, 123, 124), (9,)), ((61,), (9, 11)), ((89, 95), (11,)), ((90,), (0, 11)), ((91,), (0,)), ((93, 94, 96, 97), (14,)), ((128,), (2, 13, 14)), ((*range(98, 108), 109, 110, 111, 112, 129), (12,))):
        if n in of: return L
    return () if n == 19 else (2,)
LINK_EFFECTS = {1: (57, 128), 4: (88, 76, 77), 7: (27,), 8: (27,)}  # Link_GiveEffect and who calls it

# ---- The order of a fight
WHERE = 'The fight ends %s when %s'
ENDS = {0: 'nothing: no such end', 1: "everybody of the party's side is gone", 2: 'everybody of side 1 is gone', 3: "the player's own fighter is defeated", 4: 'the time is up', 5: "the leaders of the party's side are gone or that side has fled", 6: "the party's side has fled", 7: 'side 1 has fled', 8: 'the leaders of side 1 are gone', 9: "everybody who is not on Jack's side is gone", 10: "the leaders of the party's side are gone",
        11: 'the leaders of side 1 are all gone or have all fled', 12: "all who are not on Jack's side are gone, or all of them have fled", 13: "the time is up or everybody who is not on Jack's side is gone", 14: "the time is up or the player's own fighter is defeated", 15: "the time is up, the player's own fighter is defeated or everybody who is not on Jack's side is gone", 16: "the player's own fighter has lost HP or everybody who is not on Jack's side is gone",
        17: "the player's own fighter has begun a volty blast", 18: "the player's own fighter has broken so many guards", 19: "the player's own fighter has landed so many hits right after a just guard", 20: "the player's own fighter has landed so many hits of one combo", 21: "the time is up, a blow of the player's own fighter, a volty blow too, met nobody or he is defeated", **{n: "the time is up, the player's own fighter used anything but attack %d (a volty blow or volty blast counts too) or he is defeated" % (n - 22) for n in range(22, 32)},
        32: 'Jack has less than so many percent of his HP', 33: 'person 10 has less than so many percent of his HP', 34: 'person 161 has less than so many percent of his HP', 35: 'person 159 has less than so many percent of his HP', 36: "the party's side or side 1 has fled", 37: "the player's own fighter is defeated or was the target of a volty blast"}
LISTED = ('win', 'and is won'), ('lose', 'and is lost'), ('third', 'the third way')
SETUP = {'w0 room ffff': ('room', 'The fight is in the room that was set for fights'), 'w0 room 0': ('room', 'The fight is where Jack stands'), 'w0 room number': ('room', 'The fight is in a certain room'), 'w0 music': ('music', 'Which music plays in the fight'), 'w1 & 1': ('surprise', 'The fight is a surprise attack' + TOLD), 'w1 & 2': ('lesson', 'The fight is a lesson: a win makes Jack master of his kind of weapon' + TOLD),
         'w1 = 0': ('no mark', 'The fight is no surprise attack and no lesson'), 'value of an end': ('value', 'The number that belongs to an end of the fight: time, percent or how many'), 'scene of the fight 1': ('scene', 'The number of the scene of the fight is the usual one'), 'scene of the fight 2': ('scene', 'The number of the scene of the fight is that of the practice fights'), 'scene of the fight 0': ('scene', 'No scene of the fight is named: the usual one, number 1, is taken'), 'scene of the fight number': ('scene', 'The number of the scene of the fight is another one'),
         'next scene': ('after', 'Which scene comes after the fight'), 'next script': ('after', 'Which script of that scene comes after the fight'), 'bundle': ('bundles', "Which bundle with the enemies' files is loaded"), 'no bundle': ('bundles', 'No bundle is named in this half of the word')}
MEMBER = {'w0 place': ('place', 'Where in the room the fighter begins'), 'w0 script 0': ('battle script', 'He gets his usual battle script'), 'w0 script number': ('battle script', 'He gets another of his battle scripts'), 'w0 script 100': ('battle script', 'He gets battle script 256, which nobody has: he only gets up when he lies'), 'w0 script fffe': ('battle script', 'He gets no battle script'),
          'w1 low': ('unread', 'A number that nothing reads'), 'w1 model 0': ('model', 'He has his usual look'), 'w1 model number': ('model', 'He has another of his looks'), 'w2 side 0': ('side', "He is on the party's side" + TOLD), 'w2 side 1': ('side', 'He is on side 1' + TOLD), 'w2 side 2': ('side', 'He is on side 2' + TOLD), 'w2 side 3': ('side', 'He is on side 3' + TOLD), 'w2 side f': ('side', "He is on nobody's side and leads himself" + TOLD),
          'w2 & f0': ('leader', 'He leads his side' + TOLD), **{'w2 ailment %d' % n: ('ailment', 'He begins the fight with %s, if it can take hold of him' % t + TOLD) for n, t in AILMENTS.items()}, 'w2 ailment f': ('ailment', 'No ailment ever takes hold of him' + TOLD), 'w2 motions 0': ('motions', 'He has his usual set of motions'), 'w2 motions number': ('motions', 'He has another set of motions'), 'w2 variant number': ('variant', 'Which variant of a creature it is'),
          'w2 & 200000': ('waits', 'He is loaded but does not join in'), 'w2 & 400000': ('motions', 'His two sets of motions change places' + TOLD), 'w2 & 800000': ('unhurt', 'He cannot be hurt' + TOLD), 'w2 & 1000000': ('voices', 'His voices are loaded' + TOLD), 'w2 & 2000000': ('sure', 'His blows never miss by chance' + TOLD), 'w2 & 4000000': ('practice', 'The fight has no consequences for him' + TOLD), 'w2 & 8000000': ('full hp', 'He begins with full HP' + TOLD)}

# ---- One script or record as {(kind, form, name, meaning): [reached, not reached, first place of each, all places]}
class Found(dict):
    def __init__(self, want=None): self.want = want
    def add(self, on, at, kind, form, name, text):
        if self.want and self.want not in (form, kind + ' ' + form): return
        x = self.setdefault((kind, form, name, text), [[0, 0], [None, None], ([], [])]); i = 0 if on else 1; x[0][i] += 1
        if x[1][i] is None: x[1][i] = at
        if self.want: x[2][i].append(at)

def blocks(s):
    """(event, words that say where, place) of every block of a battle script"""
    for k, name in HEADS:
        if s.u32(k): yield name, name, s.u32(k)
    for m in range(s.u32(8) >> 16):
        r = 0x40 + 16 * m; states = s.u32(r) >> 16, s.u32(r + 4)
        for k, name in ((8, 'mode entry'), (12, 'mode picture')):
            if s.u32(r + k): yield name, 'mode %d' % m, s.u32(r + k)
        for i in range(states[0]):
            q = states[1] + 20 * i
            for k, name in ((8, 'state entry'), (12, 'state picture'), (16, 'state leave')):
                if s.u32(q + k): yield name, 'state %d.%d' % (m, i), s.u32(q + k)
            for j in range(s.u32(q) >> 16):
                p = s.u32(s.u32(q + 4) + 4 * j)
                if p: yield 'step', 'state %d.%d step %d' % (m, i, j), p

def row(s, o):
    """the instructions of a block: [(place, number, values, reached)]; a variable is ('own', number, bit)"""
    out, far = {}, o; start = o
    def one(p, bits): return ((battlescript.KIND[s.d[s.at + p]], s.d[s.at + p + 1], s.d[s.at + p + 2]) if s.d[s.at + p] < 7 else ('?', 0, 0)) if not bits & 1 else S('<f', s.d, s.at + p)[0] if bits & 2 else s.i32(p)
    while True:
        at = o; w = s.u32(o); n, bits = w & 0xffff, w >> 24; o += 4
        if w >> 16 & 128: bits |= (s.u32(o) & 0xffff) << 8; o += 4
        c = w >> 16 & 127
        if n == 0x1009: a = [s.u32(o), one(o + 4, bits)]; far = max(far, a[0])
        elif n == 0x1007: a = [one(o, 0), one(o + 4, 0), one(o + 8, bits), s.d[s.at + o + 3]]
        elif 0x1000 <= n <= 0x1006: a = [one(o, 0), one(o + 4, bits)]
        elif n in (3, 4, 6): a = [s.u32(o + 4 * k) for k in range(c)]
        elif n == 5: a = [s.i32(o), one(o + 4, bits), one(o + 8, bits >> 2)]
        else: a = [one(o + 4 * k, bits >> 2 * k) for k in range(c)]
        o += 4 * c; out[at] = n, a, o
        if n in battlescript.ENDS and o > far: break
    seen, todo = set(), [start]
    while todo:
        p = todo.pop()
        while p in out and p not in seen:
            seen.add(p); n, a, after = out[p]
            if n == 0x1009: todo.append(a[0])
            if n in battlescript.ENDS: break
            p = after
    return [(p, n, a, p in seen) for p, (n, a, _) in out.items()]

def whom(x): return x[0] if isinstance(x, tuple) else str(x) if -5 <= x <= 0 else 'person'
def constant(x): return x if isinstance(x, int) else 'variable'
def sort(n): return ('sort of attack', str(n), 'sort', SORTS[n] + '.') if n in SORTS else ('sort of attack', 'attack', 'attack', 'One certain attack, by its number.')
def battle(data, want):
    s = battlescript.Script(data, 0); f = Found(want); B = [(e, t, row(s, o)) for e, t, o in blocks(s)]; hand = set()
    for e, t, L in B:                                                  # states that attack with the sort they were handed
        for _, n, a, _ in L:
            if n in (5 + 0x2000, 0x13) and isinstance(a[0], tuple) and a[0][0] == 'state': hand.add(tuple(map(int, t.split()[1].split('.'))))
    done = set(); count = [0, 0]
    for e, t, L in B:
        f.add(True, t, 'battle event', e, e, EVENTS[e] + '.'); last = None
        for p, n, a, on in L:
            if p in done: continue
            done.add(p); count[not on] += 1; at = '%s, at %x' % (t, p); add = lambda *x: f.add(on, at, *x)
            name = battlescript.OPS.get(n, 'op%x' % n); add('state change' if n in CHANGES else 'battle order', '%04x' % n, name, ORDERS.get(n, 'Not known') + '.')
            for x in a:
                if isinstance(x, tuple): add('battle variable', x[0], x[0], VARIABLES.get(x[0], 'No such variable') + '.')
            for i in NAMES_OF.get(n, ()):
                if i < len(a): add('battle target', whom(a[i]), 'whom', WHOM.get(whom(a[i]), 'Whoever stands in another variable') + '.')
            if n == 0x1007: x = battlescript.CMP[a[3] % 6]; add('battle comparison', str(a[3] % 6), x, 'True when the variable %s the value.' % {'==': 'equals', '!=': 'differs from', '<=': 'is at most', '<': 'is below', '>=': 'is at least', '>': 'is above'}[x])
            elif n == 0x2016: add('battle question', str(a[0]), 'ask', QUESTIONS.get(a[0], 'No such question') + '.')
            elif n == 0x2017: add('battle question', '%s average' % a[0], 'ask_average', 'The average of all in the list: %s.' % QUESTIONS.get(a[0], 'no such question').lower().replace('hp ', 'HP ', 1))
            elif n == 0x201f:
                k = a[0] & 0xffff; x = SEARCHES.get(k, ('?', 'No such search')); add('battle search', str(k), x[0], x[1] + '.')
                for b, text in SEARCH_BITS.items():
                    if a[0] >> 16 & b: add('battle search', '& %x0000' % b, 'bits', text + '.')
            elif n == 0x2005 or n == 0x13:
                if constant(a[0]) == 'variable': add('sort of attack', 'variable', 'handed on', 'The sort stands in a variable that was set before.')
                else: add(*sort(a[0]))
            elif n == 0x1000 and a[0] == ('state', 0, 255): last = a[1]
            elif n == 4:
                if (a[0] & 0xffff, a[0] >> 16) in hand and isinstance(last, int): add(*sort(last))
                last = None
            elif n == 0x2026: add('battle watch', str(a[0]), *of(WATCHES, str(a[0]))); a[0] and add('battle watch', 'then %s' % a[1], *of(WATCHES, 'then %s' % a[1]))
            elif n == 0x2027: x = of(WATCHES, str(a[0])); add('battle watch', 'result %s' % a[0], x[0], x[1].replace('He watches for', 'Asks whether this came true:', 1))
            elif n in WALK_BITS:
                b = a[WALK_BITS[n]]; add('battle walk', 'way %s' % a[0], 'way', WALKS['way'] + '.')
                for x in ['& %d' % y for y in (1, 2, 8) if b & y] or ['0']: add('battle walk', x, 'bits', WALKS[x] + '.')
            elif n == 0x2021: x = constant(a[0]); add('command given', str(x), COMMANDS.get(x, 'no name'), given(x))
            elif n == 0x2022: x = constant(a[0]); add('order carried out', str(x), COMMANDS.get(x, 'no name'), carried(x))
            elif n == 0x2023: x = constant(a[0]); add('link wanted', str(x), LINKS.get(x, '?'), wanted(x))
    return f, count
def of(table, k): x = table.get(k, ('?', 'Not known')); return x[0], x[1] + '.'
def given(n): return 'He, a leader, gives the command %s.' % (COMMANDS[n] if n in COMMANDS else 'number %s, which has no name' % n)
def carried(n): return 'He reports that the order %s is carried out.' % COMMANDS.get(n, 'number %s' % n)
def wanted(n): return 'He, a leader, ends the link that runs.' if n == 0 else 'He, a leader, wants the %s Link.' % LINKS.get(n)

def told(x): return x[:3] + (x[3].rstrip('.') + TOLD + '.',)
def motion(data, group, want):
    """a script of commands; also how many commands, its figures {number: made a fighter}, and whether it makes its own actor a fighter"""
    s = storyscript.Script(data, 0); f = Found(want); on = scriptforms.reach(s, 0); made, held, fights = {}, {}, set()   # held: which figure a variable stands for, in the order of the script
    for i, _, _, _ in s.lines:
        h = s.w[i]; op = h & 255; n = 0 if op >= 0xf0 else max(h >> 8 & 255, scriptforms.SHORT.get(op, 0)); a = list(s.w[i + 1:i + 1 + n]); b = h >> 16 & 255; at = 'word %d' % i; go = i in on; add = lambda *x: f.add(go, at, *x)
        if op >= 0xf0:
            k = h >> 28 & 7
            if op == 0xf0 and group == 'motion': add('motion label', str(k), 'label', {3: 'What follows is done when the motion reaches a certain time.', 7: 'What follows is done when the motion is left.'}.get(k, 'A place to jump to.'))
        for x in dict.fromkeys(scriptforms.forms(op, h, b, a)): x = told(x); add('%s %s' % (group, x[0]), *x[1:])
        if op == 0x2f:
            p = a[b & 1:]
            for x in dict.fromkeys(('%x' % (1 << bit) if bit in BODY else 'other', p[1] >> bit & 1) for bit in range(32) if p[0] >> bit & 1): add(*mark(*x))
        if op == 0xa0 and b & 63 in MARKS: add('actor mark', 'a0 /%02x' % b, 'order', MARKS[b & 63] + (' from now on.' if b & 128 else ' no longer.' if b & 63 not in (8, 9) else ': that is over.'))
        if op == 0xd2:
            q = a[b & 1:][0] & 0xffff
            if b >> 2 in (0, 2): T = LISTS if not b >> 2 else PLACES; add('fighter list', ('list ' if not b >> 2 else 'place ') + str(q), 'd2', T.get(q, 'No such list') + '.')
        if op == 0xd0:
            who = a[0] if b & 1 else None; p = a[b & 1:]; p = p[(b >> 1 & 1) + (b >> 3 & 1):]; x = struct.pack('<2I', *p[:2])
            for k, v in enumerate(x[:6]): add('fighter word', '%s %s' % (PARTS[k], 'ff' if v == 255 else v), 'd0', part(PARTS[k], v))
            add('fighter word', 'blow ff' if x[6] == 255 else 'blow number', 'd0', 'No blow is chosen: a new missile then touches, but nothing happens; a fighter who has a blow in use keeps it.' if x[6] == 255 else 'The actor strikes with the hit of this number of the attack.')
            add('fighter word', 'script ff' if x[7] == 255 else 'script number', 'd0', 'The actor gets no battle script.' if x[7] == 255 else 'The actor gets the battle script of this number.')
            fights.add('own' if who is None else held.get(1000 + (who & 0xffff) - 0x26e1, who & 0xffff))
        if op == 0x20 and b & 1:
            held[17] = a[0] & 0xffff
            if held[17] < 4300: made.setdefault(held[17], i)
        elif op == 0xd3 and b & 1: held[17] = held.get(1000 + (a[0] & 0xffff) - 0x26e1)
        elif op == 0x14 and a[0] == 0x110: held[a[1]] = held.get(a[2])
    return f, len(s.lines), {n: n in fights for n in made}, 'own' in fights
def mark(bit, on): return 'actor mark', '2f & %s %s' % (bit, 'on' if on else 'off'), 'body', 'The actor %s.' % (BODY[int(bit, 16).bit_length() - 1][not on] if bit != 'other' else 'gets marks that nobody reads' if on else 'loses marks that nobody reads')
def part(name, v):
    if v == 255: return 'The %s of the fighter stays as it is; a new fighter has an empty one, which does nothing.' % name
    if v == 0: return 'The fighter gets an empty %s, which does nothing.' % name
    return 'The fighter gets the %s of kind %d%s.' % (name, v, {('body', 2): ', that of a missile', ('touch', 2): ', that of a missile', ('body', 1): ', that of a person', ('touch', 1): ', that of a person', ('figure', 1): ', the usual one', ('mind', 1): ', the usual one', ('movement', 1): ': it walks', ('movement', 2): ': it flies', ('brain', 2): ': a battle script leads it'}.get((name, v), ''))

# ---- Reading the disc
def opened(b): return disc.unpack(b) if b[:3] == b'SLZ' else b
def piece(b, i): return next((b[p:p + z] for k, _, p, z in disc.pack(b) if k == i), b'')
def spread(b):
    h = S('<I', b, 4)[0]; n = h & 0xffff; w, c = (2, 'H') if h >> 20 & 3 else (4, 'I'); return h >> 16 & 15, S('<%d%s' % (n, c), b, 8), (1 << 8 * w) - 1
class People:
    """the files of the persons through the index of file 5"""
    def __init__(self, D): self.D = D; five = D.file(5); self.index = [opened(piece(five, 2 + i)) for i in range(5)]; self.packs = [{k: (p, z) for k, _, p, z in disc.pack(b)} for b in self.index]
    def part(self, who, n):
        """(number, bytes) of each piece of part n: 3 motions of fights, 4 scenes of volty blasts, 5 others, 7 own scripts, 8 battle scripts"""
        i, k = divmod(who, 1000); get = lambda x: (lambda q: self.index[i][q[0]:q[0] + q[1]] if q else b'')(self.packs[i].get(x)); head, table = get(k * 10), get(k * 10 + 1 + n)
        if head[:4] != b'Kods' or table[:4] != b'Kods': return
        step, first, none = spread(head); small, at, no = spread(table); start = self.D.at[disc.number('person:%d' % who)]
        if n >= len(first) or first[n] == none: return
        for x in range(len(at) - 1):
            if at[x] != no and at[x + 1] > at[x]: yield x, opened(self.D.read(start + (first[n] << step) // disc.SECTOR + (at[x] << small) // disc.SECTOR, at[x + 1] - at[x] << small))
    def scripts(self, who):
        """(group, place, bytes) of every script of commands he has for fights"""
        for n in (3, 4, 5, 7):
            for x, b in self.part(who, n):
                if n == 7 and (x != 20 and who < 4000) or b[:4] != b'Kods': continue
                for i, _, p, z in disc.pack(b):
                    d = b[p:p + z]
                    if n == 7 and i == 2 and d[:4] == b'Kods':
                        for j, _, q, y in disc.pack(d):
                            if d[q:q + 3] == b'EVD': yield 'own', 'set %d, script %d' % (x, j), d[q:q + y]
                    elif n != 7 and i & 1 and d[:3] == b'EVD': yield 'motion', '%s %d, motion %d' % ({3: 'set', 4: 'volty scene', 5: 'other set'}[n], x, i // 2), d

def merge(into, key, x):
    """one more owner of a script that is already there"""
    if key in into: into[key][0].extend(x[0])
    else: into[key] = x
def persons(job):
    iso, turn, want = job; P = People(disc.Disc(iso)); out = {}; copies = 0
    for who in EVERYBODY[turn::SHARES]:
        for group, at, d in P.scripts(who):
            copies += 1; s = storyscript.Script(d, 0); key = group, hashlib.md5(struct.pack('<%dI' % s.size, *s.w[:s.size])).digest(); owner = [(who, 'person %d, %s' % (who, at))]
            merge(out, key, [owner, None if key in out else motion(d, group, want)])
        for i, d in P.part(who, 8):
            if d[:4] == b'1bcb': key = 'battle', hashlib.md5(d).digest(); merge(out, key, [[(who, 'person %d, battle script %d' % (who, i), i, None)], None if key in out else battle(d, want)])
    return out, copies

def orders(job):
    """the commands 16, 17 and 18 of every n-th file, and the battle scripts of the bundles"""
    iso, turn, want = job; D = disc.Disc(iso); out, fighters = {}, {}; five = piece(D.file(5), 0); names = {x: i for i, x in enumerate(S('<%dI' % S('<H', five, 4)[0], five, 8))}
    def look(b, at, where):
        m = memoryview(b)[at:at + (len(b) - at) // 4 * 4].cast('I'); m = m[:m[2]] if 0 < m[2] < len(m) else m
        if not any(v & 255 == 0x17 and v >> 8 & 255 in (3, 4) or v & 0x3ffff == 0x10118 for v in m): return
        s = storyscript.Script(b, at); key = hashlib.md5(struct.pack('<%dI' % s.size, *s.w[:s.size])).digest(); room, text = scriptforms.where(where); real = room not in scriptforms.TESTS
        if key in out and (out[key][0] or not real): return
        on = scriptforms.reach(s, 0); own = re.search('_7[0-9a-f]{3}([0-9a-f]{4})[.]', where); own = int(own[1], 16) if own else int(room[7:]) if room[:7] == 'person ' else None
        out[key] = real, text, own, [(i, s.w[i] & 255, s.w[i] >> 16 & 255, list(s.w[i + 1:i + 1 + (s.w[i] >> 8 & 255)]), i in on) for i, _, _, _ in s.lines if s.w[i] & 255 in (0x16, 0x17, 0x18)]
    def into(b, where, name=''):
        kind = disc.kind(b)
        if kind == 'pack':
            for i, key, p, z in disc.pack(b):
                if key is not None and n > 2425 and not name:
                    if key >> 28 == 8:
                        d = opened(b[p:p + z])
                        if d[:4] == b'1bcb': who = key & 0xffff; k = 'battle', hashlib.md5(d).digest(); merge(fighters, k, [[(who, 'person %d, battle script %d in bundle %d' % (who, key >> 16 & 0xfff, n - 2425), key >> 16 & 0xfff, n - 2425)], None if k in fighters else battle(d, want)])
                    if key >> 28 != 7: continue
                into(b[p:p + z], where, '%s%d%s' % (name and name + '.', i, '' if key is None else '_%x' % key))
        elif kind[:2] == 'SL': [look(d, at, '%s, piece %s' % (where, k)) for k, _, d in disc.pieces(b, name) for at in storyscript.scripts(d)]
        else: [look(b, at, '%s, piece %s' % (where, name)) for at in storyscript.scripts(b)]
    for n in [n for n in D.numbers() if n > 181][turn::SHARES]:
        try: L = list(disc.parts(D.file(n)))
        except (IndexError, struct.error): continue
        for x, d in L:
            where = 'scene %d' % names[x] if n == 186 and x in names else 'file %d%s' % (n, ' part %d' % x if x else ''); into(d, where)
            if d[:2] != b'SL' and b'EVD' in d: [look(d, at, '%s, piece at %x' % (where, at)) for at in storyscript.scripts(d)]
    return out, fighters

# ---- Records
def attacks(D, want):
    """(person, what was found) of each set of attacks in file 183"""
    for name, _, d in disc.pieces(D.file(183)):
        who, f = int(name), Found(want); q = S('<I', d, 0x10)[0]
        if q: p = d[q + 3:q + 16]; f.add(True, 'person %d' % who, 'percent row', percents(p), 'percents', percent_text(p))
        o = 0x40
        for r in range(S('<H', d, 8)[0]):
            links = d[o + 4]; at = 'person %d, attack set %d' % (who, r); put = lambda form: f.add(True, at, 'attack field', form, *of(FIELDS, form)); put('record +0 number' if any(d[o:o + 3]) else 'record +0 0')
            if links: put('record links')
            if any(x != 255 for x in d[o + 5:o + 10]): put('record combo')
            end = o + S('<H', d, o + 10)[0]; p = o + 12 + (links * (links + 1) + 3 & ~3)
            while p < end:
                a = S('<HBBHBBHB', d, p); at = 'person %d, attack set %d, motion %d' % (who, r, a[0]); put('attack +0 25-34' if 25 <= a[0] < 35 else 'attack +0 14' if a[0] == 14 else 'attack +0 other'); put('attack +2' if a[1] == 1 else 'attack +2 more'); put('attack +4 ffff' if a[3] == 0xffff else 'attack +4 number')
                put('attack +8 number' if a[6] else 'attack +8 0'); put('attack +a 0' if not a[7] else 'attack +a 10-12' if a[7] < 13 else 'attack +a 15-18')
                f.add(True, at, 'attack kind', str(a[4]), *of(KINDS, a[4])); f.add(True, at, 'attack target', str(a[5]), 'target', TARGETS.get(a[5], 'Not known') + '.'); f.add(True, at, 'attack element', str(a[2]), 'element', ELEMENTS.get(a[2], 'Not known') + '.'); p += 16
                for i in range(a[1]): hit(f, d, p, '%s, hit %d' % (at, i)); p += 60
            o = end
        yield who, f
def hit(f, d, p, at, source=None):
    h = S('<4B5HBBffHH', d, p); index, _, bits, motion_, figure, up, arc, again, radius, parts, damage, push, power, sound, still = h[0], h[1], h[2], h[3], h[4], h[5], h[7], h[8], h[6], h[9], h[10], h[11], h[12], h[13], h[14]
    if source is None:
        put = lambda form: f.add(True, at, 'attack field', form, *of(FIELDS, form)); number = lambda form, v, none=0: put('%s %s' % (form, 'ffff' if v == none == 0xffff else '0' if v == none else 'number'))
        number('hit +3', motion_); number('hit +4', figure); number('hit +6', up); number('hit +8', radius, 0xffff); number('hit +a', arc); number('hit +c', again, 0xffff); put('hit parts %d' % (parts & 12)); number('hit push', push); number('hit power', power); number('hit sound', sound, 0xffff); number('hit standstill', still)
        f.add(True, at, 'attack damage', str(damage), 'damage', DAMAGE.get(damage, 'Not known') + '.')
        for b, text in HIT_BITS.items():
            if bits >> b & 1: f.add(True, at, 'attack hit bit', '& %x' % (1 << b), 'bits', text + '.')
        if not bits: f.add(True, at, 'attack hit bit', '0', 'bits', 'A plain hit: can be guarded, throws nobody down.')
    for k in range(4):
        e = S('<I', d, p + 0x1c + 8 * k)[0]
        if e and e != 0xffffffff: f.add(True, at, *effect(e if source is None else source << 12 | e & 0xfff))
def effect(e): n, c = e & 0xfff, e >> 12; x = SOURCES.get(c, ('source %d' % c, 'from a source that never works')); return 'effect from %s' % x[0], str(n), 'effect %d' % n, '%s; %s.' % (EFFECTS.get(n, 'No page explains it'), x[1])
def percents(p): return '%s / %s / %s' % tuple(' '.join(map(str, x)) for x in (p[:5], p[5:9], p[9:13]))
def percent_text(p):
    if not any(p): return 'All his percents are 0: after hits taken or guarded the dice of his battle script never choose guarding or striking back.'
    return 'Percent for the dice of his battle script after 1 to 5 hits guarded in a row, after 1 to 4 hits taken in a row, and for guarding after 1 to 4 hits taken in a row; after more hits the last number of the row counts%s.' % ('' if any(p[9:13]) else ' (his dice never choose guarding)')
USUAL = bytes((20, 70, 80, 90, 95, 60, 40, 30, 20, 40, 60, 70, 80))
def order_of_fight(f, i, op, b, a, on):
    at = 'word %d' % i; put = lambda kind, T, form: f.add(on, at, kind, form, *of(T, form))
    if op == 0x16:
        r = a[0] & 0xffff; put('fight_setup', SETUP, 'w0 room ffff' if r == 0xffff else 'w0 room 0' if not r else 'w0 room number'); put('fight_setup', SETUP, 'w0 music')
        [put('fight_setup', SETUP, 'w1 & %d' % x) for x in (1, 2) if a[1] & x] or put('fight_setup', SETUP, 'w1 = 0'); p = 3
        for k, (name, text) in enumerate(LISTED):
            n = a[2] >> 8 * k & 255
            if n: f.add(on, at, 'end of the fight', '%s %d' % (name, n), name, WHERE % (text, ENDS.get(n, 'an unknown thing happens')) + '.'); put('fight_setup', SETUP, 'value of an end'); p += 1
        put('fight_setup', SETUP, 'scene of the fight %s' % (a[p] if a[p] < 3 else 'number')); put('fight_setup', SETUP, 'next scene'); put('fight_setup', SETUP, 'next script')
        for x in (a[p + 2] & 0xffff, a[p + 2] >> 16): put('fight_setup', SETUP, 'bundle' if x else 'no bundle')
        return [x for x in (a[p + 2] & 0xffff, a[p + 2] >> 16) if x]
    a = a[b & 1:]; n = a[0] >> 16; w = a[2]; put = (lambda g: lambda form: g('fight_member', MEMBER, form))(put); put('w0 place'); put('w0 script %s' % {0: '0', 256: '100', 0xfffe: 'fffe'}.get(n, 'number')); put('w1 low'); put('w1 model %s' % ('number' if a[1] >> 16 & 255 else '0')); put('w2 side %x' % (w & 15))
    if w & 0xf0: put('w2 & f0')
    if w & 0xf00: put('w2 ailment %x' % (w >> 8 & 15))
    put('w2 motions %s' % ('number' if w >> 12 & 15 else '0'))
    if w >> 16 & 31: put('w2 variant number')
    for x in range(21, 28):
        if w >> x & 1: put('w2 & %x' % (1 << x))

def nobody():
    """rows for what the program knows, to be used where nothing used them"""
    for n, t in ORDERS.items(): yield 'state change' if n in CHANGES else 'battle order', '%04x' % n, battlescript.OPS[n], t + '.'
    for n, t in QUESTIONS.items(): yield 'battle question', str(n), 'ask', t + '.'
    for e, t in EVENTS.items(): yield 'battle event', e, e, t + '.'
    for n, x in SEARCHES.items(): yield 'battle search', str(n), x[0], x[1] + '.'
    for n in SORTS: yield sort(n)
    for x, t in WHOM.items(): yield 'battle target', x, 'whom', t + '.'
    for x in WATCHES: yield 'battle watch', x, *of(WATCHES, x)
    for x in WATCHES:
        if x in '1234': y = of(WATCHES, x); yield 'battle watch', 'result ' + x, y[0], y[1].replace('He watches for', 'Asks whether this came true:', 1)
    for x, t in WALKS.items():
        if x != 'way': yield 'battle walk', x, 'bits', t + '.'
    for x in range(5): yield 'battle walk', 'way %d' % x, 'way', WALKS['way'] + '.'
    for x, t in VARIABLES.items(): yield 'battle variable', x, x, t + '.'
    for n in COMMANDS: yield 'command given', str(n), COMMANDS[n], given(n)
    for n in range(1, 10): yield 'order carried out', str(n), COMMANDS[n], carried(n)
    for n in LINKS: yield 'link wanted', str(n), LINKS[n], wanted(n)
    for op, need, _ in scriptforms.known():                            # the commands about fighters and the orders a0
        if op == 0xa0 or 0xd0 <= op <= 0xd6:
            x = told(scriptforms.unused(op, need or {})); yield 'motion command', *x[1:]
    for bit in BODY: yield mark('%x' % (1 << bit), 1); yield mark('%x' % (1 << bit), 0)
    for q, t in LISTS.items(): yield 'fighter list', 'list %d' % q, 'd2', t + '.'
    for q, t in PLACES.items(): yield 'fighter list', 'place %d' % q, 'd2', t + '.'
    for n in KINDS: yield 'attack kind', str(n), *of(KINDS, n)
    for kind, name, T in (('attack target', 'target', TARGETS), ('attack element', 'element', ELEMENTS), ('attack damage', 'damage', DAMAGE)): yield from ((kind, str(n), name, t + '.') for n, t in T.items())
    for b, t in HIT_BITS.items(): yield 'attack hit bit', '& %x' % (1 << b), 'bits', t + '.'
    for x in FIELDS: yield 'attack field', x, *of(FIELDS, x)
    for n in EFFECTS: yield from (effect(c << 12 | n) for c in allowed(n))
    for n, t in ENDS.items():
        if n: yield 'end of the fight', str(n), 'any list', 'The fight ends when %s.' % t
    for x in SETUP: yield 'fight_setup', x, *of(SETUP, x)
    for x in MEMBER: yield 'fight_member', x, *of(MEMBER, x)
    yield 'percent row', percents(USUAL), 'usual percents', 'The percents of a fighter whose file has no row of its own: ' + percent_text(USUAL)[:1].lower() + percent_text(USUAL)[1:]

# ---- Everything together
class Rows(dict):
    def take(self, found, real, at):
        """counts one script or record; `at` is its place, None = the places are whole already"""
        for form, (n, first, all_) in found.items():
            r = self.setdefault(form[:2], [form, 0, 0, 0, None, None, []]); a, b = (n[0], n[1]) if real else (0, sum(n)); r[1] += a; r[2] += a > 0; r[3] += b; text = lambda x: x if at is None else '%s, %s' % (at, x)
            if a and r[4] is None: r[4] = text(first[0])
            if b and r[5] is None: r[5] = text(first[1] if first[1] is not None else first[0])
            r[6] += [(text(x), real and not i) for i in (0, 1) for x in all_[i]]

def collect(iso, want=None):
    with multiprocessing.Pool(PROCESSES) as pool:
        second = pool.imap(orders, [(iso, n, want) for n in range(SHARES)]); first = pool.map(persons, [(iso, n, want) for n in range(SHARES)], 1); second = list(second)
    R, D, scripts, given_, fights = Rows(), disc.Disc(iso), {}, {}, {}; copies = sum(x[1] for x in first); facts = {}
    for part_ in [x[0] for x in first] + [x[1] for x in second]:
        for key, x in part_.items(): merge(scripts, key, x)
    for out, _ in second:
        for key, x in out.items():
            if key not in fights or x[0] > fights[key][0]: fights[key] = x
    # who can stand in a fight, with which battle scripts and out of which bundles
    real, numbers, bundles = {1}, collections.defaultdict(set), set()
    for ok, at, own, L in sorted(fights.values(), key=lambda x: x[1]):
        f = Found(want)
        for i, op, b, a, on in L:
            named = storyscript.WHO.get(a[0] & 0xffff, 'person') if b & 1 or op == 0x18 and a else 'self'; who = own if named == 'self' or b & 1 and not a[0] & 0xffff else a[0] & 0xffff if named == 'person' else None
            if op == 0x18:
                if b & 3 == 1 and ok and on and who and who < 2000: real.add(who)
                continue
            loads = order_of_fight(f, i, op, b, a, on)
            if op == 0x17 and ok and on and who and who < 2000: real.add(who); numbers[who].add(a[b & 1] >> 16 or 1)
            if op == 0x16 and ok and on: bundles |= set(loads)
        R.take(f, ok, at)
    for who in real: numbers[who].add(1) if not numbers[who] else None
    figures = set(HELPERS); made = {}; fighting = set(HELPERS)
    while True:
        new = {n for (group, _), (owners, x) in scripts.items() if group != 'battle' and any(o[0] in real or o[0] in figures for o in owners) for n in x[2]} - figures - real
        if not new: break
        figures |= {n for n in new if n > 4000}; real |= {n for n in new if n < 2000}
        for n in new: numbers[n].add(1)
    for (group, _), (owners, x) in sorted(scripts.items(), key=lambda q: (q[1][0][0][0], q[1][0][0][1])):
        good = [o for o in owners if (o[0] in real and o[2] in numbers[o[0]] and (o[3] is None or o[3] in bundles) if group == 'battle' else o[0] in real or o[0] in figures)]
        o = min(good or owners, key=lambda o: (o[0], len(o[1]), o[1])); R.take(x[0], bool(good), o[1]); k = facts.setdefault(group, [0, 0, 0, 0]); k[0] += 1; k[1] += bool(good); k[2] += sum(x[1]) if group == 'battle' else x[1]; k[3] += x[1][1] if group == 'battle' else 0
        if group != 'battle':
            if x[3]: fighting |= {o[0] for o in owners}
            for n, fights_ in x[2].items(): m = made.setdefault(n, [0, 0, None, False]); m[0 if good else 1] += 1; m[3] |= fights_; m[2] = m[2] if m[2] and not (good and m[0] == 1) else o[1]
    # figures
    own = collections.Counter(o[0] for (group, _), x in scripts.items() if group == 'own' for o in x[0]); f = {}
    for n in sorted(set(made) | {n for n in own if n > 4000} | HELPERS):
        if n < 1000 and n not in made: continue
        a, b, at, strikes = made.get(n, [0, 0, None, False]); strikes |= n in fighting; who = 'creature' if 1000 < n < 2000 else 'person' if n < 1000 else 'figure'
        text = 'A %s that %s; %s.' % (who, 'the program makes itself for a command or a link of the leader' if n in HELPERS and not a else 'the script of a motion calls into the fight' if n < 2000 else "a fighter's script makes, and that strikes or helps as a missile" if strikes else "a fighter's script makes only to be seen", 'it has %d script%s of its own' % (own[n], 's'[own[n] == 1:]) if own[n] else 'it has no script of its own')
        if not a and not b and n not in HELPERS: text = 'A figure with %d script%s of its own that no script of a fighter makes.' % (own[n], 's'[own[n] == 1:])
        if want is None: R['missile figure', str(n)] = [('missile figure', str(n), 'strikes' if strikes else 'seen only', text), a, a, b, at if a else None, at, []]
        elif want in (str(n), 'missile figure %d' % n):
            for x, good in sorted({(o[1], o[0] in real or o[0] in figures) for (g, _), y in scripts.items() if g != 'battle' and n in y[1][2] for o in y[0]}): R.setdefault(('missile figure', str(n)), [('missile figure', str(n), '', ''), 0, 0, 0, None, None, []])[6].append((x, good))
    # attack records, commands, things, abilities, links
    records = 0
    for who, g in attacks(D, want): R.take(g, who in real, None); records += sum(n[0] for x, (n, _, _) in g.items() if x[0] == 'attack kind')
    table = [d for sector, x in disc.parts(D.file(206)) for name, _, d in disc.pieces(x) if d[:4] == b'0TPA' and name == '1'][0]; p = 12
    for _ in range(S('<H', table, 8)[0]):
        n, hits = S('<HB', table, p); g = Found(want); p += 24
        for i in range(hits): hit(g, table, p, 'command %d%s' % (n, ' (%s)' % COMMANDS[n] if n in COMMANDS else ''), 11); p += 60
        R.take(g, n in COMMANDS, None)
    have = {int(r['thing']): (r['name'] if r['name'].isascii() else 'no name', any(r[k] for k in ('given', 'shops', 'finds', 'left_by', 'carried_by', 'stolen_from', 'worn_by'))) for r in csv.DictReader(open(THINGS, encoding='utf-8'))}
    things = next(disc.pieces(D.file(23)))[2]
    for n in range(1, len(things) // 28):
        e = S('<H', things, 28 * n + 6)[0]
        if e & 0xfff and n in have: g = Found(want); g.add(True, 'thing %d (%s)' % (n, have[n][0]), *effect(e)); R.take(g, have[n][1], None)
    abilities = next(d for sector, x in disc.parts(D.file(206)) for name, _, d in disc.pieces(x) if name == '2' and len(d) == 1200 and S('<6i', d, 0x18) == (31, 3, 6, 10, 15, 20))
    for n in range(1, 40): g = Found(want); g.add(True, 'ability %d' % n, *effect(12 << 12 | S('<i', abilities, 24 * (n - 1))[0])); R.take(g, True, None)
    for n, L in LINK_EFFECTS.items():
        for e in L: g = Found(want); g.add(True, 'link %d (%s)' % (n, LINKS[n]), *effect(13 << 12 | e)); R.take(g, True, None)
    # a script's own effects stand in the rows of the commands; here once more by their number
    for (kind, form), r in list(R.items()):
        if kind in ('motion effect', 'own effect'):
            e = int(form, 16); y = effect(e); x = R.setdefault(('effect from script', str(e & 0xfff)), [('effect from script', str(e & 0xfff), 'effect %d' % (e & 0xfff), '%s; started or ended by a script, %s.' % (EFFECTS.get(e & 0xfff, 'No page explains it'), 'counts as %s' % scriptforms.CAUSES.get(e >> 12, 'nothing'))), 0, 0, 0, None, None, []])
            for k in (1, 2, 3): x[k] += r[k]
            x[4], x[5] = x[4] or r[4], x[5] or r[5]; x[6] += r[6]
    return R, facts, copies, dict(records=records, real=len(real), figures=len(figures), orders=len(fights))

KIND_ORDER = ['battle event', 'state change', 'battle order', 'battle question', 'battle search', 'sort of attack', 'battle target', 'battle watch', 'battle walk', 'battle comparison', 'battle variable', 'command given', 'order carried out', 'link wanted', 'percent row', 'motion label', 'motion command', 'own command', 'actor mark', 'fighter word', 'fighter list', 'missile figure', 'attack kind', 'attack target', 'attack element', 'attack damage', 'attack hit bit', 'attack field']
def order(k):
    kind, form = k; place = KIND_ORDER.index(kind) if kind in KIND_ORDER else len(KIND_ORDER)
    if kind.startswith(('motion', 'own', 'state', 'battle order')): return place, kind, '', [int(x, 16) if re.fullmatch('[0-9a-f]+', x) else -1 for x in re.split(r'[ .=/&]+', form)], form
    if kind in ('battle event', 'attack field', 'fight_setup', 'fight_member'): return place, kind, '', [list(T).index(form) if form in T else 99 for T in [{'battle event': EVENTS, 'attack field': FIELDS, 'fight_setup': SETUP, 'fight_member': MEMBER}[kind]]], form
    return place, kind, re.sub('-?[0-9]+', '', form).strip(), [int(x) for x in re.findall('-?[0-9]+', form)], form
def main():
    if '-where' in sys.argv:
        want, iso = [x for x in sys.argv[1:] if x != '-where']; R, *_ = collect(iso, want); n = [0, 0]
        for k in sorted(R, key=order):
            for text, real in R[k][6]: n[not real] += 1; print('%s%s: %s' % (text, '' if real else ' (other)', ' '.join(k)))
        print('%d in fights of the game, %d other' % tuple(n)); return
    if len(sys.argv) != 3: sys.exit(__doc__)
    R, facts, copies, other = collect(sys.argv[1])
    for x in nobody():
        if x[0] == 'end of the fight' and any(k[0] == x[0] and k[1].split()[-1] == x[1] for k in R): continue
        if x[0] == 'motion command' and ('own command', x[1]) in R or x[1] == 'a0': continue
        R.setdefault(x[:2], [x, 0, 0, 0, None, None, []])
    with open(sys.argv[2], 'w', encoding='utf-8', newline='') as o:
        w = csv.writer(o, lineterminator='\n'); w.writerow('kind form name meaning uses scripts other example'.split())
        for k in sorted(R, key=order): r = R[k]; w.writerow([*r[0], *r[1:4], r[4] or r[5] or ''])
    for group, x in sorted(facts.items()): print('%s scripts: %d different, %d in fights of the game, %d instructions%s' % (group, *x[:3], ', %d of them never reached' % x[3] if group == 'battle' else ''))
    print('%d scripts of commands with copies, %d scripts with orders of fights or the party, %d attack records, %d persons and creatures, %d figures, %d rows' % (copies, other['orders'], other['records'], other['real'], other['figures'], len(R)))

if __name__ == '__main__': main()
