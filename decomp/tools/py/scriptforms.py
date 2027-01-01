"""scriptforms.py ISO OUT.csv | -where FORM ISO -- every form of command, condition, value and wait that the story scripts of the disc use, with its meaning and how often (docs/script-forms.csv).
OUT.csv gets one row for each form. FORM is one of the column `form`, in quotes, with its kind in front where several kinds share it: -where "wait c.0" ISO, -where "2d w0=10201" ISO. Reads only.
A form is the number in hex and the bits that change something: `/40` the bits of the command, `w0=5` the first word behind the actor, only its deciding bits. Bits that do nothing are left out,
and so is bit 0 where it only says that an actor is named; the actors are counted by themselves. A number that only counts as 0 or not is shown as 1. Windows are decimal, their orders as in docs/windows.md.
Every command stands in exactly one row of the kinds command, clock and window order. All other kinds look at the same commands from another side, so one command can stand in several of them.
Uses are counted once for each different script, however often the disc has it: `uses` in the game, `developers` behind flag 1f40, `test_rooms` in rooms and scenes that only the menus of the developers lead to, `unreachable` where nothing leads.
What this test cannot know: whether anything ever starts a script (many old scenes and room scripts are never started), whether a condition other than flag 1f40 can ever hold, which labels a table really picks
(every label counts as a way in), and whether the actor is there. "In the game" means: could run, if the script is started."""
import csv, hashlib, multiprocessing, re, struct, sys
import storyscript

NAMES, ACTOR, ASK = storyscript.NAMES, storyscript.ACTOR, storyscript.ASK
TESTS = {'room 3df', 'room 3e2', 'scene 802'}                      # rooms and scenes only the developers' menus lead to
PEOPLE = ((1, 304, 1206), (1001, 1176, 1511), (2001, 2250, 1688), (3001, 3186, 1939), (4001, 4299, 2126))
SHARES, PROCESSES = 24, 6

# ---- What the bits say. A field is (word, lowest bit, how many bits, {value: words}, fold): word -1 is the byte of bits of the command, 0 the first word behind the actor.
# A word that ends in _ or : still needs its object. The words are joined to the sentence of the command; with = in front they take its place. (words, [fields]) = these fields count only then. None = any other value, %d stands for it.
def bit(n, yes, no=''): return -1, n, 1, {0: no, 1: yes}, None
def bits(n, width, names): return -1, n, width, names, None
def word(i, n, width, names, fold=None): return i, n, width, names, fold
def some(v): return min(v, 1)
def end(v): return {0: 0, 0xffff: 2}.get(v, 1)

PART = {0: '', 1: 'for a part given by name', 2: 'for the part the script belongs to'}
JOIN = {0: 'and puts it into the variable', 1: 'and adds it to the variable', 2: 'and takes it away from the variable', 3: 'and multiplies the variable by it', 4: 'and divides the variable by it',
        5: 'and keeps the rest of the variable divided by it', 6: 'and joins it with the variable by "and"', 7: 'and joins it with the variable by "or"'}
IF = word(0, 24, 8, {0: '', 1: 'if a condition holds'}, some)
SCRIPTS = {0: '', 1: 'a script of the scene', 2: 'a script of the actor', 3: 'a script of the room', 4: 'a script of the actor that belongs to the day plan', 0xb: 'a script shared by all', 0xc: "a person's own script (c)",
           0xd: "a person's own script (d)", 0xf: 'the running part of a day plan', None: 'a script of kind %x'}
MOVED = bits(6, 2, {0: '', 1: 'as a second motion laid over the running one'})
LAID = bits(6, 2, {0: '', 1: 'the speed is meant for the motion laid over, a moment is not set then, all else still counts for the running one'})
MARK = {0: '', 1: 'takes the first mark off', 2: 'sets the first mark (his part of the day is broken off when its time is over)'}
MARK2 = {0: '', 1: 'takes the second mark off', 2: 'sets the second mark'}
WHOSE = {0: 'from the usual text file', 1: 'from the text file of the actor', 2: 'from the packs of the scene', 3: 'from the text file of the room'}
VALUE = {0: 'the place of the camera', 1: 'the place of the target of the camera', 2: 'the second factor of the zoom (+258)', 3: 'the zoom (+254)', 4: 'the roll', 5: 'the angle of view', 6: 'the opening of the lens', 7: 'the distance of focus',
         0xe: 'the colour of the sky', 0xf: 'the colour of the light all round'}
CLOCK = {0: 'the clock in use', 1: 'clock 0', 2: 'clock 1'}
LAYER = {None: 'in layer %d'}; MUSIC = {0: 'in place 0 (room)', 1: 'in place 1 (fight)', 2: 'in place 2 (scene)', None: 'in place %d'}
PLACE = {None: 'in place %d'}
WAITS = {1: ('time', 'so many 1/60 seconds'), 2: ('loading', 'files to be loaded'), 3: ('fade', 'a fade of the screen'), 4: ('message', 'a message'), 5: ('camera', 'the camera'), 6: ('actor', 'something an actor does'),
         7: ('script', 'another script'), 8: ('vibration', 'the vibration of the controller'), 9: ('room', 'a change of room or the night'), 0xa: ('part of the room', 'a part of the room'), 0xb: ('film', 'a film'),
         0xc: ('sprites', 'the movement of sprites'), 0xd: ('music', 'the music')}
TURN = bits(4, 2, {0: 'at once'})
AT = {0: 'a place given as three numbers', 1: 'somebody', 2: 'a part of the room', 3: 'a place given by its number', 6: 'where the stick points', 7: 'the way he goes', 8: 'fixed angles', 9: 'the way somebody else looks',
      0xa: 'the way a part of the room lies', 0xb: 'the way a place lies', 0xf: 'the turn he has and the given angles on top (without angles only a running turn ends)'}
AT_HEAD = {k: (AT[k], [word(0, 4, 1, {0: 'at once', 1: 'by gliding there'})]) for k in (0, 1, 2, 8)}; AT_HEAD[0xf] = 'straight ahead'
LONG = {1: 'for a time', 2: 'without end'}

CAMERAS = {0: 'camera moved by a motion (AnimCam)', 1: 'camera on rails (RailCam)', 2: 'camera of the fights (BttlCam)', 3: 'camera of the mirror (MirrCam)'}

