# What a port does differently without noticing

For whoever rebuilds the game in an engine or in code of their own: the places where usual habits give something else than the original, and one sees, hears or feels it.
It came about by rebuilding parts of the game from these pages alone, writing down each guess, and comparing the guesses with the program.
Only rows marked "Measured" were compared with the running game; all others were only read in the code. What one notices is concluded from that, not watched.
All numbers are decimal. 1/60 s is the unit of time of the game; lengths are in units of the room, 100 = 1 m; y points down.
Traps of memory and hardware: [port-traps.md](port-traps.md). Slips of the original: [original-bugs.md](original-bugs.md).

**The ten heaviest**

1. The camera on foot does not follow Jack. It is a finished flight, and his place says which moment of it is shown.
2. How far somebody walks is not a speed. It lies in the motion.
3. A fight runs at 30 pictures a second, everything around it at 60.
4. Motions are not mixed. Every bone glides from the old pose to the first key of the new motion.
5. The script of a motion opens a blow, and only the pose of this picture is tested.
6. The people live by day plans, seen or not. The clock stands while anybody answers Jack.
7. The command "wait" in a story script does not stop the script. A bit in the command does.
8. Things fall with twice the gravity of nature (a fall takes about 0.7 of the time), and an edge begins with a hop.
9. See-through things are ordered by the nearest point of the whole object, and 128 is full strength.
10. A fight ends only when the last one has faded away, not at 0 HP.

## Time and rounds

| What one would do | What the game does | What one notices | Where |
|---|---|---|---|
| Run fights at 60 like the rest | Only the fight itself runs at 30, in steps of 2/60 s. Opening, results and menu run at 60; the scene script switches. | At 60 some things counted per picture go wrong, for example weapon trails half as long | [fight-course.md](fight-course.md), "In short"; [picture-rate.md](picture-rate.md), "1. Wrong as soon as fights run at 60" |
| Let the clock run while the player reads | The clock stands in scenes, while anybody's talk or kick script runs, during room changes, nights and pauses | Reading costs no time of day; otherwise people leave while one talks | [field.md](field.md), "The clock" |
| Roll over at midnight | The clock is held at 23:59 until the player is free. Then the night comes, and he wakes at 0:01. | Wherever he is, midnight takes him to the room he sleeps in, and he can walk on from 0:01; a late scene does not lose the night | [field.md](field.md), "The clock" |
| Count effects by pictures, or all of them by time | Most things use the step, but some 55 places count pictures: eyes, trails, money, drops on water | Another picture rate changes just these | [picture-rate.md](picture-rate.md), "2. Wrong only above 60" |
| Change the room between two pictures | 60/60 s to black; the player can act 65 rounds after the start at the earliest, the 60 included. The room's scripts fade in. | A quicker change feels cut; music and people come at the wrong moment | [field.md](field.md), "One round" |

## Walking and falling

