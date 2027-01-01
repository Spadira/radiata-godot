# What counts pictures instead of time

Nearly everything in the game moves by the step of the round (37f330, 1 = 1/60 second) or the seconds (37f340), so it looks the same at any number of pictures a second.
This page lists what does not. It is for a port that runs fights at 60 or everything at 120, and for anybody who wonders why something looks too fast there.
All of it was read in the code; what was tried in the running game says so.

**Rates of the original:** fights 30 (a step of 2), everything else 60 (a step of 1): field, menus, shops, story, title, results after a fight.
So a right form in a fight is "the old amount x step / 2", elsewhere "the old amount x step".

## 1. Wrong as soon as fights run at 60

| what one sees | where | what happens | right form |
|---|---|---|---|
| weapon trails half as long | `Trail_AddPoint` 313cc0 | one piece for each picture, 4 as a rule | a new piece only for every 2 of the step (elsewhere 1); in between overwrite the newest |
| a companion who leaps to its place in a link whirls twice as fast | `Leap_Update` 203c0320, +24 | + 60 degrees each picture | 1.0472 x step / 2 |
| the figure shaken by the stick swings twice as wide, at 120 about four times | `PadBrain_UpdateShake` 203a31c0, +40 | adds 4 x sine each picture | x step / 2. Leave +38 (way of the stick) alone: its sum is right at any rate |
| the mosaic of a blinded player closes in half a second instead of one | `BlindMosaic_Update` 203b1950, +284 | + 1/30 each picture | step / 60 |
| water with rings: twice as many drops, rings gone in half the time | `WaveGrid_Step` 26d2b0 | one drop each picture; speed x mask each picture | count the step for the drops; mask to the power step / 2 (field: step) |
| smear in the picture for the television dies away in half the time (scenes 500, 502) | `Cmd68_ScreenLook` 2d79f0, +3e6c and +3e70 of the screen | share of the new picture mixed in once a picture | 1 - (1 - share) to the power step / 2 (field: step) |
| pupils jump to their goal in half the time, darts of the eyes twice as many | `Eyes_Step` 2aeaf0, +8 and +c | a fixed way each picture (`Eyes_MoveTo` works it out in percent a picture) | way x step / 2 (field: step) |
| with L2 / R2 the camera is at full speed 2.5 times sooner, at 120 five times | `BattleCamera_Input` 20388b10, +10 | pushes 0.5 degrees each picture, but moves and brakes in steps of 1/60 s; the top speed is the same | push 0.0035 x step, and no braking while the button is held (the original leaves the braking out only in the step after a push) |

Hardly seen there:

| what | where | right form |
|---|---|---|
| wind, push, springs and air brake of hair and cloth twice as strong (gravity is right) | `Hair_Update` 1bb940 | force x step / 2 (field: step); brake b: 1 - (1 - b) to the power step / 2 (field: step) |
| glittering water: pushes die away in half the time | `Waves_Step` 1ef7c0 | mask to the power, push x the square root of step / 2 |
| after-image fades faster; measured, not visible ([drawing.md](drawing.md), 12) | `ScreenFeedback_BuildPacket` 207420 | leave it |
| nothing: the sparks of a hit are turned by chance only once | `RandomSpin_Update` 2039e370 | leave it: it acts in one picture only |
| the wait before the camera turns by itself is broken off less often | `BattleCamera_Input` 20388b10 | limit 20 x step / 2 |
| the camera follows somebody more tightly; so does way of following 4 of the people | `Camera_StepTarget` 278c50; `Mover_UpdateFollow` 2982d0 +138 | the share that is left to the power step / 2 (field: step), not times it |
| rings while wading come faster; slow falls into water give no splash | `Steps_Update` 294500 +e4 | speed x step / 2 (field: step); compare with 2 x step (in fights 1 x step) |
| legs of a stride made by script move at HALF speed: the step is applied twice (only person 2083, 7 places) | `ActorStride_Update` 284df0 | way / step |
| colour of some particles wanders wider | `ParticlesProgram_Step` 2654e0, command 16 | width x the square root of step / 2 (field: step) |
| pause sign and disc sign move twice as fast | `Time_DrawStandstill` 2c4710 +1c | count the step |
| a fighter led by a script lowers its guard after 3 pictures; the Wide Link waits 5 | `BattleScript_SetGuard` 203d6290 +40; `WideLink_AttackUpdate` 203c87f0 +c | count 6 and 10 down by the step |
| 17 places of boss scripts with a chance in every picture: the wait ends after 0.08 instead of 0.17 seconds | `BattleScript_Update` 203d70d0 | run scripts every 2 of the step, or leave it |
| hand of a choice in a message arrives sooner; name plates leave sooner | `MessageMarks_Update` 2ecd70 +2c; `TextWindow_Update` 2f4a70 +198 | count 8 and 8 down by the step (elsewhere 4 and 4) |

## 2. Wrong only above 60

**The step is cut to a whole number.** At 0.5 that gives 0:

| what one sees | where | right form |
|---|---|---|
| films stand still on the first picture | `MoviePictures_BuildList` 1b2240, +80bc | count down as a float, or run films at 60 |
| particles that work out several steps a picture (tails) run twice as fast | `Particles_Update` 200f70 | 37f340 = step / 60 / steps instead of a fixed 1/60 |
| fighters led by scripts decide twice after a hit: "time since the hit" stays 0 for two pictures (`last_hit_taken`) | `BattleScript_LastHitTaken` 203ddbf0 | round up |
| what is pushed with a speed that grows (`Mover_StartPush`) goes twice as fast | `Push_Step` 2bea50: at least one whole step | way x dt too |
| at an edge 50 to 100 high (at 120) people walk on in the air instead of stepping down | `Body_StepRoom` 2a24f0: difference in height / step is compared with 100, but `Throw_Update` 2b1be0 begins a fall only at 100, without the step | compare the difference itself with +60 of the body |
| fades of the settings too SLOW when they get more solid: 3 a picture becomes 1, not 1.5. Getting weaker they jump to the goal at once, at any rate | `Fade_Step` 31cd70 | keep the opacity as a float |
| a message stands still after a wait or a choice, at 120 for as long as the wait took (read, not tried) | `Text_Draw` 2b8d30, +28: a waiting command takes 100 (hex) off in each picture, but only 100 x step was added | take 100 (hex) x step off. In fights at 30 it is the other way round: time gathers while waiting and what follows on the same page comes at once |

The calendar (`Time_Step` 2c4fc0) cuts 60 x step, which is still whole at 0.5. `Hair_Update` 1bb940 would cut it for the number of its steps, but that way is switched off (the switch 37a4c0 is always 0).

**Things that run at 60 already and count pictures:**

| what one sees | where | right form |
|---|---|---|
| money counts twice as fast, with twice as many sounds (shop, field) | `MoneyBox_Write` 38cff0, bit 0 of 37f9b8 | once for every 2 of the step |
| experience after a fight counts twice as fast | `ResultPage_StepCount` 203f71d0 | 1/1000 x step. Not halved at 60: results already run at 60 |
| streak behind the hand of the menus half as long | `HandTrail_Fade` 2fd290 and `HandTrail_AddPoint` 2fd370, both together | 2 x step; a piece for every 1 of the step |
| somebody who is stuck gives up sooner and collides again sooner | `Person_Unstick` 38b050, person +334 | count 30 (7 for somebody without a point to walk to) and 29 by the step |
| the pause of 10 pictures after a talk | `Person_Update` 38b2d0, person +35c | + step |
| a door that swings pushes Jack out of its way twice as fast | `Jack_AvoidDoor` 2a1100 | 16, 8, 1 x step |
| the middle of the change to a fight wanders twice as far | `ZoomFade_Step` 27b150 +6a0 | + way x step |
| the title waits 60 pictures for a controller | `Title_WaitPad` 103817f0, title +18 | + step |
| fault of the disc noticed after 1.5 seconds instead of 3 | `DiscQueue_Update` 138ea0, disc +70 | + step |

## 3. Right, although it looks wrong

- Thrown fighters, loose pieces and the turn of the camera in fights (`Throw_Step`, `Turner_Slope`, `BattleCamera_Update`) move in whole steps of 1/60: right speed, but above 60 they move only in every second picture.
- The interrupt of the vertical blank (12cbd0) has to stay at 60 a second; the time played hangs on it.
- Waits of the story scripts, vibration, flat animations, scroll bars, black bars: all by the step.

## More places, found later
From [port-traps.csv](port-traps.csv); read, not tried.

| function | what happens at another rate | what to do |
|---|---|---|
| parts 1 and 2 of this page, about 40 places (Trail_AddPoint, Leap_Update, PadBrain_UpdateShake, BlindMosaic_Update, WaveGrid_Step, Eyes_Step, BattleCamera_Input, Hair_Update, MoneyBox_Write ...) | too fast at other rates | the page gives the right form for each; the lines below are what it leaves out. Regex over the remarks: counts (pictures/rounds/drawings/calls)/not (by )?time |
| `Fighter_MindUpdate` 20398590 | half the time at 60 in fights: guard at the last moment fails more often | count 4 at step 1 |
| `Fight_AfterScene` 203cf9b0 | sooner; the disc is busy earlier, nothing seen | count the step |
| `Shadow_Draw` 22f790 | made and destroyed twice as often where lamps flicker: slow, not wrong | count the step |
| `FloorShadow_Prepare` 216b50 | as Shadow_Draw | count the step |
| `Files_Update` 2ad2d0 | thrown away sooner, unpacked again more often | 15 x (1 / step) |
| `MotionRules_LeaveStop` 2bc960 | the pause is over in half the time at 60 in fights | count the step |
| `ScrollTexture_Begin` 26b950 | shorter effect | count the step |
| `Mesh_BuildPieceList` 20bb90 | with one copy it builds once too often, with three the third keeps the old list: figures flicker | as many as there are copies |
| `ShadowBody_BuildPacket` 22d770 | as Mesh_BuildPieceList | as Mesh_BuildPieceList |
| `People_Update` 38bff0 | come round twice as often at 120: people appear sooner, more work | every 4th of 1/60 s |
| `Body_PushShapes` 2a35d0 | twice as fast at double rate | 1 x step |
| `Message_ChoiceColour` 2f09e0 | trembles faster at 120 | count the step |
| `Question_Update` 2fe4e0 | gone too soon above 60 | x step |
| `BattleMenu_HoldScreen` 203e62f0 | earlier; window and held picture can show the round before | count the step |
| `FriendCard_Step` 3aa1c0 | sooner; harmless unless the load is slower | leave |
| `GotSwap_Step` 397720 | sooner | count the step |
| `SaveList_Step` 3b05d0 | sooner, so more loads while scrolling | count the step |
| `TitleSaveList_Step` 1038b0b0 | as SaveList_Step | as SaveList_Step |
| `FocusMeter_Update` 1b3270 | in scenes with automatic focus the speed of the focus rises and falls twice as fast at double rate | + or - (+84) x step; in fights x step / 2 |