COMMANDS = {
    0x00: ('Ends the script', []),
    0x01: ('Turns into another script:', [bits(0, 4, SCRIPTS), bit(4, '(that actor is named)'), IF]),
    0x02: ('Jumps', [IF]),
    0x03: ('', [bits(6, 2, {0: 'Waits for_', 1: 'Notes a wait that does not hold the script up, for_', 2: 'Only asks whether it would have to wait (answer in variable 44d), for_', 3: 'Drops all waits of this script for_'}),
                word(0, 0, 16, {k: v[1] for k, v in WAITS.items()})]),
    0x04: ('Starts another script:', [bits(0, 4, SCRIPTS), bit(4, '(that actor is named)'), IF, bit(7, 'and waits until it is done')]),
    0x05: ('Ends the script if a condition holds', []),
    0x06: ('Orders the file of a scene', [bit(0, 'into the second place for scenes')]),
    0x0a: ('', [bits(0, 6, {1: '=Goes back to the field at the end of a fight', 2: '=Begins the fight that was described', 3: '=Begins the pause menu', 4: '=Begins the map menu', 5: '=Goes back to the title',
                            6: '=Begins the fight that was described, without the zoom'})]),
    0x0b: ('Stops another script:', [bits(0, 4, SCRIPTS), bit(4, '(that actor is named)'), IF]),
    0x0d: ('Jumps to a label', [bits(0, 3, {0: 'by a plain number', 1: 'by flags read as a number', 2: 'by a variable', 3: 'by the second of the day'}), bit(3, 'only to the exact one', 'or to the last one below'),
                                bits(5, 3, {0: '(labels for tables)', 1: '(labels for seconds of the day)', 2: '(labels for parts of the day plan)', 3: '(labels for moments of a motion)', 7: '(labels for a stop)'})]),
    0x0e: ('Tells the one who listens to the script a number; nobody ever listens', []),
    0x0f: ('Does nothing; without bit 31 the script stops here until its waits are over, at least until the next picture', []),
    0x10: ('Sets or clears_', [bits(0, 4, {0: 'one flag', None: 'one flag and the next %d as one number'})]),
    0x11: ('', [bit(0, '=Puts the noted state of the picture back', '=Notes the state of the picture and may change it')]),
    0x12: ('', [bits(2, 2, {0: 'Sets_', 1: 'Puts into a variable_', 2: 'Sets from a variable_'}), bits(0, 2, CLOCK), bit(4, 'and the day plans of the people follow')]),
    0x13: ('', [bits(6, 2, {0: 'Leaves going or standing as it is:', 1: 'Stops_', 2: 'Lets run_'}), bits(0, 2, CLOCK), bit(5, 'and uses this clock from now on')]),
    0x14: ('', [word(0, 0, 3, {0: '=Sets a value', 1: '=Adds to a value', 2: '=Takes away from a value', 3: '=Multiplies a value', 4: '=Divides a value (by 0 gives 0)', 5: '=Keeps the rest of a division (by 0 gives 0)',
                               6: '=Joins a value by "and"', 7: '=Joins a value by "or"'})]),
    0x15: ('Changes_', [bit(0, 'the actor the script belongs to (does nothing in a script of an actor)'), bit(7, '(his number comes from a variable)'), bit(1, 'the part the script belongs to')]),
    0x16: ('Begins the description of a fight', []),
    0x17: ('Adds a fighter to the fight, of either side', []),
    0x18: ('', [bits(0, 2, {0: ('=Takes somebody out of the party_', [bit(7, 'even if he must stay')]), 1: ('=Takes somebody into the party_', [bit(7, 'who then must stay')]), 2: '=Makes somebody the leader',
                            3: '=Gives somebody the sign on his card in the pause menu, and takes it from the others'})]),
    0x19: ('', [bits(1, 2, {0: ('=Gives a thing', [bit(5, 'with one more word: its bit 0 = not for sale and may be left behind'), bit(6, 'the number of the thing comes from a variable'), bit(7, 'the count comes from a variable')]), 1: ('=Takes a thing away', [bit(6, 'the number of the thing comes from a variable'), bit(7, 'the count comes from a variable')]), 2: ('=Puts the number of the n-th thing somebody has into a variable (n counts from 0)', [bit(7, 'n comes from a variable')]),
                            3: '=Takes all things away'})]),
    0x1a: ('Treats what is worn:', [bit(1, 'puts a thing in or out of use'), bits(6, 2, {0: '', 1: 'takes the figures off', 2: 'shows the figures', 3: 'hides the figures'}), (-1, 6, 2, {0: '', None: '(for a person those of all he has in use in the group, for others only that of this thing)'}, None)]),
    0x1c: ('Notes for the way back:', [bit(0, 'the room'), bit(1, 'the way in'), bit(2, 'the exact place'), bit(3, 'the turn')]),
    0x1d: ('Sets the speed of the whole game', []),
    0x1e: ('Orders a bundle of files', [bit(0, '=Drops the bundle of files'), bits(4, 3, PLACE)]),
    0x1f: ('The whole game stands still for so many 1/60 seconds', []),
    0x20: ('', [bits(6, 2, {0: '=Makes an actor if it is not there yet, and loads what the word names, also for one who was there', 1: '=Makes a new copy of an actor, with what the word names', 2: '=Orders or gives back files of an actor and makes nobody'})]),
    0x21: ('', [word(0, 0, 1, {0: '=Gives back the model, the scripts or the motions of an actor', 1: ('=Takes an actor away', [bit(7, 'with all that hangs on it')])})]),
    0x22: ('', [bit(7, 'Hides an actor (a model he has not got yet is made, hidden)', 'Shows an actor (a model he has not got yet is made)'), bit(6, 'with all that hangs on it'), bit(1, 'he rests while he is out of the picture'), bit(2, 'the way in his motion does not move him')]),
    0x23: ('', [word(1, 24, 8, {0: ('Changes the usual motion (stand, walk)', [bit(1, 'blending over a given time'), bit(4, 'at a given speed')]), 1: ('Plays a motion', [MOVED, bit(1, 'blending over a given time'), bit(2, 'from a given moment on'), bit(3, 'up to a given moment'),
                bit(4, 'at a given speed'), bit(5, 'and repeats it so many times')])}, some)]),
    0x24: ('Changes the running motion:', [word(0, 0, 2, {0: '', 1: 'its speed', 2: 'the length of its step, so that it runs as fast as he gets on'}), word(0, 2, 1, {0: '', 1: 'the moment it is at'}),
                                          word(0, 3, 2, {0: '', 1: 'its way does not move him', 2: 'its way moves him'}), word(0, 5, 2, {0: '', 1: 'its turn does not turn him', 2: 'its turn turns him'}), LAID]),
    0x25: ('Stops a motion', [bits(6, 2, {0: '', 1: 'but only the one laid over'})]),
    0x26: ('Hangs an actor_', [(-1, 4, 1, {0: ('', [bit(1, 'on an actor who is named', 'on the own actor')]), 1: 'on a part of the room'}, None), bits(2, 2, {0: '', 1: 'at a part given by name', 2: 'at the part the script belongs to'}), bit(5, 'so that it keeps its place'),
                              bit(6, 'without tying its node'), bit(7, 'without tying its model')]),
    0x27: ('Takes an actor off what it hangs on', [bit(4, 'so that it keeps its place'), bit(6, 'the node stays tied'), bit(7, 'the model stays tied')]),
    0x28: ('Gives an actor a route', [bit(1, 'distances without the height'), bit(2, 'he does not turn on the way'), bit(3, 'the speeds of the points count, not the way in the motion'), bit(4, 'he also tilts up and down')]),
    0x29: ('', [bits(1, 2, {0: '=Lets the movement go on', 1: '=Holds the movement', 2: '=Ends the movement'})]),
    0x2a: ('', [bits(4, 4, {0: ('=Walks the route', [word(0, 0, 2, {0: 'from so many percent on', 1: 'from as many percent on as a variable says', 2: 'from where the day plan says'})]),
                            2: '=Swings an actor', 3: '=Throws an actor the way he looks, with speed, angle, gravity and bounce',
                            4: ('', [word(0, 0, 8, {0: '=Ends the following', 1: ('=Follows at a fixed distance', []), 2: ('=Follows and stays at most so far away', []), 3: ('=Follows as on a spring', []),
                                                    4: ('=Follows by a part of the way each time', []), 0xff: '=Changes only the values of the following'})]),
                            5: '=Pushes an actor', 6: '=Throws an actor so that he lands at a place', 7: '=Adds a throw to the movement', 8: '=Moves an actor towards the camera or away from it'})]),
    0x2b: ('', [bits(6, 2, {0: '=Frees the motions of one of the eight places', 1: '=Makes the motions of one of the eight places ready, their curves are read when needed',
                            2: '=Makes the motions of one of the eight places ready and reads every curve'})]),
    0x2c: ('Drawing with the alpha mark of the graphics chip_', [bit(7, 'off', 'on'), bit(6, 'also for all that hangs on him')]),
    0x2d: ('', [word(0, 16, 16, {0: ('', [word(0, 9, 1, {0: '=Ends the turning of the body', 1: '=Ends the looking of the head'})]), None: ('', [
        word(0, 9, 1, {0: ('Turns the body to_', [word(0, 0, 4, AT), word(0, 4, 2, {0: 'at once and keeps to it for a time', 1: 'little by little and keeps to it for a time', 2: 'evenly in so many 1/60 seconds', 3: 'along a smooth curve in so many 1/60 seconds'})]),
                       1: ('Turns the head to_', [word(0, 0, 4, AT_HEAD)])})])}, some)]),
    0x2e: ('Does nothing', []),
    0x2f: ('Changes bits of the body', [bit(1, 'his height no longer counts from the ground of the room', 'his height counts from the ground of the room')]),
    0x30: ('', [word(0, 0, 16, {0: 'Puts an actor', 1: 'Lets an actor glide'}, some), bits(5, 3, {0: 'to where the own actor is', 1: 'to where an actor is who is named', 2: 'to a part of the room', 3: 'to a place given by its number', 4: 'to a point given as three numbers'}),
                bits(1, 2, {0: '', 1: 'at a part given by name', 2: 'at the part the script belongs to'}), bits(3, 2, {0: '', 1: 'with an offset along the axes', 2: 'with an offset turned with it'})]),
    0x31: ('Changes values of the figure', []),
    0x32: ('Fades an actor: colour, opacity or size (a time below 0 ends such fades)', [bits(1, 2, PART), bit(3, '(turned round: for all but that one)'), bit(4, 'the time comes from a variable')]),
    0x33: ('Changes the eyes:', [bit(1, 'which picture they show'), bit(2, 'how they look')]),
    0x34: ('Changes the expression, the lids and the mouth', []),
    0x35: ('Lets an actor go away by itself', [bit(4, 'when all conditions are met', 'when one condition is met')]),
    0x36: ('Asks a value of an actor', [bits(1, 2, PART), bits(2, 3, JOIN)]),
    0x37: ('', [word(0, 16, 8, {1: ('', [word(0, 24, 8, {0: '=Changes a trail between two parts', 1: '=Begins a trail between two parts', 2: '=Removes a trail', 3: '=Begins a trail anew where he is now'})]),
                                2: ('', [word(0, 24, 8, {0: '=Changes a flat patch on a part', 1: '=Begins a flat patch on a part', 2: '=Removes a flat patch'})]),
                                0xff: ('', [word(0, 24, 8, {1: '=Switches the footsteps on', 2: '=Switches the footsteps off'})])}), bit(5, 'with two more values')]),
    0x38: ('Lets a named source in the model give off particles', []),
    0x39: ('', [bit(7, '=Takes actors off the list of those on stage; without any the list is dropped', '=Puts actors on the list of those on stage; all others are hidden'), bits(5, 2, {0: '', 1: 'the change comes at once', 2: 'the change comes by fading'})]),
    0x3a: ('Ties an actor or a part of it (or ends the tie, when the second byte of the first word is 1)_', [bit(3, 'to an actor who is named', 'to the own actor'), bits(4, 2, {0: '', 1: 'at a part given by name', 2: 'at the part the script belongs to'})]),
    0x3b: ('Damps hair and cloth for a time', []),
    0x40: ('Orders the file of a room_', [bits(0, 2, {None: 'for place %d'}), bit(7, 'its number comes from a variable')]),
    0x41: ('Lets the people of this room come in', []),
    0x42: ('Starts the room', [bit(0, 'the leader goes to the way in'), bit(1, 'its first script starts and is waited for'), bit(3, 'only if it was not started yet')]),
    0x43: ('Drops the room', [bits(0, 2, PLACE)]),
    0x44: ('Changes to the room ordered into place 1 and waits until that is done', [bit(0, 'the old one is dropped'), bit(1, 'actors from number 1000 on and copies go too, unless they hang on something'), bit(2, 'after a fade to black'), bit(4, 'the leader goes to the way in'), bit(5, 'its first script starts'),
                                           bit(7, 'only if it was not started yet')]),
    0x45: ('Moves_', [bits(3, 2, {0: 'the whole room (only its moment is set; an end or a speed is not looked at)', 1: 'a part of the room given by name', 2: 'the part of the room the script belongs to'}), bit(0, 'from a given moment on'), bit(1, 'up to a given moment'),
                     bit(2, 'at a given speed or as an actor moves')]),
    0x46: ('Ends the movement of_', [bits(0, 2, {0: 'the whole room', 1: 'a part of the room given by name', 2: 'the part of the room the script belongs to'}), bit(5, 'and of all below it')]),
    0x47: ('', [bit(0, 'Hides_', 'Shows_'), bits(6, 2, {0: 'the whole room', 1: ('a part of the room given by name', [bit(1, 'with all below it')]), 2: ('the part of the room the script belongs to', [bit(1, 'with all below it')])}),
                bits(4, 2, {0: '', 1: 'its shadows go off', 2: 'its shadows go on'})]),
    0x48: ('Switches a piece of the floor and the object that belongs to it_', [bit(7, 'off', 'on'), bits(0, 2, LAYER)]),
    0x49: ('Moves a piece of the floor', [bits(0, 2, LAYER)]),
    0x4a: ('', [word(0, 0, 32, {0: '=Ends the swinging of the room', 1: '=Lets the whole room swing'}, some)]),
    0x4b: ('Sets the speed of the movement of_', [bits(0, 2, {0: 'the whole room', 1: 'a part of the room given by name', 2: 'the part of the room the script belongs to'}), bit(5, 'and of all below it')]),
    0x4c: ('', [word(0, 0, 4, {0: '=Does nothing', 1: '=Does nothing (left over)', 2: '=Sets the 64 bits for the doors of the room', 4: '=Chooses which set of light and colours by the hour the room uses, 0 = the first', 8: '=Sets the room to be used for fights'})]),
    0x4d: ('Fades a thing of the room: colour, opacity or size (a time below 0 ends such fades of all things)', [bits(1, 2, PART), bit(3, '(turned round: for all but that one)'), bit(4, 'the time comes from a variable')]),
    0x4e: ('Asks a value of a part of the room', [bits(3, 2, PART), bits(0, 3, JOIN)]),
    0x4f: ('', [bits(5, 3, {0: '=Lets walls between camera and actor go clear (a slip takes person 2)', 1: '=Lets walls round a point beside the camera go clear', 5: '=No wall goes clear any more', 6: '=Walls may go clear again',
                            7: '=Ends that walls go clear'})]),
    0x50: ('Chooses the camera and the target of the room (number ffff leaves one as it is):', [bits(0, 2, CAMERAS), bits(2, 2, {k: v.replace('camera', 'target') for k, v in CAMERAS.items()})]),
    0x51: ('', [bits(0, 4, {0: '=Nobody leads the camera', 1: ('=The camera of the fights leads', [bit(4, 'its height counts from the root of the room'), bit(5, 'it comes closer at walls'), bit(6, 'the stick turns it'),
                                                                                                    bit(7, 'angle, distance and height stay as they were')]),
                            2: '=Is refused', 3: ('=The rails of the room lead the camera', [bit(4, 'and its target')]), 4: '=Is refused', 5: '=The camera is fastened to what it follows', 6: '=Leaves the lead of the camera as it is',
                            0xe: '=The camera hangs on its target', 0xf: '=The camera no longer hangs on its target'})]),
    0x52: ('Puts_', [bits(0, 2, {0: '', 1: 'the camera to a point', 2: 'the camera round its target (angle, distance, height: those the first word names)'}), bit(2, 'the target to a point'), bit(3, 'and says how much lower it gets at walls'),
                    bit(4, 'and sets its greatest turning speeds')]),
    0x53: ("Plays the room's own camera motion", [bit(7, '(for the camera)'), bit(6, '(for its target)'), bit(0, 'from a given moment on'), bit(1, 'up to a given moment'), bit(2, 'at a given speed'), bit(5, 'over and over again')]),
    0x54: ('Moves_', [bit(0, 'the target', 'the camera'), bits(5, 3, {0: 'to where a camera of the room stands', 1: 'to where a target of the room stands', 2: 'to a point given as three numbers', 3: 'to an actor', 4: 'to a part of the room',
                                                                    5: 'to a place given by its number'}), bit(1, 'evenly', 'smoothly'), bits(2, 2, {0: '', 1: 'with an offset along the axes', 2: 'with an offset turned with it'})]),
    0x55: ('Lets the target of the camera follow somebody, or changes how it does', [bits(1, 2, {0: '', 1: '(a part of him given by name)', 2: '(the part of him the script belongs to)'}), bit(5, 'the added turn comes before his own')]),
    0x56: ('Leads along a list of keys:', [bits(4, 4, {k: v for k, v in VALUE.items() if k < 8}), bit(1, 'straight from key to key', ('smoothly', [bit(2, 'no gentle start'), bit(3, 'no gentle end')]))]),
    0x57: ('Shakes_', [bits(0, 2, {1: 'the camera', 2: 'the target of the camera', 3: 'the camera and its target'})]),
    0x58: ('Ends the shaking of_', [bits(0, 2, {1: 'the camera', 2: 'the target of the camera', 3: 'the camera and its target'})]),
    0x59: ('Changes_', [bits(4, 4, VALUE), bit(3, 'from a given value'), bit(1, 'evenly'), bit(2, 'no gentle start')]),
    0x5a: ('Blur by distance_', [bit(0, 'on', 'off'), bit(1, 'the stronger kind'), bit(2, 'the focus follows the target')]),
    0x60: ('Orders a flat picture (number 0 only frees the place)', [bits(0, 5, PLACE)]),
    0x61: ('Orders a file of flat animations (number 0 only frees the place)', [bits(0, 5, PLACE)]),
    0x62: ('Sets a sprite', [bits(0, 2, LAYER)]),
    0x63: ('Hides_', [bit(7, 'all sprites', 'a run of sprites'), bits(0, 3, LAYER), bit(6, 'and stops their animations')]),
    0x64: ('Starts a flat animation', [bits(0, 2, LAYER), bits(2, 5, {None: 'from the file in place %d'}), bit(7, 'shifted')]),
    0x65: ('Stops a flat animation (number 0 or one that is not found: all of every file)', [bits(2, 5, {None: 'from the file in place %d'})]),
    0x66: ('Sets the order of drawing', [bits(0, 2, LAYER)]),
    0x67: ('', [bits(4, 4, {0: ('', [word(0, 16, 1, {0: '=Fades the screen in', 1: ('=Fades the screen out', [word(0, 17, 1, {0: 'and it is bright again at once', 1: 'and the colour stays'})])}), word(0, 18, 1, {0: '', 1: 'the colour is given in a word of its own'})]),
                            1: ('=Crosses over from the old picture', [word(0, 16, 1, {0: '', 1: 'after a wait'})]), 2: '=Zooms into the old picture (begins it or lets it end)'})]),
    0x68: ('', [bit(0, 'Sets how much the new picture counts when the last one is mixed into it (1 = only the new one, 0 = off)'), bit(1, 'Sets the after-image')]),
    0x69: ('Sets where the sprites take their picture from:', [bits(3, 5, {None: 'the texture place %d'}), bits(0, 3, LAYER)]),
    0x6a: ('Changes a sprite over a time:', [bits(4, 4, {0: 'the place in the picture', 1: 'the colour', 2: 'the place', 3: 'the scale', 4: 'the turn'}), bits(0, 2, LAYER)]),
    0x70: ('Plays music', [bits(0, 2, MUSIC), bit(6, 'from memory'), bit(7, 'the piece goes with the time of day')]),
    0x71: ('Goes back to the music that was noted', [bits(0, 2, MUSIC)]),
    0x72: ('Ends the music', [bits(0, 2, MUSIC), bit(7, 'and notes the piece')]),
    0x73: ('Changes the volume of the music', [bits(0, 2, MUSIC)]),
    0x74: ('', [bits(0, 5, {0: '=Does nothing', 9: '=Loads the set of sounds for all', 0x1f: '=Notes which scene is meant for speech', None: 'Loads a set of sounds into place %d'})]),
    0x75: ('Plays a sound', [bits(6, 2, {0: 'flat', 1: ('at an actor', [bits(1, 2, {0: '', 1: '(at a part of him given by name)', 2: '(at the part of him the script belongs to)'})]), 2: ('at a part of the room', [bits(1, 2, {0: '(its root)', 1: 'given by name', 2: 'namely the one the script belongs to'})])})]),
    0x76: ('Stops_', [bits(4, 4, {1: ('the sounds of scripts:', [word(0, 24, 2, {0: 'all', 1: 'those of the script named', 2: 'its own'})]), 3: ('the sounds of actors:', [word(0, 24, 2, {0: 'all', 1: 'those of the actor named', 2: 'its own'})]),
                                 4: 'the noises of the room and of steps (kind 4)', 5: 'the sounds of kind 5', 0xf: 'all sounds'}), bit(0, 'only those with the number given')]),
    0x78: ('Sets the echo of the room_', [bits(0, 4, {None: 'to row %d of the table'})]),
    0x79: ('Sounds are heard_', [bits(0, 3, {0: 'from where they were heard before', 1: 'from the own actor', 2: 'from an actor', 3: 'from a part of the room', 4: 'from the camera', 5: 'from a point'}), bits(3, 2, {0: '', 1: '(the part given by name)', 2: '(the part the script belongs to)'}), bit(5, 'with the distance of the ear and the reach given'),
                                bit(6, 'the place is taken once', 'the place is followed')]),
    0x7a: ('', [bit(0, '=Sounds that were muted are heard again', '=Mutes all sounds that play')]),
    0x7c: ('Plays a film as a flat picture', []),
    0x7d: ('Ends the film', []),
    0x80: ('Orders a file of vibrations', []),
    0x81: ('Plays an entry of a list of vibrations', [bits(0, 3, {0: 'of the actor', 1: 'of the room', 2: 'of the script', 3: 'of the ordered file'})]),
    0x82: ('Stops the vibration', []),
    0x83: ('Lets the controller vibrate', []),
    0x88: ('Orders a text file into place 1', []),
    0x89: ('Starts a message', [bits(1, 2, WHOSE), bit(6, 'the black bars come in'), bit(7, 'the bars go out when it ends')]),
    0x8a: ('Black bars_', [bits(0, 2, {0: 'slide out', 1: 'slide in', 2: 'the other way round than now'}), bit(7, 'at once')]),
    0x8b: ('', [bits(6, 2, {0: '=Hides the live portrait', 1: ('=Shows the live portrait of an actor', [bits(1, 1, {None: 'in place %d'}), bits(4, 2, {None: 'with camera %d of his file'})]), 2: ('=Lets the live portrait leave', [bit(2, 'over a given time')])})]),
    0x8e: ('Sets place, colour and order for text on the screen', []),
    0x8f: ('', [bits(5, 3, {0: '=Writes a text straight on the screen', 1: '=Writes a variable as a number on the screen', 7: '=Removes the text on the screen'})]),
    0xa0: ('', [bits(0, 6, {1: '=The throw that was set begins', 3: '=The next blow of a chain begins if it was asked for, else the chain is over', 4: '=The own actor is held in the air', 5: '=The own actor is let down', 7: ('', [bit(7, '=The foot of the kick is there', '=The foot of the kick is no longer there')]),
                            8: ('', [bit(7, '=Nobody can talk to the own actor; a person cannot be kicked then either', '=One can talk to the own actor again')]), 9: ('', [bit(7, '=Nobody can kick the own actor; one cannot talk to a person then either', '=One can kick the own actor again')]),
                            0xb: ('', [word(0, 0, 8, {0: '=A blow begins', 1: '=A blow ends'}, lambda v: v == 0xff), word(0, 26, 1, {0: '', 1: '=Somebody is hit at once, without a blow'})]),
                            0xc: ('', [bit(7, '=Blows go through the own actor', '=Blows hit the own actor again')]), 0xd: '=The time for preparing the big spell begins'})]),
    0xa1: ('Does nothing', []),
    0xc0: ('Gives a person another day plan', []),
    0xc1: ('', [bits(1, 1, {0: '=Notes that a person is in room 0', 1: ('=Notes the room a person is in', [bit(2, 'its number comes from a variable')])}), bit(7, 'the leader really goes there; anybody else gets no room, he comes along into every room Jack enters')]),
    0xc2: ('Does nothing', []),
    0xc3: ('When he is kicked or spoken to he_', [bits(6, 2, {0: 'stops and turns round', 1: 'only looks', 2: 'takes no notice', 3: 'does not answer'}), bits(2, 2, MARK), bits(4, 2, MARK2)]),
    0xc4: ('Sets the clothes and motions a person has when he next comes in', [bit(7, 'his model is not loaded')]),
    0xc5: ('The night passes and Jack wakes at the time given', [bits(0, 2, {0: 'without the scene of going to bed and waking', 1: 'with the scene of going to bed and waking, the screen fades before and after it', 2: 'with the scene of going to bed and waking, no fade'})]),
    0xc6: ('One person follows another', [bit(1, '(he is named)'), bit(2, '=A person follows nobody any more')]),
    0xc7: ('', [bit(1, '=Gives a person a figure that goes with him', '=Takes away the figure that goes with a person'), bits(6, 2, PLACE)]),
    0xd0: ('Makes an actor a fighter or changes one', [bit(1, 'he belongs to the one named'), bit(2, 'the number of the blow struck now is added'), bit(3, 'with a target'), bit(4, 'with side, leader and marks')]),
    0xd1: ('Fits_', [bits(1, 2, {0: 'a whole actor', 1: 'a part given by name', 2: 'the part of the script itself'}), bit(3, 'to the size of another actor', 'to the size of the own actor')]),
    0xd2: ('', [bits(2, 6, {0: '=Makes a list of fighters and says how many', 1: '=Gives an entry of the list of fighters', 2: '=Looks for one free place for a fighter and says whether there is one', 3: '=Gives the free place that was found',
                            4: '=Makes a list of what hangs on him and says how many', 5: '=Gives an entry of the list of what hangs on him'}), bit(1, 'a variable says which')]),
    0xd3: ('Makes a copy of an actor', []),
    0xd4: ("Works out how far apart two actors must stand so that their bodies are the given distance apart, and puts it into z of the script's own place", [bit(0, '(the first is named)'), bit(1, '(the second is named)')]),
    0xd5: ('', [bit(7, ('=Ends an effect', [bit(0, 'of the actor named', 'of the own actor'), bit(1, '(a second actor is named but not looked at)')]), ('=Starts an effect', [bit(0, 'by the actor named', 'by the own actor'), bit(1, 'on the actor named', 'on the own actor')]))]),
    0xd6: ('Tells the brain of a fighter something', [bit(7, 'only the part in use')]),
    0xe0: ('Notes for an actor the number of the flag that says he stands there', []),
    0xe1: ('', [bits(0, 2, {0: '=Asks how many flags a group has', 1: '=Asks how many flags of a group are on', 2: '=Asks how many flags of a group are on at the start'})]),
    0xe2: ('Switches flags of a group at random until as many are on as a variable says', []),
    0xf0: ('', [word(-2, 0, 3, {0: '=Label for a table of jumps', 1: '=Label for a second of the day', 2: '=Label for how much of a part of the day plan is over', 3: '=Label for a moment of a motion',
                                7: '=Label where the script goes when it is stopped'})]),
    0xff: ('Does nothing', [])}