| What one would do | What the game does | What one notices | Where |
|---|---|---|---|
| Give Jack a speed | The way comes from a node in the motion. The stick chooses the pace: up to 15 of 90 he stands, up to 50 he walks (the motion at length / 50 of its speed), up to 82 the middle pace, above that he runs. | With a speed the feet slide | [motions.md](motions.md), "Playing"; [field.md](field.md), "Jack" |
| Play the walk at its own speed | Outside scenes all walking of Jack is played at 120 percent; a saved value can raise it to 150 | Jack is a sixth too slow without it | [field.md](field.md), "Jack" |
| Use real gravity | Speed down grows by 0.545 in each 1/60 s: twice real gravity. First the place moves, then the speed changes. | Falls look floating with real gravity | [walking.md](walking.md), "Falling and being thrown" |
| Let him drop when the floor ends | He hops: 7 up and 5 ahead per 1/60 s, only where the ground is more than 100 deeper. The motion starts it. | A hop off every edge; lower steps are simply followed down | [walking.md](walking.md), "Falling and being thrown" |
| Slide with the share of the way along the wall | In rooms all of the rest is walked, turned 0.15 radians away from the wall; steeper than 70 degrees he stops. In fights he is put straight in front of the wall. | He runs along walls without losing speed | [walking.md](walking.md), "A step" |
| Let bodies push each other | In rooms only the one who walks is put aside, at both radii + 0.2. The other does not move. | A person in the way stays like a post | [walking.md](walking.md), "A step" |
| Turn him at once to the stick | 0.131 radians per 1/60 s, only while the stick is held. While much is left to turn he makes no way. | A sharp turn happens on the spot; letting go leaves him half turned | [field.md](field.md), "Jack" |
| Kick the nearest thing in front | Three lines, 75 long, at -14, +14 and +28 beside him. The first in the list counts. Then floor, then wall. | The kick reaches further to his right | [field.md](field.md), "Jack" |
| Talk to whoever is near | Only within 45 degrees to each side, 35 from a distance of 150 on. If the nearest has nothing to say, nobody answers. | Standing beside somebody is not enough | [field.md](field.md), "Jack" |
| Start an event area on entering it | It is started in every picture he stands there, and refused only while it still runs | A script that ends while he stands there begins again | [walking.md](walking.md), "A step" |

## Cameras

| What one would do | What the game does | What one notices | Where |
|---|---|---|---|
| Let the camera follow Jack, with some delay | Each room has finished flights. The point of the line nearest to Jack gives the moment; there is no delay. Measured: 1,076 saved states. | The whole look of the rooms: angles, width and framing are planned | [camera.md](camera.md), "Walking: rails" |
| Cut from one rail to the next | It is blended, nearly always in 60/60 s (a camera area can give another length, or none), while the new end keeps moving with Jack | With a cut the picture jumps wherever the rail changes | [camera.md](camera.md), "Walking: rails" |
| Ease the battle camera with a spring | Speeds with a push and a loss per 1/60 s. L3 and R3: 0.1, at most 3, loss 0.04 degrees. | It starts softly, runs evenly and rolls out exactly on the goal | [camera.md](camera.md), "Fights" |
| Choose distance and height by eye | 1,308 away, 600 above, angle of view 36.2 degrees. Measured: 56 of 60 saved states. | Fighters look small and the lens flat, as from afar | [camera.md](camera.md), "Fights" |
| Take the angle of view as up and down | It is across: 33 degrees in most rooms when walking. On 16:9 the angle becomes 1.333 times as wide. | An engine that counts up and down shows far too much | [camera.md](camera.md), "The lens" |
| Keep the zoom still in a combo | From the second unguarded hit on it comes closer: 1.08, 1.24, 1.56, 2.1 times, each in 12/60 s. 18/60 s after the end it goes back in 24/60 s. | A combo feels flat without it | [camera.md](camera.md), "Fights" |
| Fade people who stand between camera and Jack | Nobody fades for that. Only who has the camera inside his body fades, in 6/60 s. | People walk through the front of the picture and hide Jack | [camera.md](camera.md), "People in front of the camera" |
| Send a line from the camera to find walls in the way | A ball round a person or near the camera is tested against marked parts. They fade to 0, mostly in 0.2 s. | A line lets other walls vanish; unmarked walls stay | [camera.md](camera.md), "Walls in front of the camera" |

## Motions and figures

| What one would do | What the game does | What one notices | Where |
|---|---|---|---|
| Mix old and new motion with weights | The old pose is frozen. Each bone glides from it to the first key; then the new motion runs from 0. | Mixed, the feet slide and blows begin early | [motions.md](motions.md), "Playing" |
| Stand at once when the stick is let go | Most people finish the half step and make a last one. Jack has no such motion: he glides to standing in 10/60 s. | Others look heavy, Jack answers at once | [actors.md](actors.md), "From a wish to a number" |
| Always keep, or always drop, the time left over at the end | It is dropped when an order waits, and kept between the halves of the walk | Dropped in walking too, everybody is too slow | [motions.md](motions.md), "Playing" |
| Turn the head to the target in every picture | An even glide of 15/60 s that begins anew when the goal moves more than 0.01 radians | While the target runs the head stands still, and turns when it rests | [actors.md](actors.md), "Head, eyes, mouth, face"; [original-bugs.md](original-bugs.md), "3. The picture is a little different from what was meant" |
| Drive the mouth by the loudness | The voice only gives leave. One of the shapes by chance opens to 40 to 99 percent, a new one every 9 to 13/60 s. | Lips move evenly and do not copy the voice | [actors.md](actors.md), "Head, eyes, mouth, face" |
| Play footsteps at fixed times of the walk | The foot itself is watched: it must have been lifted and then come down to the ground. The ground chooses the sound. | Steps fit every pace, stairs and slopes too | [actors.md](actors.md), "One round" |
| Turn flat pictures towards the place of the camera | They take over the turn of the camera, so all stand parallel to the picture | At the sides of the picture trees and flames look turned | [formats/models.md](formats/models.md), "2. FSS: the scene tree" |
| Use the hair of the engine | One step per picture. Gravity is the usual 980, but brake, push and springs act once a round whatever its length. | At another picture rate hair is braked and blown more or less strongly. With a half put into the gravity it falls too slowly | [formats/models.md](formats/models.md), "7. The small pieces" |

## Picture

| What one would do | What the game does | What one notices | Where |
|---|---|---|---|
| Sort see-through things by the distance of their middle | The nearest point of the ball round the whole object counts. The pieces inside a mesh keep the reverse order of the file. | Large glass or water lies over small things; other orders show other overlaps | [drawing.md](drawing.md), "3. From all objects to one list" |
| Take 255 as white and as solid | 128 is 1.0 for opacity and for the colours of corners and objects. 255 is about twice as bright. Colours in pictures go up to 255 as usual. | Everything is half as bright, solid things are half clear | [drawing.md](drawing.md), "12. Pitfalls" |
| Let everything bright glow | Only meshes and particles marked for it glow, and of them only what is brighter than a limit. They are drawn in a layer of their own. | Shirts and walls would shine; only flames, lava, sparks, spells and the like should | [drawing.md](drawing.md), "8. Screen effects" |
| Work out lamps per pixel, with their fading | Direction and strength of a lamp are worked out once per object, at its zero point; at most four lamps. Measured: 416 of 427 objects. | A figure brightens as a whole; large parts have no pool of light | [light.md](light.md), "The sum"; measured: "How sure this is" |
| Let each lamp of a room file light the room | Most lamps are there for the shadows of figures and give hardly any light: half have a strength of 0.015 or less. The room lives from the colours of its corners and one colour for all. | Lit by its lamps alone nearly every room is almost black; the strength of a lamp looks like a mistake but is the darkness of its shadow | [light.md](light.md), "The piece" |
| Let shadows fall on everything | They are drawn between the room and the figures, so only the room gets darker | No shadow of one figure lies on another | [drawing.md](drawing.md), "12. Pitfalls" |
| Use fog that grows evenly with distance | Per corner, a + b / w: it thickens quickly in front and slowly behind | With even fog the middle distance is too clear | [drawing.md](drawing.md), "5. A mesh becomes a packet (`Mesh_Draw` 20cc20)" |
| Change light and sky in steps, or by a sun | Colour of room, sky, fog and glow are curves over the day, read anew each picture | Evening comes without a jump, each room in its own colours | [light.md](light.md), "The piece" |
| Trust the engine with mirrored parts | The front is judged on the screen. About 600 one-sided meshes are mirrored, and their corners are turned round in the file already. | If the engine turns them once more, parts are seen from inside or are missing | [vu1-meshes.md](vu1-meshes.md), "9. What a port must take care of" |
| Draw a surface from one side or from both, once and for all | There is a third kind (7 % of the materials): both sides, but only the front while the whole mesh is see-through. | While something fades in or out its inner sides show | [formats/models.md](formats/models.md), "3. FPS: a mesh" |