# ---- Single bits of the words behind a command, each with a row of its own: (word, lowest bit, how many, {value: sentence}), last one: when it counts.
def marks(i, names): return [(i, n, 1, {1: s}, None) for n, s in names.items()]
FADE = {0: 'the colour to begin with is given', 1: 'a colour follows', 2: 'the colour changes along a smooth curve', 5: 'the opacity to begin with is given', 6: 'an opacity in the colour follows', 7: 'the opacity changes along a smooth curve',
        10: 'the size to begin with is given', 11: 'a size follows', 12: 'the size changes along a smooth curve', 13: 'the share of the palettes to begin with is given', 14: 'a share of a blend of palettes follows',
        15: 'the share changes along a smooth curve', 16: 'the opacity of the whole to begin with is given', 17: 'an opacity of the whole follows', 18: 'it changes along a smooth curve', 28: 'again and again', 30: 'also all below the part'}
MOTION = {0: 'at once', 1: 'the way in the motion moves him', 2: 'the turn in the motion turns him', 3: 'not a second time', 5: 'without the script of the motion'}
SWING = {0: 'swings along x', 1: 'swings along y', 2: 'swings along z', 3: 'half waves', 4: 'the speed changes only once a wave', 5: 'the size changes only once a wave', 6: 'ends when the size changes its sign', 7: 'begins at the full swing'}
WORDS = {
    0x04: marks(0, {16: 'hands over the actor', 17: 'hands over the part', 18: 'hands over the variables', 19: 'hands over the place'}),
    0x11: marks(0, {0: 'switches and clocks', 1: 'drawing groups of the room and stop mark of the camera', 2: 'colour of the room', 3: 'glow', 4: 'groups of the actors', 5: 'hidden actors', 6: 'whether the room is hidden', 7: 'the camera',
                    8: 'the windows'}),
    0x16: [(1, 0, 1, {1: 'surprise attack'}, None), (1, 1, 1, {1: 'a lesson: a win makes Jack master of his kind of weapon'}, None)],
    0x17: [(2, 0, 4, {0: 'side of the party', 1: 'side 1', 2: 'side 2', 3: 'side 3', 0xf: "nobody's side"}, None)] + marks(2, {22: 'the two motion sets change places', 23: 'cannot be hurt', 24: 'its voices are loaded',
           25: 'its blows never miss by chance', 26: 'the fight has no consequences for this person', 27: 'full HP at the start'}) + [(2, 4, 4, {1: 'is a leader'}, None), (2, 8, 4, {0xf: 'no ailment takes hold', None: 'brings ailment %d along'}, None)],
    0x1a: [(0, 16, 8, {0: 'out of use', 1: 'in use, what was in use of the group is taken off', None: 'in use, nothing is taken off'}, lambda b, p: b & 2)],
    0x20: marks(0, {0: 'the model', 1: 'the file with scripts', 2: 'motions for place 0', 3: 'motions for place 1', 4: 'motions for place 2', 5: 'motions for place 3', 6: 'motions for place 4', 7: 'motions for place 5', 8: 'motions for place 6',
                    9: 'motions for place 7', 10: 'the brain'}),
    0x21: [(0, n, 1, {1: s}, lambda b, p: not p[0] & 1) for n, s in {1: 'gives the model back', 2: 'gives the file with scripts back', 3: 'gives the motions of place 0 back', 4: 'gives the motions of place 1 back', 5: 'gives the motions of place 2 back',
           6: 'gives the motions of place 3 back', 7: 'gives the motions of place 4 back', 8: 'gives the motions of place 5 back', 9: 'gives the motions of place 6 back', 10: 'gives the motions of place 7 back'}.items()],
    0x23: marks(0, MOTION) + [(0, n, 1, {1: s}, lambda b, p: p[1] >> 24 and not b >> 6) for n, s in {17: 'hands the part to the script of the motion', 18: 'hands the variables to it', 19: 'hands the place to it'}.items()],
    0x2d: marks(0, {6: 'an angle up and down is given (without this bit the body does not turn that way)', 7: 'an angle sideways is given (without this bit the body does not turn that way)', 8: 'an angle of roll is given', 10: 'an offset follows',
                    11: 'the offset is turned with the target (for the head a slip leaves it out)', 12: 'its speed and the time in which the speed changes are given', 13: 'the given angles come before the turn that was found'}),
    0x2f: [(0, n, 1, {1: s}, None) for n, s in {0: 'bumps into others', 1: 'is held by the ground', 2: 'is held by walls', 3: 'starts events'}.items()],
    0x30: marks(0, {16: 'at the height of the ground'}) + [(0, 17, 1, {1: 'along a curve'}, lambda b, p: p[0] & 0xffff), (0, 18, 1, {1: 'the number is the time, not the speed'}, lambda b, p: p[0] & 0xffff)],
    0x31: marks(0, {0: 'the shares of the neck bones', 1: 'how far the head turns up', 2: 'how far the head turns down', 3: 'how far the head turns sideways', 4: 'a value nobody reads', 5: 'the speed of turning', 6: 'no walking while so much of the turn is left',
                    7: 'the shortest pause between two blinks', 8: 'a word that is skipped', 9: 'from where one can talk to him', 12: 'the size of the body'}) + [(0, 10, 2, {1: 'footsteps are heard', 2: 'footsteps are silent'}, None)],
    0x32: marks(0, FADE) + marks(0, {29: 'also all that hangs on him', 31: 'also his copies'}),
    0x33: [(0, 8, 8, {0: 'still', 1: 'wander', 2: 'dart', 3: 'look at a point', 4: 'go with the head', 5: 'as before'}, lambda b, p: b & 4)],
    0x35: marks(0, {0: 'after a time', 1: 'when a motion is over', 2: 'when a fade of the colour is over', 3: 'when a fade of the opacity is over', 4: 'when the particles are gone'}),
    0x36: [(0, 16, 8, {0: 'whether it is hidden', 1: 'x in the world', 2: 'y in the world', 3: 'z in the world', 4: 'own x', 5: 'own y', 6: 'own z', 7: 'turn up and down in the world', 8: 'turn sideways in the world', 9: 'roll in the world',
                        10: 'own turn up and down', 11: 'own turn sideways', 12: 'own roll', 14: 'the number its motion holds for scripts now'}, None)],
    0x45: marks(0, {1: 'also all below the part', 2: 'those below use the times found for this part', 3: 'begins again when it already moves', 4: 'the numbers are marks in the curve, not times', 15: 'an actor drives it'})
          + [(0, 16, 16, {0: 'once', 0xffff: 'for ever', None: 'more than once'}, None)],
    0x4d: marks(0, FADE),
    0x4e: [(0, 16, 8, {0: 'whether it is hidden', 1: 'x in the room', 2: 'y in the room', 3: 'z in the room', 4: 'own x', 5: 'own y', 6: 'own z', 7: 'turn up and down in the room', 8: 'turn sideways in the room', 9: 'roll in the room',
                        10: 'own turn up and down', 11: 'own turn sideways', 12: 'own roll', 13: 'the time its motion is at', 14: 'the number its motion holds for scripts now'}, None)],
    0x52: [(0, n, 1, {1: s}, lambda b, p: b & 3 == 2) for n, s in {0: 'the angle', 1: 'the angle counts from where the target looks', 2: 'the distance', 3: 'the height', 4: 'the whole distance'}.items()],
    0x55: [(0, 0, 1, {0: 'who is followed, and how long', 1: 'who is followed stays'}, None)] + marks(0, {1: 'an offset', 2: 'the offset turns with him', 3: 'a turn', 4: 'how much he counts', 5: 'smallest and largest height of the target'}),
    0x57: marks(0, SWING) + [(0, 8, 2, {0: 'lasts a time in 1/60 s', 1: 'lasts a number of waves', 2: 'lasts without end', 3: 'lasts without end'}, None)],
    0x62: marks(0, {0: 'the switches of the sprite', 1: 'its order of drawing', 2: 'its place', 3: 'the colours of its picture', 4: 'its place in the picture', 5: 'its middle', 6: 'its size', 7: 'its colour', 8: 'its scale', 9: 'its turn',
                    10: 'how it is blended', 11: 'whether it is smoothed'}),
    0x68: [(0, n, 1, {1: s}, lambda b, p: b & 3 == 2) for n, s in {8: 'its opacity', 9: 'the share that is kept', 10: 'a colour for the new picture', 11: 'a colour for the old picture', 12: 'the movement of the four edges'}.items()],
    0x6a: marks(0, {28: 'along a smooth curve', 29: 'backwards'}) + [(0, 30, 2, {0: 'stops at the end', 1: 'begins again at the end', 2: 'goes back and forth'}, None)],
    0x75: [(0, 16, 5, {0xf: "the person's own set", 0x1d: 'speech of the scene (1d)', 0x1e: 'speech of the scene (1e)', 0x1f: 'speech (1f)', None: 'set of sounds %d'}, None), (0, 21, 3, {1: "is one of the script's sounds", 3: "is one of the actor's sounds", 2: 'is speech (kind 2)', 4: 'is a noise of the room or of steps (kind 4)',
            None: 'is one of the sounds of kind %d'}, None)],
    0xa0: [(0, 24, 1, {1: 'somebody else than the own actor strikes'}, lambda b, p: b & 63 == 11), (0, 25, 1, {1: 'the one who is hit is named'}, lambda b, p: b & 63 == 11)]}