## Particles and screen effects

| What one would do | What the game does | What one notices | Where |
|---|---|---|---|
| Read "a with b" as a plus or minus b | b is the whole width: a - b/2 to a + b/2. But the sides of the shape they are born in are half sides. | Speeds, sizes and colours scatter twice as much, sprays become twice as wide | [particles.md](particles.md), "In the file" |
| Remove an effect when its motion is over | The figure stays until none of its particles is left as well | Smoke and sparks are cut off | [particles.md](particles.md), "Effects as figures: sparks, spells" |
| Sort particles by distance | They are drawn in the order of their places in the store, never by distance or age | Mixed smoke overlaps differently, and sorting makes it flicker | [particles.md](particles.md), "Birth" |
| Let particles die after a time | Nearly all end when their opacity falls below 1 on a scale where 128 is full: 2,417 of 2,553 kinds | With a guessed time they vanish while still seen | [particles.md](particles.md), "Life" |
| Give the weapons of fighters a trail | Only a script command makes one: 24 times, in 9 scripts, all of them of effect figures (spells, special blows), none of a fighter. | Trails on all blows look like another game | [particles.md](particles.md), "Trails of weapons" |
| Show the new scene soon in the change to a fight | At least 105/60 s pass with the old picture, which grows and blurs, before anything new is seen. A fight ordered without a show has none of this. | A quick change loses the long pull into the fight | [drawing.md](drawing.md), "8. Screen effects" |
| Give particles with a tail the time of the picture | They go in whole steps of 1/60 s, at least one and at most 4 in each picture. | In slow motion they are too fast, as in the original; above 60 pictures/s they become too fast as well | [particles.md](particles.md), "Life" |

## Sound and music

| What one would do | What the game does | What one notices | Where |
|---|---|---|---|
| Put the ear into the camera | It is 500 in front of the camera; scenes often leave it where the camera stood at one moment. Up to 1,000 from there all is at full strength, then it falls with the square. | Jack's surroundings sound close although the camera is far away | [sound.md](sound.md), "Where a sound comes from" |
| Fade the old piece out while the new one comes in | The old piece fades, is stopped, and only then the new one starts | A short silence between two pieces | [sound.md](sound.md), "Music" |
| Start a piece again when it is ordered again | The same number in the place that plays only changes the volume | Music runs on through doors between rooms with the same piece | [sound.md](sound.md), "Music" |
| Play whatever music is ordered | Room, fight and scene have a place each. An order for a place that is silent is only noted. | Room music would break into a scene | [sound.md](sound.md), "Music" |
| Change from day to night music at an hour | Marked pieces get quieter from 6:30 to 7:00 and from 18:00 to 18:30, half a minute each | The day fades out by itself before the evening piece | [sound.md](sound.md), "Music" |
| Play all sounds at full volume | Of 127: steps 32, Jack's kick 48, windows and hits 112. A miss gets 220. | Steps drown everything, and a miss is too quiet | [sound.md](sound.md), "Sounds" |
| Pan evenly from left to right | Four loudspeakers at 45, 135, 220 and 320 degrees, counted from the right, 90 = ahead. A sound 45 degrees beside straight ahead is already wholly on that side. | Sounds in front move to the sides much sooner | [sound.md](sound.md), "Where a sound comes from" |

## Fights

| What one would do | What the game does | What one notices | Where |
|---|---|---|---|
| Open the blow after a fixed time, or with the button | The script of the motion opens it, closes it and lets the next blow of the combo begin | Hits do not fit the swing | [motion-scripts.md](motion-scripts.md), "What only these scripts do" |
| Sweep the weapon from picture to picture | Only the pose of this picture is tested, at 30 a second, and within an angle in front of him | A sweep hits more often; the original lets quick blows pass | [fighter-parts.md](fighter-parts.md), "Touch" |
| Measure the range from middle to middle | The gap between striking part and body counts. In 499 of 710 blows the reach is 0. | He never arrives, or strikes the air | [fighter-parts.md](fighter-parts.md), "Up to somebody and the blow" |
| Stop only the two who meet, at every hit | The whole fight stands still for a moment, only when the player's fighter strikes or is struck | Own hits feel heavy; hits of others do not stutter | [damage.md](damage.md), "What else a hit does" |
| End the fight at 0 HP | The last one must have faded: at least 40/60 s after he lies. Only then is he counted. | The last blow is seen to its end | [fight-course.md](fight-course.md), "8. Defeat and the end" |
| Let every fight be won by beating everybody | Some opponents of the story cannot be hurt: the numbers show, no HP is lost (Ridley in the trial, Gerald in the exam, the Blood Orc, Gawain at the fort, Cross). These fights end by time, or when the player is down or a volty blast is aimed at him, and the story goes on. | Else the player wins a fight the story takes as lost, or it never ends | [special-fights.md](special-fights.md) |
| End a fight when the last enemy falls | Some send in the next one first: the rider of a beaten mount (Galvados, the orcs), goblins and rats that are called. A new fighter counts before the old one is gone. | The fight is over at half | [special-fights.md](special-fights.md) |
| Give every cover, plate or lever the button | What counts is asked by each script: stepping on, the button, or only a kick (the covers in the Shrine of Fray) | The dungeon after the end stops at its first door | [special-rooms.md](special-rooms.md) |
| Open a door when Jack stands before it | Doors that slide ask whether anybody stands there | Doors shut in front of people | [special-rooms.md](special-rooms.md) |
| Take the way out of a lift from the door table | The script orders the exit | He always gets out on the lowest floor | [special-rooms.md](special-rooms.md) |
| Repair a ladder without a top | In the City of White Nights false ladders crumble under Jack, and falling from one of them is the short way on | Only the long way over a sand floor is left | [special-rooms.md](special-rooms.md) |
| Let Jack into people's homes | All 103 scripts for knocking end with a shut door, also after a kick | Homes stand open that never do | [special-rooms.md](special-rooms.md) |
| Attack minus defence | A quarter of (2 x attack - defence), 0.98 to 1.02, times the power of the hit, 1 percent more per hit in a row; at least 1 or 2. Measured: 45 hits. | Weak weapons still hurt; combos grow | [damage.md](damage.md), "Damage" |
| Let a guard halve the damage | First hit 10 percent, second 5, then nothing, except from the 120 degrees behind. Some hits break the guard (40 percent) or cannot be guarded. | Holding the guard is much stronger than one expects | [damage.md](damage.md), "Damage" |
| Let every hit interrupt | A hit that takes less than 5 percent of his full health does not make him flinch, unless it throws him down or the striker has effect 128 | Large enemies go on with their attack | [damage.md](damage.md), "What else a hit does" |
| Let a strong push knock somebody down | A bit of the hit decides. The push only says how far he goes. | Hard pushes slide him back on his feet | [damage.md](damage.md), "What else a hit does" |
| Ask for good timing in a combo | One press anywhere between the first blow and the mark for the next attack counts, met or not; up to five attacks. A guarded hit ends it. | A combo is easy to go on, and enemies stop it by guarding | [motion-scripts.md](motion-scripts.md), "What only these scripts do" |
| Let every following attack begin at the same moment | For Jack the moment depends on WHICH attack follows: after attack 0 with weapons of kind 1, attack 3 may begin at 21/60 s, attack 1 only at 27/60 s, most others at 30/60 s. For everybody else it is one moment. | Some orders of the attack menu are faster than others; that is lost | [motion-scripts.md](motion-scripts.md), "Attack times", and the column `next_for` of [attack-times.csv](attack-times.csv) |
| Stop everybody for a big spell | Only the caster is busy. For a volty blast everybody else does stop. | One can still hit somebody who prepares a spell | [fight-course.md](fight-course.md), "7. Big spells and volty blasts" |
| Keep the order until its target is dead or gone, and let it name them | When somebody is taken out of the fight every order about them stays in its list but loses its target (`Fighter_BodyForget` 203afee0), as do the notes of the last hit given and taken. The script then looks for another. | A companion told to lure one enemy stands still after that enemy is gone | [fight-course.md](fight-course.md), "8. Defeat and the end" |
| Let every effect of a command run by its own time | Only the order has a time. When an order with a time that is at work goes, ALL effects of kind b (hex: from commands) on that fighter end (`OrderBase_End` 203d4b00, `Orders_RemoveOne` 203d4bb0); some effects have no time of their own (89, defence 0, of Last Resort) | Last Resort takes the defence until the end of the fight | [effects.md](effects.md) |
| Read the attack buttons only while the fighter can act | The clocks of square and cross (6/60 s) and of the dodge (18/60 s) are wound and run down in every picture, whatever he is doing (`PadBrain_Update` 203a3300) | Else a press from before a hit is still waiting after it: a dodge or a volty blow that nobody asked for | [fight-course.md](fight-course.md) |
| Drop a target the moment it has 0 HP | The scripts of enemies and companions ask whether it is ready, can be aimed at and, if wanted, does not lie (`Fighter_IsFair` 203d57b0). HP is not asked, and the test of the ailment beside it can never be true (one byte against 200 hex) | When the first blow kills, the second still falls; without this whoever is on the way turns round at once | [battle-scripts.md](battle-scripts.md) |
| Take a used thing when the menu closes, or when it works | It is taken at the start of the motion and works later | Whoever is struck in between loses it for nothing | [effects.md](effects.md), "Using a thing" |