CONDITIONS = {
    0: ('always', 'Always holds'), 1: ('flags', 'Asks one flag or several flags as a number'), 2: ('variable', 'Asks a variable'), 3: ('buttons', 'Asks the buttons'), 4: ('clock', 'Asks the calendar'), 5: ('answer', 'Asks a message'),
    6: ('near', 'Two are within a distance'), 7: ('actor value', 'Asks a value of an actor'), 8: ('group', 'Asks what somebody is'), 9: ('facing', 'Asks where somebody looks'), 0xa: ('script', 'Asks for a script'),
    0xb: ('ground', 'Asks a number of the ground'), 0xc: ('room', 'Asks for a room'), 0xd: ('day plan', 'Asks for a day plan'), 0xe: ('has a model', 'Somebody is there, has his model and is not hidden'), 0xf: ('last fight', 'Asks how the last fight went'),
    0x10: ('things', 'Asks things'), 0x11: ('wall', 'A wall lies in between'), 0x12: ('height', 'Asks the height over the floor'), 0x13: ('hits landed', 'Asks how many hits of the present attack have landed')}
COMPARED = {1, 2, 4, 5, 7, 0xb, 0x10, 0x12, 0x13}
GROUND = {0: 'first number of the ground', 1: 'second number of the ground', 2: 'door number of the ground', 3: 'first event number', 4: 'second event number', 5: 'third event number', 6: 'camera area'}
SUBFORMS = {
    1: {'one': 'One flag', 'several': 'Several neighbouring flags as one number'},
    3: {'any held': 'One of the buttons is held', 'any pressed': 'One of the buttons was just pressed', 'all held': 'All the buttons are held', 'all pressed': 'All the buttons were just pressed'},
    5: {'answer': 'The answer picked in a choice (1 = the first, 0 = left or time over)', 'time': 'How long the text has stood still for the choice or the wait, in 1/60 s'},
    6: {'actor': 'An actor is within a distance of another one', 'place': 'An actor is within a distance of a place', 'actor flat': 'An actor is within a distance of another one, the height does not count', 'place flat': 'An actor is within a distance of a place, the height does not count'},
    8: {'0': 'Somebody leads the party', '1': 'Somebody is in the party', '2': 'Somebody is a person', '3': 'Somebody is a creature (number 1001 to 1176)', '4': 'Somebody is a thing (number 2001 to 2250)',
        '5': 'Somebody is a weapon or something worn (number 3001 to 3186)', '6': 'Somebody is an effect (number 4001 to 4299)', '7': 'Somebody takes part in the fight'},
    9: {'direction': 'Somebody looks in a direction', 'actor': 'Somebody looks towards an actor', 'place': 'Somebody looks towards a place', 'actor same way': 'Somebody looks the same way as an actor',
        'place same way': 'Somebody looks the way a place is turned'},
    0xa: {'runs': 'A script runs', 'exists': 'A script exists', 'runs, of an actor': 'A script of a certain actor runs', 'exists, of an actor': 'A script of a certain actor exists', 'runs, number in a variable': 'The script whose number is in a variable runs'},
    0xb: dict([('%d' % k, 'Under an actor: ' + v) for k, v in GROUND.items()] + [('%d anybody' % k, 'Under any actor at all: ' + v) for k, v in GROUND.items()]),
    0xc: {'person': 'Somebody is in a room by his record', 'loaded 0': 'A certain room is loaded in place 0', 'loaded 1': 'A certain room is loaded in place 1', 'loaded 2': 'A certain room is loaded in place 2', 'loaded 3': 'A certain room is loaded in place 3'},
    0xd: {'today': 'Which day plan somebody has', 'day before': 'Which day plan somebody had the day before'},
    0x10: {'one': 'How many of a thing somebody has', 'one, in a variable': 'How many somebody has of the thing whose number is in a variable', 'all': 'How many places are taken in both lists of things'},
    0x11: {'actor': 'A wall lies between two actors', 'point': 'A wall lies between an actor and a point so far away in a direction'},
    0x12: {'actor': 'How high an actor is over the floor', 'place': 'How high a place is over the floor'}, 0x13: {'all': 'How many hits of his present attack have landed, guarded ones too', 'not guarded': 'How many hits of his present attack have landed, without guarded ones'}}