## People, things, growth

| What one would do | What the game does | What one notices | Where |
|---|---|---|---|
| Make people when Jack comes in, at fixed places | Everybody lives by a day plan everywhere. On entering, each is put on his route by percent. Measured: the hours of the plans, 18,748 cases. | One meets people on their way, and can wait for them | [field.md](field.md), "The people" |
| Let the party walk behind Jack | Nobody follows. Members are only numbers until a scene or a fight makes their figures; on the day they join they still live their own plan. | Jack walks alone | [field.md](field.md), "The party outside fights" |
| Let the late ones jump to their place | In Jack's room they walk up to 1.5 times as fast, early ones down to 0.8. From 15 game minutes late on they do not answer. | Somebody held up hurries and ignores Jack | [field.md](field.md), "The party outside fights" |
| Bring monsters back when one comes in again | Beaten ones are gone until the next night, then often stand in other places; those of 77 of the 230 groups never come back (Tusky Mammoth, Killer Queen) | Cleared ways stay clear for the day | [creatures.md](creatures.md), "How a number is looked up" |
| Fill a room with all its monsters while it is set up | Most places stay empty when Jack stands within 300 (3 m) of them at that moment (some within 500), and some kinds have a highest number at one time. | Else a fight begins right at the door | [creatures.md](creatures.md), "How a number is looked up" |
| Share the experience | Everybody of the party still standing gets the whole sum, the leader even when he is down. Fallen companions and guests get nothing. | A large party grows faster, not more slowly | [rewards.md](rewards.md), "After a fight: dagols, experience, things, levels" |
| Give each shop a list of goods | It sells what the shopkeeper carries. Buying takes nothing from him, what one sells is gone. Measured: 238 of 246 people. | Goods never run out, and a sold thing cannot be bought back unless he carries it anyway | [shops.md](shops.md), "Where the goods come from" |
| Roll the growth by chance | Growth stands in tables, the same in every game | Loading again for better values is of no use | [rewards.md](rewards.md), "Levels" |
| Leave the fallen at 0 HP, or heal them | After the fight they have 1 HP and no ailment | Left at 0 he falls at once when the next fight begins; healed, a defeat would cost no health | [rewards.md](rewards.md), "Levels" |
| Make friendship a bonus in fights | No fight value uses it. Each defeat costs a companion 25; standing without an ailment at the end of a won fight gives 1. | Careless fights spoil friendships for a long time | [recruiting.md](recruiting.md), "Friendship"; [rewards.md](rewards.md), "After a fight: dagols, experience, things, levels" |