ENDS = {0x0: 'no fight yet, or nothing noted', 0x100: 'won', 0x200: 'lost', 0x300: 'the third end the order for the fight names', 0x400: "the player's own fighter was defeated", 0x8000: 'somebody fled'}
BUTTONS = {0x100: 'L2', 0x200: 'R2', 0x400: 'L1', 0x800: 'R1', 0x1000: 'triangle', 0x2000: 'circle', 0x4000: 'cross', 0x8000: 'square', 1: 'select', 2: 'L3', 4: 'R3', 8: 'start', 0x10: 'up', 0x20: 'right', 0x40: 'down', 0x80: 'left'}
KEYS = {1: 'confirm (cross)', 2: 'function 1 (circle)', 4: 'talk (circle)', 8: 'kick (cross)'}

VALUES = {
    0x00: 'HP, in a fight those of the fighter', 0x01: 'Highest HP; read with the bonus, set without it, in a fight not at all', 0x02: 'How high the highest HP can go', 0x03: 'EVA; read with the bonus, set without it', 0x04: 'Not in use: always 0', 0x05: 'Not in use: always 0',
    0x06: 'Money', 0x07: 'LUK; read with the bonus, set without it', 0x08: 'Way walked; setting it always means 0', 0x09: 'Affection, -1000 to 1000', 0x0a: 'In a fight: guarded hits taken', 0x0b: 'In a fight: hits taken that were not guarded',
    0x0c: 'Ailment, in a fight that of the fighter', 0x0d: 'Is a friend now and can be called into the party', 0x0e: 'Number of the piece of ground he stands on', 0x0f: 'How often he was spoken to; from 0 it is set one higher than asked',
    0x10: 'How often he was kicked; from 0 it is set one higher than asked', 0x11: 'What he is doing now; his talks choose the text by it', 0x12: 'How far his own story is', 0x13: 'A second amount like money (record +6c)', 0x14: 'Group (record +61)',
    0x15: 'Not in use: always 0', 0x16: 'Weapon in use, 0 = none', 0x17: 'Armour in use, 0 = none', 0x18: 'Marks of the actor: thrown, still turning, foot of the kick, cannot be talked to, cannot be kicked', 0x19: 'Room he is in',
    0x1a: 'His number and copy', 0x1b: 'A byte of its own (record +8b)', 0x1c: 'A byte of its own (record +8c)', 0x1d: 'Bits of his scripts: bit 0 spoken to or kicked once, bit 7 beaten in a duel', 0x1e: 'How the last duel with him ended: 0 Jack lost, 1 he did not',
    0x1f: 'Number of the motion that plays', 0x20: 'Kind of the motion that plays', 0x21: 'Percent of the present part of his day that is over', 0x22: 'His flag in the groups of creatures: whether he stands there',
    0x23: 'Whether the counts of talks and kicks begin at 0 again every night', 0x24: 'First number of the ground under him', 0x25: 'Second number of the ground under him', 0x26: 'Door number of the ground under him', 0x27: 'First event number under him',
    0x28: 'Second event number under him', 0x29: 'Third event number under him', 0x2a: 'Camera area he stands in', 0x2b: 'How many different things he has', 0x2c: 'Is he in a hurry; nothing sets it, so always 0', 0x2d: 'First of five numbers free for scripts',
    0x2e: 'Second of five numbers free for scripts', 0x2f: 'Third of five numbers free for scripts', 0x30: 'Fourth of five numbers free for scripts', 0x31: 'Fifth of five numbers free for scripts', 0x32: 'His target in a fight, else the leader',
    0x33: 'In a fight: how long the big spell must be prepared in all, 1/60 s', 0x34: 'Number of the motion that waits next in line, 0 = none', 0x35: 'Kind of the motion that waits next in line', 0x36: 'Level of the big spell that is prepared, 1 outside a fight',
    0x37: 'In a fight: the fighter himself; for helpers and missiles whose they are', 0x38: 'Is a woman', 0x39: 'In a fight: the thing he is using', 0x3a: 'Row of his throw values, 0 = cannot be thrown', 0x3b: 'In a fight: lies because a script threw him down',
    0x3c: 'Bumped into the leader, or the leader into him, since the last round', 0x3d: 'Percent of the route that is walked', 0x3e: 'In a fight: variant of the creature', 0x3f: 'Volty gauge, 0 to 100', 0x40: 'Kind of his model (clothes)',
    0x41: 'Is not in the list of those on stage', 0x42: 'In a fight: first thing stolen', 0x43: 'Level', 0x44: 'Experience; it can only rise', 0x45: 'Frame of the motion', 0x46: 'In a fight: his lasting order', 0x47: 'In a fight: the link that runs at his leader',
    0x48: 'Was won over once; stays when he leaves', 0x49: 'Not in use: always 0', 0x4a: 'A save was loaded and since then he has got neither a new plan nor a new value 11'}
READ_ONLY = {0xc, 0xe, *range(0x16, 0x1b), *range(0x1f, 0x22), *range(0x24, 0x2d), *range(0x32, 0x38), 0x39, *range(0x3b, 0x3f), *range(0x40, 0x44), 0x45, 0x46, 0x47, 0x4a, 4, 5, 0x15, 0x49}
GAME = {0: 'The wide picture is on', 1: 'Picture mode, 1 = progressive', 2: 'Always 131 (hex)', 3: 'Sound output', 4: 'Time played, in seconds', 5: 'The fight began with a surprise attack', 6: 'How many are in the party', 7: 'Left stick across',
        8: 'Left stick up and down', 9: 'Right stick across', 0xa: 'Right stick up and down', 0xb: '30 pictures a second', 0xc: 'Number of the running program', 0xd: 'The room is being changed or it is night'}
ITEM = {0: ('kind', 'Kind of a thing (1 weapon, 2 armour)'), 1: ('bit 3 of +16', 'Bit 3 of +16 of a thing'), 2: ('can be used', 'The thing can be used now'), 3: ('bit 7 of +15', 'The thing may be thrown away (bit 7 of +15)'),
        4: ('of the story', 'It is a thing of the story'), 5: ('sort of weapon', 'Sort of weapon, -1 = no weapon'), 6: ('number', 'The number of the thing itself')}
VARIABLES = {'saved': 'Variable saved with the game (1 to ff)', 'own': "One of the script's own ten variables", 'random': 'A new random number at each reading (variable 0)', '44c': 'What the last test of the waits gave',
             '44d': 'Answer of a wait that only asks: 1 = it still goes on', '44e': 'The script was asked to start again while it runs'}
PLACES = {'number': 'A place of the room by its number', 'variable': "A place whose number is in one of the script's own variables", '1010': 'The place that belongs to the door he stands at', '1011': "The script's own place",
          '1012': 'The place of the fighter in a fight', '1013': "The script's own place with place and turn exchanged"}
ACTORS = {'0': "The script's own actor", 'person': 'Somebody by his number', 'leader': 'Whoever leads', 'speaker': 'Who speaks in the open message', 'hung0': 'What hangs on the own actor: figure of his weapon', 'hung1': 'What hangs on the own actor: thing 2',
          'hung2': 'What hangs on the own actor: figure of the thing of kind 3', 'companion0': 'First companion of the own person', 'companion1': 'Second companion of the own person', 'variable': "The actor whose number is in one of the script's own variables",
          **{'party%d' % i: 'Place %d of the party' % (i + 1) for i in range(5)}, **{'party_sorted%d' % i: 'Place %d of the party when sorted by level, lowest first' % (i + 1) for i in range(5)}}
COPIES = {'': '', ' copy': ', a certain copy of him', ' own copy': ', a copy this script has made'}
DETAILS = {
    1: {'0': 'So many 1/60 seconds are over'},
    2: {'1': 'The file of vibrations', '2': 'The pictures of the message', '4': 'Textures', '8': 'Models', '10': 'Motions', '20': 'The room', '40': 'Sounds', '80': 'Files of persons', '100': 'The file of the scene', '200': 'Flat animations', '400': 'Day plans',
        '8000': 'The queue of the disc is empty'},
    3: {'0': 'The fade is over', '1': 'The old picture has been caught'}, 4: {'0': 'The message is closed', 'n': 'The text has come to mark n or a later one, or is closed'},
    5: {'1': 'The movement of the camera is over', '2': 'The camera no longer swings', '4': 'The target no longer swings'},
    6: {'1': 'His motion is over; one without end does not hold up', '2': 'His route or other movement is over', '4': 'He has finished turning', '8': 'He has finished turning (same test as 4)', '10': 'The fade of his opacity is over',
        '20': 'The fade of his colour is over', '40': 'The fade of his size is over', '80': 'The particles of his model are gone', '100': 'The blending of his motions is over'},
    7: {'one': 'A certain script is over', 'any': 'No script of that kind, or none at all, runs any more'}, 8: {'0': 'The vibration is over'}, 9: {'0': 'The change of room or program is over', '1': 'The night is over'},
    0xa: {'1': 'The movement of the part is over', '2': 'Every fade of opacity in the room is over', '4': 'Every fade of colour in the room is over', '8': 'Every fade of size in the room is over', '10': 'The particles of the part are gone',
          '8000': 'With 1: also the movement of all parts below'},
    0xb: {'0': 'The film is over', '1': 'The film has begun', '2': 'The film has come to picture n'}, 0xc: {'0': 'The movements of the sprites are over'}, 0xd: {'0': 'No music plays', '1': 'The change of the music is done'}}
MASKED = {2, 5, 6, 0xa}
EFFECTS = {**{n: 'Gives ailment %d' % n for n in range(1, 10)}, **{n: 'Cures ailment %d' % (n - 9) for n in range(10, 19)}, 19: 'Cures every ailment', 76: 'Chance that a blow that breaks guards does not break his',
           78: 'Chance of no damage while guarding', 93: 'Nobody can aim at him', 94: 'Barrier: only one kind of attack still works on him', 96: 'Cannot be defeated, 1 HP stays', 97: 'Guards without doing anything',
           124: 'One who was defeated in this fight comes back', 128: 'His small hits make the target flinch too', 130: 'Changes the name and the look of person 45'}
CAUSES = {0: 'a hit', 1: 'a hit, back to the attacker', 2: 'equipment', 5: 'a weapon', 9: 'a thing', 11: 'a command', 12: 'an ability', 13: 'a link', 14: 'the fighter himself'}
WINDOWS = {1: 'Client List of the guild', 2: "the leader's money", 3: 'what a battle brought', 4: 'data of an enemy', 5: 'name of the place', 6: 'what is said', 7: 'shop', 8: 'HP of the player', 9: 'question with answers', 10: 'a thing or money is found',
           12: 'game with four reels', 13: 'List of Friends', 14: 'numbers over the fighters', 15: 'a figure in the scene', 16: 'effects of commands and links', 17: 'the 20 lessons', 18: 'world map', 19: 'save or load',
           20: 'somebody leaves the party', 21: 'HP, gauge and portraits', 22: "the friends' book", 23: 'added to Friend List', 24: 'Obtained', 25: 'black bars', 26: 'the clock', 27: 'sum of the damage'}
ORDERS = {1: 'opens', 2: 'closes', 3: 'is shown', 4: 'is hidden', 5: 'tells its answer', 6: 'tells a second number', 7: 'gets new contents', 8: 'is held', 9: 'goes on', 0xa: 'makes room for the menu of the battle', 0xb: 'comes in', 0xc: 'goes out', 0xd: 'tells its state', 0x3e8: 'tells its number +1c',
          0x3e9: 'tells its number +20', 0x3ea: 'order of its own (3ea)', 0x3eb: 'order of its own (3eb)', 0x3ec: 'order of its own (3ec; the bars: at once)', 0x3ed: 'order of its own (3ed)'}
SOURCES = {0: 'the usual text file', 1: 'the text file of the actor', 2: 'the packs of the scene', 3: 'the text file of the room'}

# ---- From a command to its forms
def walk(fields, op, b, p, h, text, words):
    """goes through the fields; collects the deciding bits in `words` and returns the sentence"""
    for i, n, width, names, fold in fields:
        if i >= len(p): text = text[:1] + ['(the word is missing)']; continue
        v = (b if i == -1 else h >> 28 if i == -2 else p[i]) >> n & (1 << width) - 1; v = fold(v) if fold else v; words[i] = words.get(i, 0) | v << n
        s = names.get(v, names.get(None, 'an unknown way (%d)')); more = []
        if isinstance(s, tuple): s, more = s
        s = s % v if '%' in s else s; text = [s[1:]] if s[:1] == '=' else text + [s]; text = walk(more, op, b, p, h, text, words)
    return text

def sentence(parts):
    """one line of the parts: a comma in between, but none behind `:` or `_` (the verb still needs its object) and none before a small word"""
    s = ''
    for x in parts:
        if x: s = s.rstrip('_') + ('' if not s else ' ' if s[-1] in ':_' or x[0] == '(' or x.split()[0] in SMALL else ', ') + x
    s = s.rstrip('_') or 'Does nothing'; return s[:1].upper() + s[1:] + '.'
SMALL = 'to of with at from in on by for and if along until over'.split()

def behind(op, b, a): return a[1:] if b & 1 and op in ACTOR else a
def base(op, h, b, a):
    """(kind, form, name, meaning): the one row every command has"""
    if op == 0x1b:
        w, o = a[0] & 0xffff, a[0] >> 16; data = b & 1 and o == 7
        return 'window order', '1b window %d order %x%s' % (w, o, ' /1' if data else ''), 'window', 'Window %d (%s) %s%s.' % (w, WINDOWS.get(w, 'no such window'), ORDERS.get(o, 'gets an unknown order'), ', which follow in the command' if data else '')
    words = {}; p = behind(op, b, a); text = walk(COMMANDS[op][1], op, b, p, h, [COMMANDS[op][0]], words); bits_ = words.pop(-1, 0)
    form = '%02x' % op + (' /%02x' % bits_ if bits_ else '') + ''.join(' %s=%x' % ('w%d' % i if i >= 0 else 'kind', v) for i, v in sorted(words.items()))
    return 'clock' if op in (0x12, 0x13) else 'command', form, NAMES[op], sentence(text)

def actor(x):
    n, c = x & 0xffff, x >> 16 & 255; s = '0' if not n else storyscript.WHO.get(n, 'person'); s = 'variable' if s[0] == '*' else s; c = ' own copy' if c >= 200 else ' copy' if c else ''
    return 'actor word', s + c, s, ACTORS[s] + COPIES[c] + '.'
def variable(n): return 'saved' if 0 < n < 256 else 'random' if not n else 'own' if 1000 <= n < 1010 else '%x' % n
def asked(n, how='asked'): v = variable(n); return 'variable ' + how, v, v, VARIABLES.get(v, 'No such variable: reads 0') + '.'
def place(n): s = 'variable' if 1000 <= n < 1010 else '%d' % n if n >= 1010 else 'number'; return 'place', s, s, PLACES.get(s, 'No such place') + '.'
def script(k): return 'script kind', '%x' % k, 'any' if k == 255 else 'kind %x' % k, 'Scripts of every kind.' if k == 255 else (SCRIPTS.get(k) or SCRIPTS[None] % k).capitalize() + '.'
def value(n, how): return 'actor value ' + how, '%02x' % n, ASK.get(n, 'value %x' % n), VALUES.get(n, 'No such value') + ('; only to read, setting it does nothing' if how == 'set' and n in READ_ONLY else '') + '.'