## Story scripts

| What one would do | What the game does | What one notices | Where |
|---|---|---|---|
| Stop at every wait command | A wait is only noted. The script stops at the command whose "go on" bit is missing, until all noted waits are over. | Figures would walk one after the other instead of together | [story-scripts.md](story-scripts.md), "The file" |
| Kill a script that is stopped | Its clean-up part, behind label 7, still runs to the end at once, waits ignored | Doors, cameras or people stay as the scene had them | [story-scripts.md](story-scripts.md), "Running" |
| Begin a started script in the next picture | Started by another script it has its first turn in the same picture | What it sets shows one picture late | [story-scripts.md](story-scripts.md), "Running" |
| Test a wait first, then take off the time | The step comes off first. A wait of 4 goes on in the fourth picture after it. | Every wait lasts one picture longer, and long scenes get slower | [story-scripts.md](story-scripts.md), "Waits (`03`)" |

## Windows and menus

| What one would do | What the game does | What one notices | Where |
|---|---|---|---|
| Move the hand at once, or evenly | It travels 6/60 s, soft at both ends. Buttons pressed on the way are lost. | Quick double presses count once | [widgets.md](widgets.md), "The hand and the pad" |
| Repeat held buttons by the settings of the engine | First repeat in the 13th picture, then every 4th. With the way of the hand: one entry every 8 pictures. | Lists run at another speed | [widgets.md](widgets.md), "The hand and the pad" |
| Go round at the end of a list while the button is held | A list longer than its page goes round only with a fresh press | A held button stops safely at the last entry | [widgets.md](widgets.md), "Methods of a widget (158bd0) and its relatives" |
| Count money smoothly to the new sum | In every other picture by a power of ten: 333 less takes 18 steps, 36 pictures | The rattle of the money box, quick at first and slow at the end | [shops.md](shops.md), "How one buys or sells" |
| Take y of a text as its upper edge | It is the lower edge. A space is 12 dots wide at full size, and all is cut to whole dots. | All texts stand a line too low | [widgets.md](widgets.md), "Texts" |
| Stretch or move windows for 16:9 | For the wide picture animation n + 1 is played where it exists; it has places of its own | Stretched letters, or windows not at the border | [widgets.md](widgets.md), "Flat animations: `PAF1`" |

## Saving

| What one would do | What the game does | What one notices | Where |
|---|---|---|---|
| Save where everybody stands | Only Jack's place is kept. For the others the plan counts: on loading it is run from midnight to the hour of the clock. | People stand where the hour wants them, not where one left them | [save-data.md](save-data.md), "Loading, and a second playthrough" |
| Save the values with their bonuses | Bonuses are written as 0. The effects of what is worn start again on loading. | Saved with bonus, values grow with each loading | [save-data.md](save-data.md), "People" |
| Give back all flags | Flags 1 to 97 are cleared after loading | Scripts find half-finished notes of the last scene | [save-data.md](save-data.md), "Loading, and a second playthrough" |
| Take companions over into the second game | Only who was won once, abilities, links, practice, money, records, things that are used up, and settings come over. Nobody is a friend at the start. | All must be won anew | [save-data.md](save-data.md), "Loading, and a second playthrough" |