def condition(kind, a, b):
    k, no = kind & 127, kind >> 7; out = []; sub = ''
    if k in COMPARED:
        c = a >> 29 & 3; s = {0: ('equal to', 'not equal to'), 1: ('never', 'never'), 2: ('at least', 'less than'), 3: ('greater than', 'at most')}[c][no]
        out.append(('comparison', '%d%s%s' % (c, ' turned' if no else '', ' with a variable' if a >> 31 else ''), s, {'never': 'Never holds, whatever is compared.', 'always': 'Always holds, whatever is compared.'}.get(s, 'The value is %s %s.' % (s, 'a variable' if a >> 31 else 'a number'))))
        if a >> 31: out.append(asked(b & 0xffff))
    elif no: out.append(('comparison', 'not %x' % k, 'not', 'The answer of condition %x (%s) is turned round.' % (k, CONDITIONS.get(k, '?')[0])))
    if k == 1: sub = 'several' if a >> 16 & 15 else 'one'
    elif k == 2: out.append(asked(a & 0xfff))
    elif k == 3:
        sub = ('all ' if a >> 16 & 1 else 'any ') + ('pressed' if a >> 17 & 1 else 'held')
        for x, names, t in ((a & 0xffff, BUTTONS, 'button'), (b & 0xffff, KEYS, 'key')): out += [(t, '%x' % m, s, ('The button %s.' if t == 'button' else 'The button for: %s.') % s) for m, s in names.items() if x & m]
    elif k == 4:
        s = ' '.join(n for i, n in enumerate(('second', 'minute', 'hour', 'day')) if a >> i & 1); out.append(('clock asked', '%x%s' % (a & 15, ' of clock %d' % ((a >> 4 & 3) - 1) if a >> 4 & 3 else ''), 'calendar', 'The calendar is compared: %s, as one number in 1/60 seconds.' % (s or 'nothing')))
    elif k == 5: sub = 'time' if a & 1 else 'answer'
    elif k == 6:
        t = a >> 24 | b << 8; at = b >> 30 & 1; sub = ('place' if at else 'actor') + (' flat' if b >> 31 else ''); out += [actor(a), place(t & 0xffff) if at else actor(t & 0xffffff)]
    elif k == 7: out += [value(a >> 16 & 255, 'asked'), actor(a & 0xffff)]
    elif k == 8: sub = '%d' % (a >> 24); out.append(actor(a & 0xffff))
    elif k == 9:
        t = a >> 24 | b << 8; w = b >> 28 & 7; sub = ('direction', 'actor', 'place')[w] if w < 3 else '?'; sub += ' same way' if b >> 31 else ''; out.append(actor(a)); out += [actor(t & 0xffffff)] if w == 1 else [place(t & 0xffff)] if w == 2 else []
    elif k == 0xa:
        sub = ('exists' if b >> 28 & 1 else 'runs') + (', number in a variable' if b >> 29 & 1 else '') + (', of an actor' if b >> 30 & 1 else ''); out += [actor(a)] if b >> 30 & 1 else []; out.append(script(a >> 24 if b >> 31 else 255))
    elif k == 0xb: sub = '%d%s' % (a >> 24 & 15, ' anybody' if a >> 28 & 1 else ''); out += [] if a >> 28 & 1 else [actor(a)]
    elif k == 0xc: sub = 'loaded %d' % ((b >> 29) - 1) if b >> 29 else 'person'; out += [] if b >> 29 else [actor(a & 0xffff)]
    elif k == 0xd: sub = 'day before' if b >> 31 else 'today'; out.append(actor(a & 0xffff))
    elif k == 0xe: out.append(actor(a))
    elif k == 0xf:
        x = a & 0xffff; s = ENDS.get(x & 0xff00 or x, 'a mix of ends') + (', by rule %x of the order' % (x & 255) if x & 255 else ''); out.append(('last fight', '%x' % x, 'last fight', 'The last fight: %s.' % s))
    elif k == 0x10: n = a >> 14 & 0x3fff; sub = 'all' if not n else 'one, in a variable' if 0x26ac <= n < 0x26b6 else 'one'; out.append(actor(a & 0x3fff))
    elif k == 0x11: sub = 'point' if b >> 31 else 'actor'; out += [actor(a)] + ([] if b >> 31 else [actor(b & 0xffffff)])
    elif k == 0x12: sub = 'place' if a >> 28 & 1 else 'actor'; out.append(place(a & 0xffff) if a >> 28 & 1 else actor(a))
    elif k == 0x13: sub = 'not guarded' if a >> 28 & 1 else 'all'; out.append(actor(a))
    name, text = CONDITIONS.get(k, ('?', 'No such condition')); return out + [('condition', '%x%s' % (k, ' ' + sub if sub else ''), name, SUBFORMS.get(k, {}).get(sub, text) + '.')]

def side(k, x, how):
    """one side of `14 set`"""
    if k == 0: n = (x >> 16 & 255) + 1; return [('flags ' + how, 'several' if n > 1 else 'one', 'flags', 'Several neighbouring flags as one number.' if n > 1 else 'One flag.')]
    if k == 1: return [asked(x & 0xffff, how)]
    if k == 2: return [value(x >> 24, how), actor(x & 0xffffff)]
    if k == 3: return [('game value ' + how, '%x' % (x & 0xffff), storyscript.GAME.get(x & 0xffff, '?'), GAME.get(x & 0xffff, 'No such value') + '.')]
    if k == 4: s = ITEM.get(x >> 24, ('?', 'No such value')); return [('thing value ' + how, '%x' % (x >> 24), s[0], s[1] + '.')]
    if k == 5: s = place(x & 0xffff); return [('place ' + how, s[1] + '.' + 'xyzw'[x >> 24 & 3], s[2], s[3][:-1] + ': %s.' % 'xyzw'[x >> 24 & 3])]
    return [('number ' + how, 'f', 'number', 'A plain number.')]

def targets(op, b, a):
    """the words of a command that name an actor or a place: (actor words, place numbers)"""
    who, at = [], []; p = behind(op, b, a); who += [a[0]] if op in ACTOR and b & 1 else []; name = lambda way, n=4: n if way == 1 else 0
    if op in (1, 4, 0xb): q = 3 if a[0] >> 24 else 1; who += a[q:q + 1] if b & 16 else []
    elif op == 3 and a[0] & 0xffff == 6: who += a[1:2]
    elif op == 0x15 and b & 0x81 == 1 or op == 0x18 or op == 0x4f and b >> 5 == 0 and b & 1 or op in (0x89, 0xc3, 0xc7, 0xd2, 0xd6) and b & 1: who.append(a[0])
    elif op == 0x1b and a[0] >> 16 == 7 and b & 1:
        w = a[0] & 0xffff
        if w in (5, 6) and a[1] & 1: who.append(a[2])
        elif w == 7: who += a[2:2 + (a[1] & 1) + (a[1] >> 1 & 1)]
        elif w == 14 and a[1] & 1: who.append(a[2])
        elif w in (4, 23): who.append(a[1])
        elif w == 20: who.append(a[1] & 0xffff)
    elif op == 0x1c and b & 2 and a[0] >> 16 >= 1000: at.append(a[0] >> 16)
    elif op == 0x26 and b & 2 and not b & 16: who.append(p[0])
    elif op == 0x28: at += [p[i] & 0xffff for i in range(0, len(p) - 2, 3) if p[i + 1] >> 16 & 1]
    elif op == 0x2a and b >> 4 == 4 and p[0] & 255 not in (0, 255) and p[0] >> 16 & 3 == 1: who.append(p[1])
    elif op == 0x2d and p[0] >> 16:
        w = p[0]; k = w & 15; q = 1 + (w >> 6 & 1) + (w >> 7 & 1) + (w >> 8 & 1) + (w >> 11 & 2 if w >> 12 & 1 else 0); body = not w >> 9 & 1
        if body and k in (3, 11): at.append(p[q] & 0xffff)
        elif b & 2 and (k == 1 or body and k == 9): who += p[q + name(b >> 2 & 3) + (3 if w >> 10 & 1 else 0):][:1]
    elif op == 0x30: (who if b >> 5 == 1 else at if b >> 5 == 3 else []).extend(p[1:2])
    elif op == 0x35:
        q = 1 + (p[0] & 1)
        for i in range(1, 5):
            if p[0] >> i & 1: who += p[q:q + 1]; q += 1
    elif op == 0x39: who += a[:b & 31]
    elif op == 0x3a: q = 1 + (b & 1); who += a[1:q] + (a[q + name(b >> 1 & 3):][:1] if b & 8 else [])
    elif op == 0x54:
        q = 1 + (3 if b >> 2 & 3 else 0)
        if b >> 5 == 3 and a[q] & 1: who.append(a[q + 1])
        elif b >> 5 == 5: at.append(a[q] & 0xffff)
    elif op == 0x55 and b & 1 and not a[0] & 1 and a[1] & 0x7fffffff: who += a[2:3]
    elif op == 0x75 and b >> 6 == 1 and b & 1: who += a[3:4]
    elif op == 0x76 and b >> 4 == 3 and a[0] >> 24 & 3 == 1: who.append(a[1])
    elif op == 0x79 and b & 7 == 2: who.append(a[0])
    elif op == 0xa0 and b & 63 == 11: who += a[1:1 + (a[0] >> 24 & 1) + (a[0] >> 25 & 1)]
    elif op == 0xd0: q = p[:]; who += [q.pop(0)] if b & 2 else []; who += [q.pop(0)] if b & 8 else []
    elif op == 0xd1 and b & 8: who += p[name(b >> 1 & 3):][:1]
    elif op == 0xd4: who += a[:(b & 1) + (b >> 1 & 1)]
    elif op == 0xd5: who += a[1:1 + (b & 1) + (b >> 1 & 1)]
    if op == 0xd6 and p[b & 1] & 0xffff == 4: who += p[(b & 1) + 2:][:2]
    return who, at

def forms(op, h, b, a):
    """all forms one command shows"""
    out = [base(op, h, b, a)]; p = behind(op, b, a)
    for i, n, width, names, when in WORDS.get(op, ()):
        if i >= len(p) or when and not when(b, p): continue
        v = p[i] >> n & (1 << width) - 1; s = names.get(v, names.get(None) if v or 0 in names else None)
        if s: out.append(detail(op, i, n, width, v, s))
    who, at = targets(op, b, a); out += [actor(x) for x in who] + [place(x) for x in at]
    if op == 5: out += condition(b, a[0], a[1])
    if op in (1, 2, 4, 0xb) and a[0] >> 24: out += condition(a[0] >> 24, a[1], a[2])
    if op in (1, 4, 0xb): out.append(script(b & 15))
    if op == 3:
        k, m = a[0] & 0xffff, a[0] >> 16; have = DETAILS.get(k, {})
        for s in [x for x in have if m & int(x, 16)] if k in MASKED else ['0' if not m else 'n'] if k == 4 else ['any' if a[1] & 0xffff == 0xffff or a[1] >> 16 & 255 == 255 else 'one'] if k == 7 else ['0'] if k in (1, 8, 0xc) else ['%x' % m]:
            out.append(wait(k, s))
        if k in MASKED and not m: out.append(('wait', '%x.0' % k, WAITS[k][0], 'Waits for nothing.'))
        if k == 7: out.append(script(a[1] >> 16 & 255))
    if op == 0xd: out += [asked(a[0] & 0xffff)] if b & 7 == 2 else []
    if op == 0x12 and b >> 2 & 3 in (1, 2): out.append(asked(a[0] & 0xffff, 'set' if b >> 2 & 3 == 1 else 'asked'))
    if op == 0x14:
        t = side(a[0] >> 4 & 15, a[1], 'set'); out += t
        if a[0] & 7: out += side(a[0] >> 4 & 15, a[1], 'asked')[:1]
        out += side(a[0] >> 8 & 15, a[2], 'asked')
    if op == 0x1b and b & 1 and a[0] >> 16 == 7:
        w = a[0] & 0xffff; n = a[1] >> 4 & 7 if w in (5, 6) else a[1] & 0xffff if w == 9 else None
        if n is not None: out.append(('window text', '%d from %d' % (w, n), 'text file', 'The text of window %d comes from %s.' % (w, SOURCES.get(n, 'nowhere'))))
    if op == 0xd5: n = a[0] & 0xffff; out.append(('effect', '%x' % n, 'effect %d' % (n & 0xfff), '%s; counts as coming from %s.' % (EFFECTS.get(n & 0xfff, 'See docs/effects.md'), CAUSES.get(n >> 12, 'nowhere'))))
    return out

def detail(op, i, n, width, v, s): s = s % v if '%' in s else s; return 'bits of a word', '%02x w%d & %x%s' % (op, i, (1 << width) - 1 << n, '' if width == 1 and v else ' = %x' % (v << n)), NAMES[op], s[:1].upper() + s[1:] + '.'
def wait(k, s): return 'wait', '%x.%s' % (k, s), WAITS.get(k, '?')[0], ('Loaded: ' if k == 2 and s != '8000' else '') + DETAILS.get(k, {}).get(s, 'Not known') + '.'

# ---- Forms the program knows but no script uses
def known():
    """rows for everything in the tables above, to be used where the scripts gave none; `need` says for a command which bits a use must have"""
    for op, (_, fields) in sorted(COMMANDS.items()):
        def dig(fields, need):
            for i, n, width, names, fold in fields:
                for v, s in names.items():
                    if v is None or not s: continue
                    new = {**need, i: need.get(i, 0) | v << n}; mask = {(i, n, width, v)}
                    yield new, mask
                    if isinstance(s, tuple): yield from dig(s[1], new)
        yield op, None, None
        for new, mask in dig(fields, {}): yield op, new, mask
def unused(op, need):
    b = need.get(-1, 0); a = [need.get(i, 0) for i in range(3)]; p = ([0] if b & 1 and op in ACTOR else []) + a; return base(op, op | need.get(-2, 0) << 28, b, p)
def others():
    for op, L in WORDS.items(): yield from (detail(op, i, n, width, v, s) for i, n, width, names, _ in L for v, s in names.items() if v is not None)
    for k, (name, text) in CONDITIONS.items(): yield from [('condition', '%x %s' % (k, s), name, t + '.') for s, t in SUBFORMS[k].items()] if k in SUBFORMS else [('condition', '%x' % k, name, text + '.')]
    for k, L in DETAILS.items(): yield from (wait(k, s) for s in L)
    for n in VALUES: yield value(n, 'asked'); yield value(n, 'set')
    for n in GAME: yield from side(3, n, 'asked'); yield from side(3, n, 'set') if n in (0, 1, 0xb) else ()
    for n in ITEM: yield from side(4, n << 24, 'asked')
    for n in (1, 0, 1000, 0x44c, 0x44d, 0x44e): yield asked(n); yield from [asked(n, 'set')] if n in (1, 1000) else []
    for n in (1, 1000, 1010, 1011, 1012, 1013): yield place(n)
    for s, t in ACTORS.items(): yield 'actor word', s, s, t + '.'
    for t, names in (('button', BUTTONS), ('key', KEYS)): yield from ((t, '%x' % m, s, ('The button %s.' if t == 'button' else 'The button for: %s.') % s) for m, s in names.items())
    for c in range(4): yield from (condition(2 | no << 7, c << 29 | v << 31, 0)[0] for no in (0, 1) for v in (0, 1))
    for x in ENDS: yield condition(0xf, x, 0)[0]
    for w in WINDOWS: yield 'window order', '1b window %d' % w, 'window', 'Window %d (%s): no order from any script.' % (w, WINDOWS[w])

# ---- Reading the disc
SHORT = {0x23: 3, 0x24: 2, 0x37: 3, 0x55: 3}                       # some of these are too short on the disc; the game then reads on into the next command, and so does this
def reach(s, on):
    """the commands that can be reached; flag 1f40 is off, or with `on` may be anything. Every label is a way in. `v9 = flag 1f40` just before a jump counts too"""
    w = s.w; at = {l[0]: (l[3], j) for j, l in enumerate(s.lines)}; seen = set(); todo = [3, *s.labels]; off = lambda a: a & 0xffff == 0x1f40 and not a >> 16 & 15 and not a >> 31
    def zero(kind, a, b, i):
        """what a condition gives when the flag is off; None = it is about something else"""
        if on: return None
        if kind & 127 == 2 and not a >> 31:                             # a variable that was given the flag up to three commands before
            back = [s.lines[j][0] for j in range(max(0, at[i][1] - 3), at[i][1])]; back = [j for j in back if w[j] & 255 == 0x14 and w[j + 2] & 0xffff == a & 0xfff and w[j + 1] >> 4 & 15 == 1]
            if not back or w[back[-1] + 1] & 0xf07 or w[back[-1] + 3] != 0x1f40: return None
        elif kind & 127 != 1 or not off(a): return None
        return {0: b == 0, 2: 0 >= b, 3: 0 > b}.get(a >> 29 & 3, False) != bool(kind >> 7)
    while todo:
        i = todo.pop()
        while i in at and i not in seen:
            seen.add(i); h = w[i]; op = h & 255; after = i + 1 + (h >> 8 & 255 if op < 0xf0 else 0)
            if op == 0: break
            if op == 2:
                k = w[i + 1] >> 24; z = True if not k else zero(k, w[i + 2], w[i + 3], i)
                if z: i = at[i][0]; continue
                if z is None: todo.append(at[i][0])
            if op == 5 and zero(h >> 16 & 255, w[i + 1], w[i + 2], i): break
            i = after
    return seen

def where(text):
    """`file 255, piece 2.1` as room, person or scene"""
    m = re.match(r'(scene|file) (\d+)(?: part (\d+))?, (?:piece )?(.+)', text); k, n, part, piece = m[1], int(m[2]), m[3], m[4]
    if k == 'file' and 206 <= n <= 1205: k, n = 'room', '%x' % (n - 206)
    elif k == 'file':
        for a, b, first in PEOPLE:
            if first < n <= first + b - a + 1: k, n = 'person', n - first + a - 1; break
    return '%s %s' % (k, n), '%s %s%s, script %s' % (k, n, ' part ' + part if part else '', piece)

def share(job):
    """the different scripts of every n-th file: {key: (first place, in the game or not, {form: [counts, first words]}, commands)}"""
    iso, turn, want = job; out = {}
    for text, data in storyscript.on_disc(iso, None, turn, SHARES):
        room, at = where(text)
        for start in storyscript.scripts(data):
            s = storyscript.Script(data, start); key = hashlib.md5(struct.pack('<%dI' % s.size, *s.w[:s.size])).digest(); real = room not in TESTS
            if key in out:
                if real > out[key][1]: out[key] = (at, real) + out[key][2:]
                continue
            game, all_ = reach(s, 0), reach(s, 1); found = {}
            for i, _, _, _ in s.lines:
                h = s.w[i]; op = h & 255; n = 0 if op >= 0xf0 else max(h >> 8 & 255, SHORT.get(op, 0)); a = list(s.w[i + 1:i + 1 + n]); c = 0 if i in game else 1 if i in all_ else 3
                for f in dict.fromkeys(forms(op, h, h >> 16 & 255, a)):
                    if want and want not in (f[1], f[0] + ' ' + f[1]): continue
                    x = found.setdefault(f, [[0, 0, 0, 0], {}]); x[0][c] += 1
                    if want: x[1].setdefault(c, []).append(i)
                    else: x[1].setdefault(c, i)
            out[key] = at, real, found, len(s.lines)
    return turn, out

def collect(iso, want=None):
    """every different script of the disc once"""
    have = {}
    with multiprocessing.Pool(PROCESSES) as pool: parts = sorted(pool.imap_unordered(share, [(iso, n, want) for n in range(SHARES)]), key=lambda x: x[0])
    for _, out in parts:
        for key, x in out.items():
            if key not in have or x[1] > have[key][1]: have[key] = x
    return have

def order(x):
    n = [int(t, 16) if re.fullmatch('[0-9a-f]+', t) else 0 for t in re.split(r'[ .=/]+', x[1])]; return KINDS.index(x[0]) if x[0] in KINDS else len(KINDS), x[0], n, x[1]
KINDS = ['command', 'bits of a word', 'window order', 'window text', 'clock', 'clock asked', 'condition', 'comparison', 'wait']
CLASS = 'game', 'developers', 'test rooms', 'unreachable'

def main():
    if '-where' in sys.argv:
        want, iso = [x for x in sys.argv[1:] if x != '-where']; n = [0] * 4
        for at, real, found, _ in sorted(collect(iso, want).values(), key=lambda x: x[0]):
            for f, (_, L) in found.items():
                for c, words in L.items(): c = 2 if not real and c < 3 else c; n[c] += len(words); print('%s, word %s%s: %s' % (at, ' '.join(map(str, words)), '' if not c else ' (%s)' % CLASS[c], ' '.join(f[:2])))
        print(', '.join('%d %s' % x for x in zip(n, CLASS))); return
    if len(sys.argv) != 3: sys.exit(__doc__)
    have = collect(sys.argv[1]); rows = {}; total = 0
    for at, real, found, count in have.values():
        total += count
        for f, (n, first) in found.items():
            r = rows.setdefault(f[:2], [f, [0, 0, 0, 0], 0, {}]); r[2] += bool(real and n[0])
            for c in range(4):
                if n[c]: d = 2 if not real and c < 3 else c; r[1][d] += n[c]; r[3].setdefault(d, '%s, word %d' % (at, first[c]))
    used = {}                                                          # deciding bits of every row of a command, to see what never occurs
    for (kind, form), r in rows.items():
        if kind in ('command', 'clock'): used.setdefault(int(form[:2], 16), []).append({-1 if x[0] == '/' else -2 if x[:4] == 'kind' else int(x[1]): int(x.split('=')[-1].strip('/'), 16) for x in form.split()[1:]})
    for op, need, mask in known():
        if op == 0x1b or op in used and (need is None or any(all(u.get(i, 0) >> n & (1 << width) - 1 == v for i, n, width, v in mask) and all(u.get(i, 0) & x == x for i, x in need.items()) for u in used[op])): continue
        if need is None and COMMANDS[op][1] and op not in used: need = {}
        f = unused(op, need or {}); rows.setdefault(f[:2], [f, [0, 0, 0, 0], 0, {}])
    windows = {f[1].split()[2] for f in rows if f[0] == 'window order'}
    for f in others():
        if f[0] != 'window order' or f[1].split()[2] not in windows: rows.setdefault(f[:2], [f, [0, 0, 0, 0], 0, {}])
    with open(sys.argv[2], 'w', encoding='utf-8', newline='') as o:
        w = csv.writer(o, lineterminator='\n'); w.writerow('kind form name meaning uses scripts developers test_rooms unreachable example'.split())
        for k in sorted(rows, key=order): f, n, scripts, first = rows[k]; w.writerow([*f, n[0], scripts, *n[1:], first[min(first)] if first else ''])
    once = sum(sum(r[1]) for k, r in rows.items() if k[0] in ('command', 'clock', 'window order'))
    print('%d different scripts, %d commands, %d of them in the rows of the commands, %d rows' % (len(have), total, once, len(rows)))

if __name__ == '__main__': main()
