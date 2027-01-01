# Fields of the main objects

For people who port the game, write mods or watch memory while it runs. Version SLUS-21262. All offsets, sizes and addresses are hexadecimal; other numbers are decimal unless "hex" stands behind them.

How to read it

- `[x]` is the word at address x. `[[37fe88]+14] + 80 * n` means: take the word at 37fe88, add 14, take the word there, add 80 * n.
- Addresses 2038xxxx and up belong to the battle program; in memory they stand at 0038xxxx and up. Functions without a name are given by address.
- Types: u8, s8, u16, s16, u32, s32, float, ptr, bits, bits16 (16 bits), vec (4 floats), quat (4 floats), mtx (10 floats in hex = 4 x 4). `A x B` = B things of size or type A (B is hexadecimal, too).
- "written by" and "read by" name one or two functions, not all. "-" = the program search saw none there; the meaning then comes from reading a function that reaches the field in another way (through a method, a copy of the whole block, or a loop).
- "likely" = purpose concluded, not proven. "not understood" = used, but the purpose is open or only partly known.
- "Time left" fields go down by the length of the step (37f330) each round.

How it was made: a program followed the types of all pointers through all 14790 function and argument combinations and noted each load and store; names and purposes come from the source, docs/functions.txt and the guides. Pointers that pass through tables of methods are not always followed, so the lists at the end of each object may miss a field; where a loop runs over several entries they can also name an offset of the next entry.

"Checked live" = compared with saved memory images: Cj1 (fight), Al3 (end of a fight), ev60b and ev63 (fight), Ee1 (field), ev67 (field with the menu program loaded).

## Fixed addresses in short

| address | is | object |
|---|---|---|
| 37f850 | the object | main object |
| 37f9b4 | pointer | save block |
| 37f9d4 | the object | time object |
| 37fe88 | pointer | actor list; +14 actors, +3c movers, +44 bodies, +54 people |
| 37f85c | pointer, only while 37f858 = 4 and the module runs (37f854 = 7), 0 before | fight module object; +14 fighters |
| 37fe78 | pointer | room; +1514 camera lead |
| 37f250 | pointer | renderer; +4080 view, +4084 light list, +4088 screen |
| 37f260 | pointer | light list |
| 37f2b8 | pointer | screen |
| 37fea0 | pointer | window list |
| 37fe68 | pointer | script machine |
| 37f1f8 | pointer, always 18e9c0 | pads |
| 37f1e8 | pointer, always 19e764 | disc queue |
| 37fe30 | pointer | sound manager |
| 37f208 | pointer, always 18d540 | sound driver |
| 381184 | word | program: 2 title, 3 field, 4 fight |

The objects behind the fixed pointers stood at the same place in all six images (615fe0 save block, 632220 actors, 62fca0 room, 4938e0 renderer, 4d7bb0 light list, 45a900 screen, 681b90 windows, 628d20 scripts, 616e90 sound). Do not rely on that: read the pointer. The fight object, models, fighters and pages move.

## 1. Main object 37f850 and its module entries

Address: the object itself stands at 37f850 (not a pointer). Size 5e0 (up to 37fe30). Table 155fa0. Set up by Game_Construct (2b5f10).
Its first fields are module entries: +4 + n * 2c, n = 0-7. The word 37f9b4 (+164) is the pointer to the save block.

| offset | type | meaning | written by | read by |
|---|---|---|---|---|
| +0 | ptr | table 155fa0 | Init_Game, ProgramBase_Construct | MemberPointer_Call |
| +4 | 2c x 8 | module entries, see below | - | - |
| +164 | ptr | save block (37f9b4) | Game_Construct, Game_Shutdown | nearly everybody, BagDiscard_Fill |
| +168 | u32 | 37f9b8: number of the picture, one more in each round of the main loop; 0 after a reset | MainLoop, Game_Reset | MainLoop, MoneyBox_Write |
| +16c | float | 37f9bc: speed of the game, 1 = normal; script command 1d | Cmd1d_Speed, Game_Reset | Time_Step |
| +170 | u32 | number of the module to start after the reset; the main loop runs as long as it is not 0 | Game_Construct, Game_OrderReset | MainLoop, Game_Reset |
| +174 | bits | 37f9c4: bit 0: a change of room is ordered (cleared as soon as it has begun); bit 1: remake the screen copies; bits 2-3: kind of night or waking up, 1-3, 0 = none (no pause and no change of program meanwhile); bit 4: a model was built: copy the room colour into the light list; bits 5-7: step of the reset, 1-3 | Doors_Update, Actor_BuildModel, Cmdc5_WakeUp | Field_Walk, MainLoop, Calendar_Runs |
| +175 | bits | 37f9c5: bit 0: Jack's figure or worn things are ordered anew; Jack_LoadFigure exchanges them and clears it. No other bit found in use | Cmd20_ActorMake, Shop_PutOn, Jack_LoadFigure | Jack_LoadFigure |
| +176 | bits | 37f9c6: bit 3: the menus of the field may be opened (off during a change of room); bit 5: the game may be paused (pages and films take it away and put it back); bits 4 and 6 are switched along with them and nobody tests them | Field_Walk, Field_RoomChange, BattleMenu_SetOpen | Jack_Update, Pause_IsAllowed |
| +177 | bits | 37f9c7: bit 1: no pause allowed; bit 2: disc fault; bit 3: notice about the hard disk (CROSS ends it and switches reading from the hard disk off); bit 5 (mark 20 hex): 30 pictures a second (set by the scene script of the fight; the main loop waits for a second blank); bit 6: paused by START (Pause_Set); bit 7: stands still without a sign | Field_Begin, Pause_Set, Time_CheckDisc | IsPaused, Pause_IsAllowed, MainLoop |
| +178 | float | 37f9c8: standstill left, in 1/60 s, counted down by the step of the round before; above 0 IsPaused says yes (only while a pause is allowed) and the objects of field and fight, which ask it themselves, stand still. Modules and files go on loading. Script command 1f, and hits | Cmd1f_Standstill, Module_Update | IsPaused, Module_Update |
| +17c | ptr | 37f9cc: the loaded save file (header of 80, the save block behind it), handed over by the save page; 0 = none | SavePage_Finish, Save_Apply | Save_Apply, SavePage_Finish |
| +180 | u16 | 37f9d0: number of the fight room given by script command 4c | Cmd4c_RoomValues, Game_Reset | Fight_Enter |
| +182 | u16 | 37f9d2: how the game or field is entered: 0 power on, 1 new game, 2 loaded save, 3 field has begun, 4 fight has begun, 5 load asked from the pause menu, 6 a finished game started anew | PauseMenu_RunLoad, Fight_Init | Field_Begin, PauseMenu_StartClose |
| +184 | 34 | 37f9d4: time object, part 2 | Game_Construct | Time_Step |
| +1cc | - | 37fa1c: the main heap | Game_Construct | - |
| +21c | - | 37fa6c: the small heap | Game_Construct | - |
| +300 | 224 | 37fb50: order of the next fight; cleared by a reset | Game_Reset, Cmd16_FightSetup | Fight_Enter |
| +524 | bc | 37fd74: the pads as the game sees them | Game_Construct | - |

Nothing used is left without a meaning here.

### Module entry (2c bytes; first one at 37f854)

| offset | type | meaning | written by | read by |
|---|---|---|---|---|
| +0 | u16 | state: 0 free, 1 start wanted, 2 being read, 3 read (waits here while bit 0 of +2 is set), 4 unpack, 5 waits while bit 1 of +2 is set, 6 make the object, 7 runs, 8 stopped, 9 ending | Module_EndAt, Module_Start | Module_Update, Module_EndAt |
| +2 | u8 | how far it may go: bit 0 = stop after reading, bit 1 = stop after unpacking; 0 = start at once | Module_Start, Module_SetValue | Module_Update |
| +3 | u8 | memory place it is loaded to (index into the addresses at 17e2b0); a module at the same place is ended first | Module_Update, Module_EndAt | Module_Update |
| +4 | u32 | number of the module: 1 title, 2 field, 3 menu, 4 fight, 5 and 6 programs without an object | Module_EndAt, Module_Start | Module_End, Module_EndAt |
| +8 | ptr | the module's object, 0 = not running | Module_EndAt, Game_Construct | Module_EndAt, Module_EndObject |
| +c-2b | 20 | built-in read request (table 1579a0) | Game_Construct | - |

Nothing used is left without a meaning here.
Note: +2 and +3 are read by Module_Update (2b4d40) only.
Checked live: fight (Cj1): entry 0 = {7, number 4, object 1d5ae60}. Field (Ee1): entry 0 = {3, number 4, object 0}, entry 1 = {number 2, object 1d5aaa0}. So look for the entry by its number, never by its place.

## 2. Time object 37f9d4

Address: the object itself at 37f9d4. Size at least 34. Table 156390. Constructor Time_Construct, step Time_Step (2c4fc0), changes of program Program_StepChange (2c45c0).

| offset | type | meaning | written by | read by |
|---|---|---|---|---|
| +0 | ptr | table 156390 | Time_Construct, Time_Destruct | UpdatedObject_Delete |
| +4 | ptr | 37f9d8: entry before it in the update list. In the images that is the object of the program that runs (field or fight) | List_AddLast, Time_Construct | List_Remove |
| +8 | ptr | entry after it in the update list | List_AddLast, Time_Construct | List_Remove |
| +e | u8 | 1 = in an update list; 0 = it is not called | UpdateList_AddLast, UpdateList_Remove | UpdateAll |
| +f | bits | bit 0: do not call it, bit 1: clear +51 and +61 of it first, bit 2: call it with the stack in the scratchpad | Time_Construct | UpdateAll |
| +10 | ptr | the update list it is in, 0 = none | UpdateList_AddLast, UpdateList_Remove | Entry_Unlink |
| +14 | ptr | layer object (b0 bytes) with the signs drawn while the game stands still; made at the start of the standstill, deleted at its end | Time_DrawStandstill, Time_Step | Time_DrawStandstill, Time_Step |
| +18 | u32 | answer of IsPaused in the round before (hex): 0 runs, 1 pause, 2 disc fault or a notice about the hard disk, 8 stands still without a sign, 10 standstill time left | Time_Step, Time_Reset | Time_DrawStandstill, Time_Step |
| +1c | u32 | pictures since the standstill began; bits 2-3 choose the picture of the moving sign | Time_DrawStandstill, Time_Step | Time_DrawStandstill |
| +20 | u32 | cleared by Time_Reset and Time_CheckDisc, never read | Time_Reset, Time_CheckDisc | - |
| +24 | float | time since the disc fault in 1/60 s, counted only while the state of the drive is odd; at 120 (decimal, 2 seconds) the second disc sign is shown. With an even state the first sign comes at once and this is 0 | Time_DrawStandstill, Time_Step | Time_DrawStandstill |
| +28 | u32 | change of program wanted: 1 field, 2 fight, 3 and 4 menu, 5 title, 6 fight without the zoom; 0 = none | Program_Begin, Time_Reset | Field_Step, Field_WaitForMenu |
| +2c | u32 | step of that change (docs/fight-course.md) | Program_Begin, Program_StepChange | Program_StepChange |
| +30 | ptr | ScreenState object (60 bytes): notes what is hidden for the change (actor groups, camera, room, windows, colour, switches) and puts it back afterwards | Program_StepChange, Time_Construct | Program_StepChange, Time_Destruct |

Used, never read: +20.
Checked live: +4 is 1d5ae60 in Cj1 = the object of module 4, and 1d5aaa0 in Ee1 = the object of module 2 (the entry before it in the update list).

## 3. Save block

Pointer [37f9b4]; 615fe0 in every image. Size 870. No table. The inside is described in docs/save-data.md; nothing found here contradicts it. Only the fields that other objects point to:

| offset | type | meaning | written by | read by |
|---|---|---|---|---|
| +8 | u32 x 2 | the two clocks (calendar) in 1/60 of a game second: 1 real second = 1 game minute, a day = 4f1a00, back to 0 after 365 days (70c81200). Bits of +0: 29 chooses the clock, 30 and 31: clock 0 and 1 run | Calendar_Set, Time_Step | BattleScript_Clock, Calendar_Runs (bits of +0 only), Camera_StepRoomValues |
| +410 | s32 x 100 | script variables 0-ff; +458, +49c and +4e0 below lie in here. Variable 0 gets a new random number in each round (Time_Step) | Script_GetVar, Script_SetVar | BattleScript_Counter, FightActor_Load |
| +458 | s32 | answer of the window asked last (Window_Tell): a choice, or the state of the window; -1 = that window is not open, ff = the time for the answer ran out; 0 when a question (window 9) or a figure of the fight (window 15) opens | Window_Tell, Window_Open, Question_Update | BattleMenu_MayOpen, BattleMenu_MayOpenLinks |
| +49c | s32 | place on the map: number from the name of the map area he stands in | Jack_NoteMapPlace | FieldMap_Build, MapHere_Build |
| +4e0 | s32 | walking speed of the leader in percent, changed by worn things; 0 = 120, at most 150 (decimal) | EffectOf_WalkSpeed_Start, EffectOf_WalkSpeed_Undo | Jack_Pace |
| +810 | vec | leader's place to come back to after a fight, the menu, saving or the night | Fight_Enter, Program_ToMenu, Cmd1c_Return | Room_Start, PauseMenu_End |
| +820 | quat | leader's direction to come back to after a fight, the menu, saving or the night | Fight_Enter, Program_ToMenu, Cmd1c_Return | Room_Start, PauseMenu_End |
| +830 | u16 | leader: person | Cmd18_Party, Game_Reset | BagDiscard_Fill, BagDiscard_PutWon |
| +834 | 4 x 5 | party: person u16, then +2 bits: 0 the marked one (one at most; a sign on the card in the pause menu), 1 must stay: Party_Remove refuses unless forced | Cmd18_Party, Party_Join | Fight_MakeFighters, Party_Remove |
| +84a | u16 | room to come back to: bits 0-9 room, bits a-f way in (0 = use the place at +810) | Program_ToMenu, Fight_Enter, Doors_Update | Field_Begin, Room_Start |
| +84c | u16 | scene to play after the fight, 0 = none; a new game begins with 500 (decimal) | Cmd16_FightSetup, Field_Begin, Field_AfterFight | Field_AfterFight, Room_Start |
| +84e | u16 | number of the script in that scene (15 bits) | Cmd16_FightSetup, Field_Begin, Field_AfterFight | Field_AfterFight |

Other offsets of this block were not listed by the program search.
Checked live (Cj1): +830 = person 1; +834 = 1, 2, 3, 44 (hex) = the four fighters of side 0.

## 4a. Actor list

Pointer [37fe88]; 632220 in the images. docs/actors.md has the full table; this is what is needed to walk the list.

| offset | type | meaning | written by | read by |
|---|---|---|---|---|
| +0 | ptr | first part of the list | Actors_Destroy | Actor_Create, Actor_Delete |
| +10 | u32 | highest used index + 1 | Actor_Create, Actor_Delete | ActorLoads_IsPending, Actor_Create |
| +14 | ptr | 196 actors of 80 bytes | Actors_Destroy, Actors_Init | ActorEffect_LeaveOwner, EffectsPart_OnCopy |
| +18 | ptr | order bytes, one s8 for each actor, -100 to 100 (decimal); the smallest is updated first | Actors_Destroy, Actors_Init | Actor_Create, Actor_Delete |
| +1c | ptr | table of c4 pointers: the actors sorted by their order byte, made anew each round | Actors_Init, Actors_Destroy | Actors_UpdateParts, Actor_Create |
| +20 | u32 | how many actors are in that table | Actors_UpdateParts, Actor_Create | Actors_UpdateParts, Actor_Delete |
| +24 | u8 | 1 = the list is being updated | Actors_UpdateParts, Actors_Init | Actor_Create, Actor_Delete |
| +28-6f | ptr x 12 | parts by kind: +3c movers, +44 bodies, +54 people, others in docs/actors.md | Actors_Destroy, Actors_Init | ActorValue_Affection, ActorValue_Ailment |

Other offsets of this block were not listed by the program search.

### 4b. Actor (80 bytes): [[37fe88]+14] + 80 * index

| offset | type | meaning | written by | read by |
|---|---|---|---|---|
| +0 | s32 | person, monster or thing number; 0 = free place | Actor_Begin, Actor_Clear80 | ActorLoads_Drop, ActorLoads_Update |
| +4 | u32 | copy number in the low byte; upper bits only for worn things: bits 8-1b the wearer, 1c on the kind of thing | Actor_Create, Actor_MakeCopy | ActorValue_Target, Actor_AddParts |
| +8 | u8 | kind of model | Actor_LoadModelKind, Actor_Mark | ActorLoads_Update, ActorValue_ModelKind |
| +9 | bits | groups he is hidden in; not 0 = his motions stand still and most of his parts are not updated | Actor_SetGroups | Actors_AdvanceMotions, Actors_UpdateParts |
| +a | bits | 0 hidden, 1 the way (+10) is added to the place, 2 the way is meant in his own axes, 3 heights count from the ground of the room, 4 the model is tied to the one he hangs on, 5 out of sight, 6 the turn (+20) is added | Actor_SetUpParts, Actor_HangOn, CameraFade_UpdateSight | Actor_ApplyWay, Actors_UpdateParts |
| +c | u32 | bits: 0 flies, 1 still turning, 2 foot of the kick, 3 no talking, 4 no kicking, 5 held in the air or let down, 6 the mover makes a movement (written each round), 7 went more than .01 this round, 8 touches somebody, a following somebody, b fleeing; script value 18 hands out the whole word; table in [actors.md](actors.md) | Throw_SetState, Turner_Update, Mover_Update, Actor_ApplyWay, Mover_SetFollowKind | ActorValue_WordC, Mover_SetFollowKind |
| +10 | vec | way to go this round; 0 again when it is used | Actor_AddWay, Actor_Mark | Actor_ApplyWay, ActorStride_Update |
| +20 | quat | turn to make this round; none (0,0,0,1) again when it is used | Actor_SetQuat, Actors_AdvanceMotions | Actor_ApplyWay |
| +30 | float | way walked; begins again at 0 after 100000 (decimal) | Actor_ApplyWay, Actor_Clear80 | ActorValue_WayWalked, EffectOf_WalkHeal_Tick |
| +34 | ptr | hangs on this actor | Actor_HangOn, Actor_LetGo | Actor_CloneTree, Actor_HangOn |
| +38 | ptr | first actor that hangs on it | Actor_HangOn, Actor_LetGo | Actor_Child, Actor_DropModel |
| +3c | ptr | next one that hangs on the same | Actor_HangOn, Actor_LetGo | Actor_Child, Actor_LetGo |
| +40 | char[10] | name of the part it hangs on | Actor_HangOn | Actor_CloneTree, Actor_MakeCopy |
| +50 | ptr | the actor this one is a copy of | Actor_BecomeCopy, Actor_DropModel | ActorValue_Bits6, Actor_BecomeCopy |
| +54 | ptr | next copy; in the original: its newest copy | Actor_BecomeCopy, Actor_DropModel | Actor_BecomeCopy, Actor_CopyAt |
| +58 | ptr | model (object 5b) | Actor_BecomeCopy, Actor_BuildModel | ActorFade_AlphaOne, ActorFade_ColourOne |
| +5c | ptr | node that moves and is drawn (object 5a); place at +20 | Actor_Begin, Actor_Clear80 | ActorTrail_Begin, Actor_AddWay |
| +60 | ptr | shapes, touch | Actor_DropModel, Shapes_TakeFile | Actor_LoadModel, BodyRule_BumpsIntoOthers |
| +64 | ptr | file the shapes lie in | Actor_DropModel, Shapes_TakeFile | Actor_DropModel, Shapes_TakeFile |
| +68 | u8 | the shapes belong to another one: do not free | Actor_DropModel, Shapes_TakeFile | Actor_DropModel, Shapes_TakeFile |
| +70 | ptr | values of the figure (object 5c) | Actor_SetFigureValues, Actor_Clear80 | ActorValue_Bits6, Actor_MakeCopy |
| +74 | ptr | motion player (object 6) | Actor_AddParts, Actor_DropMotions | ActorLoads_Update, ActorStride_Update |

Note: +6c: class table of the small object at +60 that holds the shapes and their file (1554b0); Actor_Destruct sets it, no reader found. +78, +7c: no use found in the whole program.
Checked live: 6 actors in Cj1, 6 in Ee1: person numbers, node, model, values, player; the back pointers (mover +10, body +0, person +4, fighter +a4) agree with the actor's address.

## 5a. Node: base of everything that is drawn

From an actor: +5c. From a model: list +18. From the camera and lamps: the object itself. Size 210. Tables: 14f970 (the plain node, base of all; all actor nodes in the images), 155260 (base of camera and lamps). Constructor Object_Construct (1ceff0).

| offset | type | meaning | written by | read by |
|---|---|---|---|---|
| +0 | ptr | table | Object_Destroy | Actor_AddWay, Actor_CloneTree |
| +4 | ptr x 2 | neighbours in the list it is in: +4 before, +8 after | List_AddLast, Node_ConstructBase | List_Remove, UpdateList_PlaceEntries |
| +10 | ptr | the list it is in (update list or renderer), 0 = none; +c group, +e 1 = in a list, +f bits: 0 do not call it, 1 clear +51 and +61 first, 2 stack in the scratchpad | UpdateList_AddLast, Entry_Unlink | Entry_Unlink |
| +20 | vec | place, relative to the parent | Object_SetPlaceVectorB, Object_SetPlaceVector | ActorTrail_Begin, Actor_CloneTree |
| +30 | quat | direction | Quat_FromAngles, Quat_Normalize | Actor_Attach, Actor_Detach |
| +40 | vec | size | Object_SetSizeVector16, Object_SetSizeVector15 | Actor_CloneTree, Actor_MakeCopy |
| +50 | u8 | place, direction or size changed: matrix must be made again | BattleCamera_Take, Camera_ChooseTarget | Bone_Update, Object_UpdateMatrix |
| +51 | u8 | the matrix was made anew since the last round (children look at it) | Object_UpdateMatrix, UpdateAll | Bone_Update, Object_UpdateMatrix |
| +60 | u8 | layer 0-c in which it is drawn | DrawnThing_ChooseLayer | Renderer_OrderPicture |
| +61 | u8 | 1 = the matrix is up to date, 0 = make it again before use | BattleCamera_Take, CameraBase_UpdateMatrix | Bone_Update, CameraBase_UpdateMatrix |
| +62 | u8 | 1 = sent in this picture; 0 at the start of each round; Mesh_RunModifiers and Movie_Update wait for it | Object_Sent, Renderer_BuildPackets | - |
| +63 | u8 | 1 = its packet for this picture is built | Mesh_Draw, Renderer_OrderPicture | Renderer_BuildPackets, Renderer_SendSecond |
| +64 | u8 | 1 = its packet is on its way, until Object_Sent; the flat drawing (class Draw, a node too) reads its own: Draw_BuildPacket builds no new chain while it is set | Mesh_SendChain, Object_Sent | - |
| +65 | u8 | pass: 0 = first (the scene), 1 = second (flat pictures and fades) | LayerObject_Construct, Draw_Setup | Renderer_BuildPackets, Renderer_SendSecond |
| +66 | u8 | may touch the edge of the drawing area: a vector program with a test at the edge is used | Models_CullAll | Mesh_BuildPieceList, Renderer_CullByView |
| +67 | u8 | 1 = it reaches into the fog and is drawn with it; 0 = nearer, or the camera has no fog | Models_CullAll | Mesh_Draw, Particles_SetLight |
| +69 | u8 | number of the sub-picture (1-32) it is drawn into, 0 = the main picture | Renderer_FillSubPictures, Scene_BuildShared | Renderer_OrderPicture, Renderer_BuildPackets |
| +6a | bits | bit 2: first thing that shows a sub-picture (the sub-picture is drawn just before it); bit 3: the last one (its memory place is free afterwards); bits 0-4 are cleared each round | Renderer_OrderAll | Renderer_BuildPackets |
| +6c | bits16 | marks (hex): 1 hidden, 2 seen only from its front, 4 stays with the camera, 8 another detail is shown, 10 out of view, 20 uses opacity, 40 opacity below 0.5 (only with 20), 80, 100, 200 = turns to the camera about x, y, z, 400 = always counts as in the picture, 800 with 2: fades edge-on, 1000 = glow, 2000 its pictures move unseen, 4000 with 2: front of the parent. Any of 59 = not drawn; 49 is the same without "out of view" | Model_SetOpacity, Models_CullAll | Renderer_OrderPicture, Models_CullAll |
| +6e | u16 | type (hex): 1 base, 2 plain node, 4 camera, 6 detail group, 100 mesh, 110 and 111 floor shadow and its part, 120 and 121 body shadow and its part, 300 flat picture, 301 zoom fade, 400 particles, 500 emitter, 600 and 601 wall plane and ball, 700-704 pushes, 901 renderer, b00 and b01 start and end of a sub-picture, c00 film, d00 projector, e00-e04 glows and focus, f00 feedback, 1000 flare, 1100 occluder, 1200 depth probe, 1300 clip window, 4020 screen cover; others not listed | Object_Construct | Figure_Emit |
| +80 | ptr | own view, 0 = the usual one | Object_CopyPlaceBase | Object_FaceCamera |
| +84 | float | depth from the camera of the nearest point of its ball (depth of the middle minus the radius); with mark 400 the third number of its place, unless the byte +68 is not 0 (then the depth is left alone) | Models_CullAll | DrawList_SortByDepth, Renderer_CullByOccluders |
| +88 | bits | sub-pictures in which it is still to be shown, one bit for each; for each one the renderer makes a copy and clears the bit | Scene_Build, Scene_BuildShared, Renderer_FillSubPictures | Renderer_FillSubPictures |
| +8c | bits | sub-pictures (mirrors, screens) that it shows on itself, one bit for each; they count as wanted (37ef30) until it leaves the picture or is destroyed | Mesh_LoadPicture, Object_Leave | Renderer_OrderAll, Object_Destroy |
| +90 | mtx | matrix to the world, with its own offset | CameraBase_UpdateMatrix, Object_UpdateMatrix | Actor_AddWay, Actor_HangOn |
| +d0 | mtx | matrix to the world, without the offset | Object_UpdateMatrix | Object_PlaceNow, Object_UpdateMatrix |
| +110 | mtx | matrix of the offset | Object_BuildMatrix | Object_PlaceNow, Object_UpdateMatrix |
| +150 | mtx | +90 or +d0 with rows and columns exchanged, made when needed; bits 3 and 4 of +20e say which | Sound_Direction, Shapes_HitBall | Object_InvertMatrix |
| +190 | mtx | inverse of the matrix at +150 | Object_InvertMatrix | Sound_Direction, Shape_HitsBall |
| +1d0 | vec | offset: place | Camera_ChooseTarget, Cmd58_CameraShakeEnd | Object_BuildMatrix |
| +1e0 | quat | offset: direction | Object_CopyPlace | Object_BuildMatrix |
| +1f0 | vec | offset: size | Object_CopyPlace | Object_BuildMatrix |
| +200 | float | opacity, 1 = solid; works as a switch: from 0.5 on the object is drawn whole, below that not at all (bit 40 of +6c; seen in the running game with .5 and .499). A real fade goes through the alpha of the colour (+57c of a mesh) | Model_SetOpacity | Object_GetOpacity |
| +204 | float | largest scale of the matrix, measured when bit 6 of +20e is 0 | Shapes_HitBall | Shapes_HitBall |
| +208 | ptr | parent | Actor_HangOn, Actor_LetGo | Actor_HangOn, Actor_LetGo |
| +20c | bits16 | what it takes over from the parent: bits 6-8 the size (only tested together: 1c0; all 0 = without the size), bit 9 opacity; bits 0-5 are never tested. Begins as 1ff | Object_CopyPlace, Scene_PlaceObject | Object_UpdateMatrix, Object_GetOpacity |
| +20e | bits | 3: +150 comes from +90, 4: +150 comes from +d0, 5: the inverse at +190 is up to date, 6: the scale has been measured; all cleared with a new matrix; 7: a sound follows the object | Object_UpdateMatrix, Sound_PlayAt | Object_UpdateMatrix, Object_Destroy |

Used: +f, see +10.
Checked live: place of Jack in Ee1 = 7411.965, -132.3, -198.283; body +64 (height of the ground under him) = -132.3. Directions have length 1. Opacity 1.0, type 2.

### 5b. Model (scene): [actor + 58]

Size b4 for actors (b0 without the word +b0, the actor's node). Table 158150 for people and room models (class ActorScene, on top of 152cb0). Constructor Scene_Construct (23fa20).

| offset | type | meaning | written by | read by |
|---|---|---|---|---|
| +0 | ptr | table | - | Actor_DropModel |
| +4-13 | list | link of the list it is in | - | - |
| +14 | ptr | file in memory (FPS piece) | Scene_BuildShared, Scene_SetOwnFile | Scene_Build, Scene_BuildShared |
| +18 | ptr | nodes, 10 bytes each: +0 byte (0 = usual, 1 = has no entry at +c, freed later through the release queue), +4 mesh data, +8 object, +c entry in the file | Scene_DeleteObjects | Actor_BecomeCopy, Actor_BuildModel |
| +1c | ptr | start of the data in the file | Scene_Build, Scene_BuildShared | Scene_Build, Scene_BuildShared |
| +20 | ptr | block of counts; +4 = number of nodes | Scene_BuildShared | Model_AllocateBuffers, Model_ForgetLinks |
| +24 | ptr | renderer | Scene_Build, Scene_BuildShared | Scene_BuildShared |
| +28 | ptr | update list | Scene_Build, Scene_BuildShared | Scene_BuildShared |
| +2c | ptr | light list | Scene_Build, Scene_BuildShared | Scene_BuildShared, Scene_DeleteObjects |
| +30 | ptr | view | Scene_Build, Scene_BuildShared | Scene_BuildShared |
| +34 | ptr x 10 | motions that use this model; the first is its own | Scene_DeleteObjects, Scene_NoteMotion | Scene_DeleteObjects, Scene_NoteMotion |
| +74 | ptr | names to hang things on, 10 bytes each | Scene_Build | Scene_HangOnOther |
| +78 | u32 | how many | Scene_Build | Scene_HangOnOther |
| +7c | ptr | model of the actor it hangs on, 0 = none: nodes whose parent number is negative take the node of that model with the name at +74 as parent | Actor_HangOn, Actor_LetGo | Model_ForgetLinks, Scene_HangOnOther |
| +80-93 | list | objects made for it | Scene_Construct | Scene_BuildShared, Scene_DeleteObjects |
| +94 | u32 | place where the last search by name ended. The word behind it, +98: colour of the sky from the head of the file, which Room_Start hands to Room_SetSkyColour | Scene_FindNode | Scene_FindNode |
| +9c | u8 | 1 = the file is shared, not freed with it | Scene_BuildShared, Scene_SetOwnFile | Scene_SetOwnFile, Scene_SetSharedFile |
| +9d | u8 | not 0 = keep the nodes when the file is changed; only ever set to 0 | Scene_Construct | Scene_SetOwnFile, Scene_SetSharedFile |
| +9e | u8 | from the head of the file: 1 = each node has its own bits for what it takes over from the parent, 0 = all take over the size as well (1c0) | Scene_Build | Scene_PlaceObject |
| +9f | u8 | 1 = the nodes belong to the object of 37f178 and are not deleted with it; 37f178 is never set, so always 0 | Scene_Build, Scene_BuildShared | Scene_DeleteObjects |
| +a0 | u8 x 10 | one byte for each motion at +34: 0 = the motion uses this model as its first one (+58 of the motion), not 0 = as its second one (+5c) | Scene_NoteMotion | Scene_DeleteObjects |

Nothing used is left without a meaning here.
Checked live: +24, +28, +2c, +30 = 4938e0, 48b450, 4d7bb0, 4d7fb0 = the objects of [37f250], the update list, [[37f250]+4084] and [[37f250]+4080]. Jack has 7a (hex) nodes; +34 = the motion that runs.

### 5c. Values of a figure (piece RCAD): [actor + 70]

No table: a piece of the figure's file. Script command 31 changes +a, +c, +10 and +64 to +9b, and the shortest pause between blinks in the face data; for a copy it does so in the values of its original.

| offset | type | meaning | written by | read by |
|---|---|---|---|---|
| +8 | bits | 3: heights count from the ground of the room (goes to bit 3 of actor +a), 4: it has footsteps | - | Actor_SetUpParts |
| +9 | bits | bit 4: the head turns, bit 5: it throws body shadows, bit 6: kind of turning (copied into the turner), bit 7: it has a face | - | Actor_MakeCopy, Actor_LoadModel, Actor_SetUpParts |
| +a | bits16 | bit 0 eyes; bits 1-3 how many neck parts share the turn; bit 4 the neck parts turn about z instead of x; bits 6-9: row in the table of throw values 203f3410 (row 0 = cannot be thrown); bits b-d: kind of footstep sound; bit e: no footstep sounds (switched by command 31) | ActorValue_Bits6, Cmd31_FigureValues | Head_TurnNeck, Fighter_MindStart, Steps_Update |
| +c | float | turn speed, radians a picture (1/60 s), used when no other speed is given; not limited (only a speed given to Turner_SetSpeed is cut to pi); in fights twice this is used for turning to the target of an attack | Cmd31_FigureValues | Turner_SetSpeed |
| +10 | float | no walking while the turn left (radians) is at least this | Cmd31_FigureValues | Turner_Update, Fighter_MindStart |
| +14 | u32 | how far from the start of these values the data of the face lie | - | Cmd31_FigureValues, Face_SetUp |
| +18-5f | 18 x 3 | camera of the talk picture, for each of its three kinds: place (3 floats), then turn (3 floats) | - | TalkPortrait_FigureValues |
| +60 | bits | bits of the body (docs/walking.md) | - | Actor_SetUpParts |
| +64-7f | float x 7 | shares of the neck parts, as many as +a says | Cmd31_FigureValues | Head_TurnNeck |
| +80 | float | head: smallest angle up and down, radians | Cmd31_FigureValues | Head_FindAngles |
| +84 | float | head: largest angle up and down, radians | Cmd31_FigureValues | Head_FindAngles |
| +88 | float | head: largest angle to either side, radians | Cmd31_FigureValues | Head_FindAngles |
| +92-9b | s16 x 5 | talking to him: +92 how near one must be, +94 and +96 smallest and largest difference in height, +98 and +9a where the spot lies from his place (x and z in his own axes) | Cmd31_FigureValues | Talk_Find |

Not used: +8c (float; written by Cmd31_FigureValues with bit 4 of its flags, read by nobody), +90 (s16, always 0). +4 is the version (4), +6 the length in words. What was listed as +0 is the first half-word of the face data (+14).
Checked live: turn speed .131 for Jack and Ridley (2), .175 for 3 and 44, .087 for the ogre (470).

## 6. Motion player: [actor + 74]

Size 3c0. Table 156200 at +32c (base 155c70). Constructor MotionPlayer_Construct (2bbd20), destructor 2bbb80. It keeps two motions: the running one and a second one that is blended in.

| offset | type | meaning | written by | read by |
|---|---|---|---|---|
| +0 | ptr | model | Player_SetObject, MotionPlayer_Clear | Actors_AdvanceMotions, Motion_Create |
| +4 | ptr | points to +60 of its actor (the shapes) | Player_SetObject, MotionPlayer_Clear | Motion_Create, Motions_Build |
| +8 | ptr | player it follows (parts that move along) | Player_DropPlaces, Player_Join | Actor_LoadMotions, Actors_AdvanceMotions |
| +c | ptr | next follower | Player_DropPlaces, Player_Join | Player_Advance, Player_ApplyAll |
| +10 | 10 x 8 | places for motion files: +0 file, +4 table of motions (4 for each), +8 u16 number of the set, +a u16 how many motions, +c u8 how they were built: 0 not, 1 objects without curves, 2 the curves are joined to the bones too (ready to run), +d u8 the file is its own | Motions_Build, Motions_SetFile | ActorLoads_Update, ActorValue_MotionKind |
| +90 | u8 | not 0 = the player stands still; way and turn of the round become 0 | FightActor_Load, Player_Init | Actors_AdvanceMotions, Player_ApplyAll |
| +91 | bits | 0 the actor takes over the way of the motion, 1 also its turn, 2 only the way and turn are taken out of the motion, the figure is not set | Actor_MakeCopy, Player_Next | Actors_AdvanceMotions, Player_Advance |
| +94 | ptr | motion that runs | Player_DropPlaces, Player_Next | Player_Advance, Player_ApplyAll |
| +98 | float | time in it, in 1/60 s at speed 1; below 0 = the glide into it is running | Cmd24_MotionSpeed, FightActor_Load | ActorValue_MotionFrame, Fighter_State |
| +9c | float | speed factor | Player_Init | Player_Advance, Room_Update |
| +a0 | ptr x 8 | waiting orders | Player_Next, Player_Queue | ActorValue_MotionNext, ActorValue_MotionNextKind |
| +c0 | u32 | order that runs (+c0 to +13f, 80 bytes, copied from the waiting order): low 24 bits number of the motion, high byte the place (0-7) of its set | Player_Next | ActorValue_Motion, ActorValue_MotionKind |
| +c4 | bits | of the order: 0 take the next one at once, 1 use the way of the motion, 2 use its turn, 3 not if it is already in line, 5 no motion script | Cmd24_MotionSpeed, Player_Next | Player_Advance, Player_Queue |
| +c6 | bits | 0 start anew at the time +98, 1 a glide runs, 2 the motion has no way, 3 it has no turn, 4 the script of the motion is being run, 5 jump to the next order, 6 the motion has ended | Player_Next, Player_Advance | Player_Advance, Player_Stop |
| +c8 | s32 | repeats left: 0 last time, -1 without end | Player_Advance, Player_Next | MotionPlayer_WhenEnded, Player_Advance |
| +cc | float | time where it begins (again) | Player_Next | Player_Advance |
| +d0 | float | time where it ends, at most the length of the motion | Player_Next | Player_Advance |
| +d4 | float | speed of the motion | MotionPlayer_SetSpeed, Player_Next | Player_Advance, Room_Update |
| +d8 | float | length of the glide into it, in 1/60 s at speed 1; 0 = none, below 0 without going on with the way | Player_Next | Player_Advance, Player_Next |
| +dc-103 | float x a | numbers handed to the script of the motion (copied to +244) | Player_Next | Player_Next |
| +104-113 | char x 10 | name handed to the script of the motion (copied to +224) | Player_Next | Player_Next |
| +120 | vec | vector handed to the script of the motion (copied to +270) | Player_Next | Player_Next |
| +130 | vec | vector handed to the script of the motion (copied to +280) | Player_Next | Player_Next |
| +140-19f | - | built-in node that stands for the root of the figure (tables 14e850, 14f3f0; goes on to +202) | MotionPlayer_Destroy, Node_Construct | Player_Advance, Quat_ToAngles |
| +1a0 | vec | way of this round | Actors_AdvanceMotions, Player_Advance | Actor_SetWay, Player_Advance |
| +1b0 | quat | turn of this round | Actors_AdvanceMotions, Player_Advance | Actors_AdvanceMotions, Player_Advance |
| +1c0 | vec | change of size of this round | Actors_AdvanceMotions, Player_Advance | - |
| +1d0-1ff | vec x 3 | noted pose: place, turn, size | Motion_NotePose, TrackedNode_Construct | - |
| +200-202 | u8 x 3 | 1 = a first place, turn, size was there (only then a difference is noted) | Actors_AdvanceMotions, Player_Advance | TrackedNode_SetPlace, TrackedNode_SetTurn |
| +210-21b | - | running script of the motion, same layout as a script: +210 low half kind (e), +214 number of the motion, +218 the script | Player_Next | Player_NextEvent, Player_Rewind |
| +21c | ptr | next event of the script | Player_Next, Player_Rewind | Player_NextEvent |
| +220 | u16 | person for the script (from +2f4) | Player_Next | - |
| +222 | u16 | copy for the script (from +2f8) | Player_Next | - |
| +270 | vec | vector for the script (from +120) | Player_Next | - |
| +280 | vec | vector for the script (from +130) | Player_Next | - |
| +290 | c x 8 | the eight waits (ScriptWait) of the script built into +210 | - | - |
| +2f0 | u16 | first waiting order | Player_Next, Player_Queue | ActorValue_MotionNext, ActorValue_MotionNextKind |
| +2f2 | u16 | next free place for an order | Player_Queue, Player_Stop | Player_Queue |
| +2f4 | u32 | person | Actor_AddParts, Player_Init | Player_Next |
| +2f8 | u32 | copy | Actor_AddParts, Player_Init | Player_Next |
| +2fc | s32 | picture of the next event; 7fffffff = none | Player_NextEvent, Player_Rewind | Player_Advance |
| +300 | ptr | curve of the way during a glide, from the way of the old motion to that of the new one; 0 = none | MotionPlayer_Clear, Player_Init | Player_Advance, Player_Next |
| +304 | ptr | second motion | Player_DropPlaces, Player_EndSecond | Player_Advance, Player_ApplyAll |
| +308 | float | time in the second one | Player_Advance, Player_EndSecond | Player_Advance, Player_ApplyAll |
| +30c | float | speed factor of the second one, always 1 | Player_Init | Player_Advance |
| +310 | u32 | order of the second one: low 24 bits number, high byte the place of its set | Player_StartSecond | Actor_CloneTree, Motions_Build |
| +314 | u32 | bits of the order of the second one, laid out as at +c4; nobody but Player_StartSecond reads it, which only writes it back | Player_StartSecond | Player_StartSecond |
| +318 | s32 | second one: repeats left, 0 last time, -1 without end | Player_Advance, Player_StartSecond | Player_Advance |
| +31c | float | second one: time where it begins (again) | Player_StartSecond | Player_Advance, Player_StartSecond |
| +320 | float | second one: time where it ends, at most its length | Player_StartSecond | Player_Advance, Player_StartSecond |
| +324 | float | speed of the second one | Cmd24_MotionSpeed, Player_StartSecond, Player_EndSecond | Player_Advance |
| +328 | float | second one: length of the glide into it, in 1/60 s at speed 1 | Player_StartSecond | Player_StartSecond |
| +32c | ptr | table 156200 | MotionPlayer_Construct | ActorStride_Update, Actor_DropMotions |
| +330 | ptr | the actor the player belongs to | MotionPlayer_Construct | MotionRules_MayStartKind1 |
| +334-353 | ptr x 8 | for each place at +10 an object that lists the motions of that place, 0 = none | MotionWish_ListPlace | MotionPlayer_Destroy, MotionWish_ListPlace |
| +354 | 8 | wish of this round: +0 number, +1 set, +2 rank (a lower one does not replace a higher one), +3 bits: 0 at once, even if it is the same motion, 1 the old way does not go on during the glide, 4 may wait until a running glide is over, 6 its speed also counts for the motion that runs, 7 without end; +4 speed. Cleared each round | MotionWish_Set, MotionPlayer_StopAll | MotionPlayer_ApplySpeed, MotionPlayer_Update |
| +35c | 8 | usual wish: +0 number, +1 set, +3 bits, +4 speed | MotionWish_Note, MotionPlayer_StopAll | MotionPlayer_ApplySpeed, MotionPlayer_Update |
| +364 | 8 | waiting wish, same layout; taken when the running glide is over | MotionPlayer_StopAll, MotionWish_Take | MotionWish_Take |
| +36c | s32 | orders left before it ends | MotionPlayer_StopAll, MotionPlayer_WhenEnded | MotionPlayer_Update, MotionPlayer_WhenEnded |
| +370 | u8 | number of the place (0-7) whose rules are used | MotionWish_FindPlace, MotionWish_SetNumber | MotionWish_PickRules, Mover_StandMotion |
| +371 | u8 | what moves him: 0 nothing, 1 a wish, 2 an order | Motion_Order, MotionPlayer_Update | MotionPlayer_WhenEnded |
| +372 | u8 | 1 = the speed of this round is already set: the wish's own speed does not count | MotionPlayer_ApplySpeed, MotionPlayer_Update | MotionRules_Step |
| +373 | u8 | not 0: no list is made | MotionPlayer_Construct | MotionWish_ListPlace |
| +374 | float | glide for the next change of motion in 1/60 s at speed 1, once; 3.4e38 = none given; below 0 = the way of the old motion does not go on during the glide | Cmd23_Motion, MotionWish_Note | MotionRules_Begin |
| +378 | float | speed that always holds, 0 = none; goes before +37c and the speed of the wish | MotionPlayer_Construct | MotionPlayer_ApplySpeed |
| +37c | float | speed of this round, 0 = none; used when +378 is 0 | Throw_SetState, MotionPlayer_Update | MotionPlayer_ApplySpeed |
| +384 | ptr | rules in use: +388 for sets of kind 1, +3a0 for kind 3, 0 = none | MotionWish_PickRules, MotionPlayer_Construct | MotionPlayer_WhenEnded, MotionWish_Take |
| +39c | ptr | table 1562e0 of the built-in rules +388-39f (kind 1) | MotionPlayer_Construct, MotionPlayer_Destroy | - |
| +3b4 | ptr | table 1562b0 of the built-in rules +3a0-3b7 (kind 3) | MotionPlayer_Construct, MotionPlayer_Destroy | - |

Nothing used is left without a meaning here, except +290 to +2ef.
Built-in rules: +388-39f and +3a0-3b7, each +0 (1 for sets of kind 3, 0 for kind 1), +1 rounds in which it is still left alone after a replaced motion, +4 to +9 the motion that waits (number, group, bits, glide, where it comes from, place of its set), +14 table. +380: group of the last standing motion (number 1), written by MotionRules_Step (2bcb40) when it starts motion 1, read by MotionRules_Next (2bcfa0): when the motion that follows is number 1 in group 0, its group is taken from here, so a figure goes back to the standing motion of the group it last stood in.
Checked live: +0 = [actor+58], +4 = actor + 60, +2f4 = person of the actor for all 58 players of four images; +94 = [model+34] where the motion is its own. Time runs (3, 57, 20, 122, 18 pictures), speeds 1.0, orders 1, 8, 1d, 19 (hex).

## 7a. Mover part

[[37fe88]+3c]: table 155a50 at +4; +20 = one pointer for each actor index (movers).
[[37fe88]+44]: table 155e80 at +4; +1c0 = one pointer for each actor index (bodies).

| offset | type | meaning | written by | read by |
|---|---|---|---|---|
| +4 | ptr | table 155a50 | - | ActorPart_Add |
| +20 | ptr x c4 | movers by actor index | MoverPart_OnModel, MoverPart_OnCopy, MoverPart_Forget, MoverPart_OnDelete | Actor_Mover, MoverPart_Update, MoverPart_Destruct |

Head of every part in these lists: +4 table, +8 to +1b list entry (+8 its own table, +c the one before, +10 the one after, +18 its list), +1c the list of parts it stands in, 0 = none.

### 7b. Mover: [[[37fe88]+3c] + 20 + 4 * index]

Size 1f0. The first words are a vector, not a table: only a swing, an arc or a push sets them when it starts (a route and a curve do not), before that old memory shows (even the address of a table). Constructor Mover_Construct.

| offset | type | meaning | written by | read by |
|---|---|---|---|---|
| +0 | vec | way made by the running movement | Mover_StartSwing, Mover_StartArc, Mover_StartArcTo, Mover_StartPush, Mover_Update | Mover_Update |
| +10 | ptr | actor | Mover_Construct, Mover_Reset | Mover_BeginTurn, Mover_Follow |
| +14 | u16 | kind of movement: 0 none, 1 route, 2 curve, 3 swing, 4 arc, 5 push, 6 arc to a point | Mover_StartRoute, Mover_StartCurve, Mover_StartSwing, Mover_StartArc, Mover_StartArcTo, Mover_StartPush, Mover_Hold | Mover_Update, Mover_Hold |
| +16 | u16 | set to 0 when a curve, swing or arc starts and when all is cleared; nobody reads it | Mover_StartSwing, Mover_StartArc, Mover_StartArcTo, Mover_Clear | - |
| +18 | ptr | route | Mover_MakeRoute, Mover_Clear | Mover_AngleTo, Mover_Hold |
| +1c | bits | of the route: 0 measured without height, 1 he does not turn, 2 speed from the points instead of the motion, 3 also tilts up and down | Mover_MakeRoute, Mover_Clear | Mover_BeginTurn, Mover_MeasureRoute |
| +1d | bits | 6 the route is its own and is freed with it, 7 held | Mover_Hold, Mover_MakeRoute | Mover_Hold, Mover_Clear |
| +1e | s16 | point it walks to, -1 = none | Mover_Hold, Mover_StartRoute | Mover_WalkRoute, Mover_AngleTo |
| +20 | s16 | last point that is filled in, -1 = none | Mover_SetPoint, Mover_Clear | Mover_WalkRoute, Mover_StartRoute |
| +22 | u16 | how many points | Mover_MakeRoute, Mover_Clear | Mover_MeasureRoute, Mover_SetPoint |
| +24 | float | length of the route | Mover_MeasureRoute, Mover_Clear | Mover_MeasureRoute, Mover_Percent |
| +28 | float | distance left to the point it walks to | Mover_WalkRoute, Mover_StartRoute | Mover_WalkRoute, Mover_Percent |
| +2c | float | time for the last bit up to the last point, in 1/60 s | Mover_WalkRoute, Mover_Reset | Mover_WalkRoute |
| +30 | ptr | function called at each point reached (actor, number), 0 = none. No code was found that sets one | Mover_Reset (0) | Mover_WalkRoute |
| +34 | ptr | curve of the turn on the way (18 bytes, table 1553e0) | Mover_StartRoute | Mover_WalkRoute, Mover_BeginTurn |
| +38 | float | length of the way of the whole round (not per 1/60 s) in which the turn began; when the way of a round has become longer than that by 4 or more for each 1/60 s of the round, the turn begins anew | Mover_BeginTurn | Mover_WalkRoute |
| +3c | ptr | curve | Mover_StartCurve, Mover_Clear | Mover_Update, Mover_StartCurve, Mover_Clear |
| +40 | float | time since the curve is over, 1/60 s; at 120 (decimal, 2 seconds) it gives up, sooner when he is nearer than 2 to the end | Mover_Update, Mover_StartCurve | Mover_Update |
| +44 | ptr | swing | Mover_StartSwing, Mover_Hold, Mover_Clear | Mover_Update, Mover_Hold, Mover_Clear |
| +48 | ptr | arc | Mover_Hold, Mover_StartArc | Mover_Update, Mover_Hold, Mover_Clear |
| +4c | ptr | push | Mover_Hold, Mover_StartPush | Mover_Update, Mover_Hold, Mover_StartPush |
| +50 | ptr | change of depth | Mover_StartDepth, Mover_Clear | Mover_Update, Mover_StartDepth, Mover_Clear |
| +60-107 | a8 | follow block, same class as at camera lead +40: +0 person, +2 copy, +4 and +5 bits, +8 actor, +c time left, +10 place, +20 offset, +30 direction now, +40 turn, +50 matrix, +90 name of the part, +a0 curve of the offset, +a4 curve of the turn | Mover_Follow, Follow_FindMatrix | Follow_Update, Follow_FindMatrix |
| +110 | vec | where he hangs, seen from the one he follows; its length is the distance | Grab_Begin, Grab_Update, Mover_ClearFollow | Mover_UpdateFollow |
| +120 | vec | speed of kind 3 | Mover_UpdateFollow, Mover_ClearFollow (0) | Mover_UpdateFollow |
| +130 | float | greatest angle to the side: 0 = always exactly at his place, pi = free | Mover_ClearFollow, Grab_Begin (0) | Mover_UpdateFollow |
| +134 | float | the same up and down | Mover_ClearFollow, Grab_Begin (0) | Mover_UpdateFollow |
| +138-143 | float x 3 | pull of kinds 3 and 4: now, wanted, change per 1/60 s (below 0 = at once); glides only upwards, a smaller wanted value is taken at once; starts with 0.05, 0.05, -1 | Mover_ClearFollow | Mover_UpdateFollow |
| +144-14f | float x 3 | the same for the braking of kind 3; starts with 0.1, 0.1, -1 | Mover_ClearFollow | Mover_UpdateFollow |
| +150 | u8 | kind of following: 0 none, 1 fixed distance, 2 at most the distance, 3 with a spring, 4 a part of the way each picture | Mover_SetFollowKind, Mover_Reset | Mover_UpdateFollow |
| +151 | s8 | by how much his place in the order of the actors was moved, to put it back | Mover_Follow, Mover_SetFollowKind | Mover_SetFollowKind |
| +152 | u8 | 1 = the way of his own motion counts too while following (script command 2a, way 4) | Cmd2a_Walk (1), Grab_Begin (0), Steps_Update (0), Mover_ClearFollow (0) | Mover_UpdateFollow |
| +160 | ptr | actor: first word of the built-in throw block, which reaches from here to the end; the guides count from here ("+7c weight" = mover +1dc) | Throw_Init | Throw_Begin, Throw_CountPictures |
| +170 | vec | way of the flight in this round | Throw_Step, Throw_Clear | Mover_ApplyThrow |
| +180 | vec | speed set for the next throw, copied to +1b0 when it begins | Throw_Set, Throw_SetWay | Throw_Begin, Throw_SetWay |
| +18c | u8 | piece of ground he stood on at the start, for working the flight out; lies in the fourth number of the vec +180 | Throw_Begin | Throw_CountPictures |
| +190 | float x 4 | angles and strength given. Throw_Set: up, turn, 0, speed; Throw_SetWay: 0, own turn, 0, then 1 (way seen from him) or -1. Nobody reads them | Throw_Set, Throw_SetWay | - |
| +1a0 | vec | way flown since the start, begins at 0 | Throw_Step, Throw_Begin | Throw_Step |
| +1b0 | vec | speed now; y below 0 = up | Throw_Begin, Throw_Step | Throw_Step, Throw_MotionSpeed |
| +1c0 | float | part of a picture left over | Throw_Step, Throw_Begin | Throw_Step |
| +1c4 | float x 4 | length of the parts of the motion: rising, falling, bouncing up, bouncing down, -1 = not known | Throw_Begin, Throw_Clear | Throw_MotionSpeed |
| +1d4 | float | time for being let down, as the script gives it; Throw_MotionSpeed makes the speed +1d8 out of it | Cmda0_ActorOrder | Throw_MotionSpeed |
| +1d8 | float | speed of being let down, per 1/60 s: 3, or less when the time +1d4 is long (height / (time / 1.5)) | Throw_MotionSpeed | Throw_Step |
| +1dc | float | weight, 1 at first, 0 = cannot be thrown, only falls; fighters: from table 3f3410 | Throw_Init, Fighter_MindStart | Throw_Set |
| +1e0 | float | drag, 1 at first; fighters: from the same table | Throw_Init, Fighter_MindStart | Throw_Slow |
| +1e4 | u8 | state: 0 stands, 1 begins to fall off an edge, 2 rises, 3 falls, 4 bounces up, 5 bounces down, a and b held, c let down | Throw_SetState, Throw_Clear | Throw_Step, Throw_Update |
| +1e5 | bits | 0 has landed in this round, 1 bounces when it lands, 2 the same as set for the next throw, 3 a throw waits for its start, 4 the throw does not come (weight 0), 5 the flight stands still | Throw_Begin, Throw_Set | Throw_Update, Throw_Step |

Used, but nobody reads it: +16.
Checked live: +10 = the actor for all 57 movers of four images. Weight and drag: 1.0 and 1.0 for Jack, 1.1 and 0.98 for person 2, 0.9 and 1.02 for person 3. In Ee1 mover 7 has kind 1, a route with one point and 9504.55 left to it; movers 7-12 have throw state b (held). Kinds 2-6 and the other throw states: from the code only.

### 7c. Body: [[[37fe88]+44] + 1c0 + 4 * index]

Size 110. No table. Step: Body_Update (2a2d70), in fights Body_StepFight, else Body_StepRoom (docs/walking.md).

| offset | type | meaning | written by | read by |
|---|---|---|---|---|
| +0 | ptr | actor | - | Body_Middle, Body_ReadShape |
| +4 | bits | what the body does (docs/walking.md); scripts switch bits with 26, 27 | Cmd26_Attach, Cmd27_Detach | Actor_BodyBits, BattleScript_IsPlaceFree |
| +8 | bits | kept copy of the bits while it hangs on something | Cmd26_Attach, Body_SetBits | Cmd26_Attach, Cmd27_Detach |
| +c | ptr | its shape, 1c bytes, its own: +0, +8 middle, +4 height, +c radius, +10, +14 half sides, +18 kind (0 rectangle, 1 circle) | Body_ReadShape | Blaze_PlaceFlames, Body_Middle |
| +10-13 | u8 x 4 | ground it stands on, copied from the ground piece: +10 bits for walking (80 hex = closed; 40 = closed too for those with bit 5 of +c of the actor), +11 kind, +12 door, +13 number of the piece | Body_StepRoom, Body_StepFight, Room_Start | ActorValue_Ground0, ActorValue_Ground1 |
| +14-16 | u8 x 3 | numbers of the three events of the ground piece; Body_StartEvents starts their scripts when bit 3 (value 8) of +4 is set | Body_StepRoom, Body_StepFight, Room_Start | Body_StartEvents, ActorValue_Event0 |
| +18 | u32 | camera area (lower 3 bytes); top byte: number of its piece | Body_StepRoom, Body_StepFight, Room_Start | ActorValue_CameraArea, Rails_Update |
| +1c | u32 | always 0: place in the answer about the ground that nobody fills | Body_StepRoom, Body_StepFight | - |
| +20 | bits | what was found at this place: 0 ground, 1 events, 2 camera area, 3 zone | Body_StepRoom, Body_StepFight | - |
| +24-2f | float x 3 | always 0: place in the answer that nobody fills | Body_StepRoom, Body_StepFight | - |
| +30 | vec | direction the ground faces; 0, -1, 0 = level (y below 0 is up) | Body_StepRoom, Body_StepFight, Room_Start | Person_WalkOnStairs, Steps_Update |
| +40 | vec | way really made in the last step, per 1/60 s (not per picture: it is divided by the time of the round, 37f330) | Body_StepRoom, Body_StepFight | Ailment_HoldStill, Jack_CountRun |
| +50 | vec | turn (three angles) it had in the last step | Body_StepRoom, Body_StepFight | Body_StepRoom, Body_NoteMiddle |
| +60 | float | greatest step DOWN he follows, 100 (decimal), in rooms per 1/60 s, in fights per round; when the ground lies further below he begins to fall. Upwards he follows any height. 0 = none while he flies | Room_Start, Throw_Begin, Throw_SetState | Body_StepRoom, Throw_Update |
| +64 | float | height of the ground under it; -10000000 = none: it never stood, or its bits say that it does not use the ground | Body_StepRoom, Body_StepFight, Body_NewAt, Actor_ForgetGround | Steps_SurfaceHeight, Steps_Update |
| +68 | bits | 0 the next step takes the ground at any height (one time), 1 touched the leader since the last round (set only at the other one, never at the leader), 2 he hangs on something: the bits are kept at +8, 3 met a wall, whether he slid along it or stopped (only fights), 4 blows do not throw him: while he stands still others do not push him (only fights, set by Touch_Update) | Room_Start, Cmd26_Attach, Body_StepRoom, Body_StepFight, Body_ListAll | Body_SetBits, ActorValue_Touched |
| +104 | float | radius in fights | Body_ReadShape, LinkGuard_Leave | Fight_PushCircles, Fight_TouchesCircles |

Nobody reads +1c, +20, +24-2f in the body.
Only in fights, two good places to go back to: +70 place, +80 to +af ground (as +10 to +3f), +b0 height; the second: +c0, +d0 to +ff, +100.
Checked live: +0 = the actor for all 57 bodies of four images; +60 = 100.0; +64 = height of the actor's place; radius 32 (hex) for Jack, 37 for 2, 28 for 3, 3c for 44, 5f for the ogre.

## 8a. Fighter

[[[37f85c] + 14] + 20 + 4 * actor index], when the module entry at 37f854 has number 4. Size bc. Its table 15e468 stands at +b8, not at the start. Set up by Fighter_Init (2038a8e0), parts by Fighter_SetPart (203a4650).

| offset | type | meaning | written by | read by |
|---|---|---|---|---|
| +0 | u32 | person | Fighter_Init | - |
| +4 | u32 | copy | Fighter_Init | - |
| +8 | u16 | place in the fight (96-99 = 150-153 decimal: party; a0 on: enemies) | Ailment_Begin, Fighter_Init | Fighter_BodyForget, Figure_PlaceAt |
| +a | s16 | number of its battle script: 0 = the usual one (1), -2 = none | Fighter_Init, Fighter_CreateHelper | ScriptBrain_BeginLead |
| +c | u16 | copied from the fight's list, nobody reads it | Fighter_Init | - |
| +e | u8 | which model of the person, 0 = the usual one | Fighter_Init, Fighter_CreateHelper | Figure_ChooseFiles |
| +f | u8 | copied from the fight's list, nobody reads it | Fighter_Init | - |
| +10 | bits | 0-3 side: 0 party, f nobody's; 4-7 leader | Fighter_Init | BattleScripts_Get, Fighter_AddFriendship |
| +11 | bits | 0-3 ailment it brings along, 0 and f = none; 4-7 which set of motions | Fighter_Init | Fighter_BodyStart, Figure_ChooseFiles |
| +12 | bits | 0-4 which of the creatures with this number (values and name), 5 is not set up with the others, 6 changes the two motion sets round, 7 cannot be hurt: loses no HP | Fighter_Init | Fighters_KeepBit12Filter, Figure_ChooseFiles |
| +13 | bits | 0 its voices are loaded (read in the order for the fight, not here), 1 its blows never miss by chance, 2 the fight has no consequences for this person: HP, gauge, ailment and affection are kept aside, he begins with full HP, no ailment and a gauge of 50 (decimal); not for creatures, 3 HP filled up at the start | Fighter_Init | Fight_WorkOutHit, Fighter_BodyStart |
| +14-a3 | 18 x 6 | six lists of parts; the part in use is the last word of each: +28 brain, +40 figure, +58 mind, +70 body, +88 movement, +a0 touch | Fighter_BodyForget, Grab_Begin | AiMoves_Build, Ailment_Possible |
| +a4 | ptr | actor | Fighter_Init | BattleCamera_TowardsEnemy, BattleScript_DirectionTo |
| +a8 | ptr | the fighter it belongs to, for helpers and missiles; 0 = nobody | Fighter_CreateHelper | Fight_WorkOutHit, LastHit_Note |
| +ac | s16 | place in the party 0-3, -1 = none | Fighter_Init | Fighter_AddFriendship |
| +ae | bits | 0 comes from the fight's list (helpers do not), 1 is a helper, 2 defeat is over, 3 in a link: passes through its own side, 4 led by the arrow link: does not slide on walls, 5 effects given out, 6 its figure could not be loaded: Fighter_ReadyStep answers ff and it is not counted, 7 its actor stays when the fighter goes | Fight_MakeFighters, Fighter_CreateHelper, Fighter_Setup, Defeat_Update, Fighter_MotionChanged, Fighters_Remove | BattleScripts_Get, Fighter_AddFriendship, Fighter_ReadyStep |
| +af | bits | bit 0: its parts are not exchanged any more (the fight is over); bit 1: new, still to be set up (cleared when that is done) | Fight_Over, Fighter_Destruct, Fighter_Update | Fighter_CreateHelper, Fight_MakeFighters, Fighter_Update |
| +b0 | ptr | notes on how it fights, for lessons and tests, made only for the fighter the player leads; 0 = none. +0 bits: 0 lost HP, 1 a combo hit nobody, 2 a volty blow hit nobody, 3 began a volty blast, 4 made a volty blow, 5 was the target of a volty blast; +1 how often it broke a guard, +2 hits right after a just guard, +3 hits of the combo in a row, +4 the most of them, +8 bits of the attacks used | Fighter_FightNotes | EndByRule_Test, Fighter_TakeHit, Fighter_MotionChanged |
| +b4 | ptr | second note block, 0 = none: bit 0 = it hit its target while its order names somebody else | Fighter_OrderNotes | TargetOrder_Doubt, Fighter_TakeHit |

Nobody reads +c and +f: the only half-word load at +c and byte load at +f that have to do with fighters are those in Fighter_Init from the record of the fight's list.

### 8b. Head of every fighter part

| offset | type | meaning | written by | read by |
|---|---|---|---|---|
| +0 | ptr | table | - | - |
| +4 | ptr | link of its list | - | - |
| +8 | ptr | link of its list | - | - |
| +c | ptr | fighter | Fighter_SetPart | all parts |
| +10 | u32 | kind (table below) | Fighter_SetPart | Fighters_KeepBrainFilter |
| +14 | u32 | second kind | Fighter_SetPart | - |
| +18 | u8 | 1 = finished, will be taken away | - | Fighter_Update |

Other offsets of this block were not listed by the program search.
Kinds. Lead: 101 player's pad (table 15f000, 70), 102 battle script (15eef0, 28), 103 runs away (15ee10, 30), 104 member of a link (30). Figure: 201 (15f0e0, 30). Mind: 301 (15e960, 330). Body: 401 (15f680, cc), 402 (60, for things). Movement: 501 (15f1d0, b0), 502 (b0). Touch: 601 (15ed70, 70), 602 (70). 100, 300, 600: base classes (15ee80, 15eb40, 15edc0). docs/fighter.md.
The mind is 301, the body 401, 601 is touch. Live in Cj1: all five fighters have 201, 301, 401, 501, 601 in that order; Jack leads with 101, the others with 102.

### 8c. Mind: [fighter + 58]

Size 330. Table 15e960. Constructor Fighter_MindConstruct. +1c to +6b is a built-in motion part (Motion_Construct 203933a0); functions of that part count from +1c.

| offset | type | meaning | written by | read by |
|---|---|---|---|---|
| +1c | ptr | motion part: fighter | Fighter_MindJoin | Fighter_HasMotion, Motion_Current |
| +20 | u32 | orders left in the player (copy of its +36c); when the count falls, the wish that comes next (+2a) is the running one | Motion_UpdateFight, Motion_StandNow, Motion_Reset, Motion_Freeze, Motion_Begin | Motion_UpdateFight |
| +24 | u32 | bits handed over with every motion, 6 at the start; bit 1: its way moves the actor | Motion_Construct, Motion_SetWay | all functions that begin a motion |
| +28 | u8 | set of motions; copied to the player +370 | Motion_Flinch, Fighter_MotionChanged | Motion_UpdateFight, Fighter_HasMotion |
| +29 | u8 | wish that runs (column of table 3f1d20; the row is the new wish) | Motion_UpdateFight | Motion_MayBegin, Fighter_CanChain, Fighter_State |
| +2a | u8 | wish of the order that comes next, ff = none | Motion_Defeated, Motion_Flinch | Motion_UpdateFight |
| +2b | u8 | wish that has just begun, ff = none; no lower one may take its place in this round | Motion_Defeated, Motion_Flinch | Motion_UpdateFight, Motion_MayBegin |
| +2c | u8 | wish that counts as running for Motion_MayBegin in place of +29, ff = none: d or f while somebody other than the player's own fighter stands up again after a broken guard or a flight | Fighter_MotionChanged, Fighter_MindUpdate | Motion_MayBegin |
| +2d | u8 | which of the two falls it made (0 or 1), so that lying and standing up fit; ff = none | Motion_FallDown | Motion_StandUp |
| +2e | u8 | 1 = stand still when this motion has ended: after a fall when there is no motion for lying | Motion_FallDown, Motion_StandUp, Motion_Reset | Motion_UpdateFight, Fighter_State, Motion_StandUp |
| +2f | bits | reasons to stand still, 0 = free | Motion_Freeze, Motion_Unfreeze | Motion_MayBegin, Motion_UpdateFight, Motion_Unfreeze |
| +30 | u8 | 1 = has just been freed: the next motion glides in for 8 pictures | Motion_Unfreeze, Motion_Reset | Motion_BlendTime |
| +34 | float | time left until the present motion is started again from its beginning | Motion_Fly, Motion_UpdateFight, Motion_StandNow | Motion_UpdateFight |
| +38 | float | glide into the motion that follows after flying | Motion_Fly | Motion_BlendTime |
| +3c | float | speed of attacks and of preparing and letting go a big spell, 1 = normal; no other motion takes it | method 75, Mind_SetMotionSpeed | Motion_Attack, Motion_PrepareSpell, Motion_BigSpell |
| +40 | float | value of the curve `BustupBase` when the motion was frozen, plus 0.01 | Motion_Freeze | method 52, Mind_FrozenBustMark |
| +44 | u8 | 1 = changes of motion without a time of their own take 8 pictures instead of 0 | method 74, Mind_SetSlowStand | Motion_BlendTime |
| +45 | u8 | 1 = the motions were set back in this round: no wish may begin until the next round | Motion_Reset, Motion_UpdateFight (0) | Motion_MayBegin, Fighter_UseItem |
| +46 | u8 | 1 = stand at once, without waiting for the end of the running motion; when no other time holds the change then takes 8 pictures if a motion runs, else 0. 1 when made | Motion_Construct (1), Motion_UpdateFight (0) | Motion_UpdateFight, Motion_BlendTime |
| +47 | u8 | 1 = a motion was begun | Motion_Begin | Motion_UpdateFight |
| +48 | u8 | wish that waits: 0 none, 1 stand, 2 walk | Motion_NoteWish, Motion_StandNow | Motion_UpdateFight |
| +49 | u8 | its set. Walk: 0 usual, 1 blaze, 2 confused, 3 cursed; stand: 1 poisoned or cursed | Motion_NoteWish | Motion_UpdateFight |
| +4c | float | its speed | Motion_NoteWish | Motion_UpdateFight |
| +50 | u32 | its bits | Motion_NoteWish | Motion_UpdateFight |
| +54-6b | - | its own table of motions (tables 156240, 15e8b0 at +60; FightMotionTable). Motion_Current gives its address when no motion is there. +68 = this mind, first word of the combo part | Fighter_MindDestruct (only puts the tables back) | Fighter_CanBreakOff, Motion_Walk |
| +6c | u8 | blows of the combo made so far | Fighter_MotionChanged | Fighter_AttackCount, Fighter_CanChain |
| +6d | u8 | the next blow is asked for | Fighter_Act, Fighter_MotionChanged, Fighter_StopCombo | Fighter_CanChain, Fighter_NextInCombo |
| +6e | u8 | the next blow may be asked for; opened by the motion for the player's own fighter, for all others from the start of each blow | Fighter_OpenCombo, Fighter_MotionChanged, Fighter_NextInCombo | Fighter_CanChain |
| +6f | u8 | 1 = the next blow asked for is the volty blow (attack 10 decimal) | Fighter_Act, Fighter_MotionChanged, Fighter_StopCombo | Combo_NextAttack |
| +70 | u8 | no more blows | Fighter_StopCombo | Fighter_CanChain |
| +74 | ptr | hold: fighter | Grab_Begin, Fighter_MindJoin | Grab_Begin |
| +78 | ptr | hold: whom it holds, 0 = nobody | Grab_Begin, Grab_End | Fighter_IsHolding, Fighter_IgnoresHit |
| +7c | float | hold: time left, 1/60 s: 120 (decimal), or 30 when the held one is led by the pad; his shaking shortens it | Grab_Begin | Grab_Update |
| +80 | ptr | hold: path on which the held one is drawn to his place; given back with its method 21, 0 = none | Grab_Begin | Grab_Update, Grab_End, FighterHold_Destruct |
| +84 | float | hold: time on that path | Grab_Begin, Grab_Update | Grab_Update |
| +88 | u8 | hold: 1 = mark 2 of the actor is to be put back in the next round | Grab_Begin, Grab_Update | Grab_Update |
| +8c | ptr | hold: table 15e8c8 of this part, which begins at +74 | - | - |
| +90 | ptr | defeat: fighter, 0 before | Fighter_Kill, Fighter_LoseHpAndFall | Defeat_Update |
| +94 | u8 | defeat: step: 1 lies down, 2 waits, 3 fades out, 4 gone (the player's own fighter goes from 2 to 4) | Defeat_Update, Fighter_Kill | Defeat_Update, Fighter_IsGone, Fighter_Kill |
| +98 | float | defeat: time left | Defeat_Update, Fighter_Kill, Fighter_TakeHit, Fighter_LoseHpAndFall | Defeat_Update |
| +9c-18b | 8 x 1e | attacks that cannot hit it again: +0 float time left, +4 who | Fight_WorkOutHit, HitMemory_Set, HitMemory_Update | Fighter_IgnoresHit, HitMemory_Has |
| +18c | u32 | how many of them | HitMemory_Set, HitMemory_Update | HitMemory_Has, HitMemory_Set |
| +190 | u32 | hits in a row. The number before the hit, 0-6, chooses the times of the flying motion (table 3f3200); from 7 on a hit does not make it fly | Fighter_TakeHit, Fighter_MindUpdate (0) | Fighter_TakeHit, Fighter_ChainCount |
| +194 | float | time left for the row, 1/60 s, 75 (decimal) after each hit | Fighter_TakeHit | Fighter_MindUpdate |
| +198 | u32 | guarded hits in a row | Fighter_TakeHit, Fighter_MotionChanged (0) | Fighter_GuardCount |
| +19c | float | time left for that row | Fighter_TakeHit, Fighter_MotionChanged (0) | Fighter_MindUpdate |
| +1a0 | u32 | hits in a row while flying; they make the next throw weaker: strength x 0.9, 0.7, 0.6, 0.5, 0.4 after 0 to 4 hits, then none | Fighter_TakeHit | Fighter_TakeHit, Mind_AirHitCount |
| +1a4 | float | time left, no end while flying (largest float, set by Fighter_TakeHit); Fighter_MindUpdate counts it and sets it and +1a0 to 0 when it does not fly | - | - |
| +1a8-267 | 4 x 18, 4 x 18 | those hit with effect 20, death at once: first 24 fighters (+1a8 to +207), then their 24 attack values (+208 to +267); rolled when the combo ends | Fighter_DeathHits, LargestByKey_Put | Fighter_DeathHits, LargestByKey_Put, Fighter_MindForget |
| +268 | u8 | glow, fade out: 0 none, 1 waits, 2 runs | Glow_Start, Glow_Update | Glow_Start, Glow_Update, Fighter_GlowByte |
| +269 | u8 | glow, flash: the same three states | Glow_Start, Glow_Update | Glow_Start, Glow_Update |
| +26a | u8 | glow, fade in: the same three states | Glow_Start, Glow_Update | Glow_Start, Glow_Update |
| +26b | u8 | glow: step of the change that runs | Glow_Update | Glow_Update |
| +26c | float | glow: time left of the flash | Glow_Update | Glow_Update |
| +270 | ptr | glow: fighter | Fighter_MindJoin | Glow_Colour, Glow_Fade, Glow_FadeAlpha, Glow_IsRunning |
| +274 | ptr | the command earthquake at work (table 15e920), 0 = none; no other command meanwhile | Fighter_CommandWorks | Fighter_CanCommand, Fighter_MindUpdate, Fighter_MindDestruct |
| +278 | ptr | link object | Fighter_SetLink | Fighter_BigSpell, Fighter_Link |
| +27c | ptr | picture of the full gauge (table 15e760), only for fighters that are not on side 0 (the party) | Fighter_MindUpdate | Fighter_MindUpdate, Fighter_MindDestruct |
| +280 | u8 | step of the set-up: 2 joined, 4 = ready | Fighter_MindJoin, Fighter_MindStart | Mind_ReadyStep |
| +281 | u8 | state: the value of table 3f1ec0 at the wish that runs (not its row); only f (a big spell goes off) becomes 11 hex when it is a miracle (+2d3 = 1) | Fighter_MotionChanged | Fighter_State |
| +282 | u8 | state before, for all but the player's own fighter: Fighter_State still gives it after a flight or a broken guard while the standing motion glides in; 0 = none | Fighter_MotionChanged, Fighter_MindUpdate (0) | Fighter_State |
| +283 | u8 | planned action: step (1 walk, 2 turn, 3 do it) | Fighter_Act, Fighter_MindUpdate, Fighter_DropAction, Fighter_MotionChanged | Fighter_MindUpdate, Fighter_BeginDodge, Fighter_DropAction |
| +284 | u8 | planned action: number of the attack | Fighter_Act, Fighter_NextInCombo | Fighter_MindUpdate, Fighter_MotionChanged |
| +288 | ptr | planned action: on whom | Fighter_Act, Fighter_BigSpell, Fighter_UseItem, Fighter_BeginDodge | Fighter_ItemTarget, Fighter_NextInCombo |
| +28c | float | time during which it keeps turning to +288, 1/60 s: largest float = until it faces him, -1 = the turning ends in this round, 0 = none | Fighter_Act, Fighter_MindUpdate, Fighter_DropAction, Fighter_MotionChanged | Fighter_MindUpdate |
| +290 | float | planned action: how long without a break it has had to go round somebody while walking, 1/60 s; at 180 (decimal) the action is given up. Not for the player's own fighter | Fighter_Act, Fighter_BigSpell, Fighter_MindUpdate | Fighter_MindUpdate |
| +294 | ptr | whom it faces | Fighter_FaceFighter, Fighter_StopFacing | Mind_TurnToTarget |
| +298 | float | angle it turns to | Fighter_FaceFighter | Mind_TurnToTarget |
| +29c | u8 | turning: 0 none, 1 = turns, 2 = waits until it may turn again | Fighter_FaceFighter, Fighter_StopFacing, Fighter_MindUpdate | Fighter_MindUpdate |
| +29d | u8 | volty blow: ff = ordered, 1 = runs (its gauge has been paid), 0 = ordinary attack | Fighter_BeginAttack, Fighter_MotionChanged | Fighter_MotionChanged |
| +29e | u8 | 1 = the planned or begun attack is the volty blow (attack 10 decimal) | Fighter_Act, Fighter_DropAction | Fighter_BeginAttack, Fighter_MindUpdate |
| +2a0 | float | time left after a hit it guarded, 1/60 s, 45 (decimal): an attack begun meanwhile is a just guard | Fighter_TakeHit | Fighter_JustGuard |
| +2a4 | float | time left: every hit passes through; 30 (decimal) after a just guard | Fighter_JustGuard | Fighter_IgnoresHit |
| +2a8 | float | time left in which its attack counts as begun right after a guarded hit: set to 60 when it attacks while +2a0 runs; cleared at the end of every attack, also between two blows of a combo, and as soon as the first hit after the guard has been counted | Fighter_JustGuard, Mind_EndJustGuard | Fighter_IsJustGuard |
| +2ac | float | time left: hits pass through, 20 (decimal) after standing up, only for the fighter the player leads | Fighter_MotionChanged | Fighter_IgnoresHit |
| +2b0 | float | only for fighters that are not on side 0 (the party): time left after the gauge has become full, 1/60 s, 300 (decimal); while it runs an attack cannot be broken off for a volty blast. 0 when the gauge is no longer full | Fighter_MindUpdate | Fighter_CanBreakOff, Fighter_MindUpdate |
| +2b4 | float | time it has been lying, 1/60 s | Fighter_MindUpdate, Fighter_MotionChanged (0) | method 51, Mind_LyingTime |
| +2b8 | float | direction of the fall | Fighter_TakeHit, Fighter_Fly, Fighter_LoseHpAndFall | Fighter_LoseHpAndFall |
| +2bc | float | steepest angle at which it walks (value +10 of the figure) as it is usually: given back in states 1, 2 and 5, in all others the figure gets the largest float | Fighter_MindStart | Fighter_MotionChanged |
| +2c0 | bits | any bit = ordinary hits pass through: 0 set by a motion (order a0, 0c), 1 runs away, 2 comes back to life, 3 leaps in a link | Fighter_SetUntouchable, Fighter_SetFleeing, Fighter_BeginReturn, Fighter_SetLeaping | Fighter_IgnoresHit, Fighter_SetUntouchable |
| +2c1 | u8 | 1 = a hit neither throws it nor knocks it down, it falls only when defeated: weight 0 in table 3f3410 | Fighter_MindStart | Mind_OnlyFalls |
| +2c2 | u8 | thrown down | Mind_SetThrownDown, Fighter_LoseHpAndFall, Fighter_StandUp | Mind_IsThrownDown |
| +2c3 | u8 | this attack has already made a critical hit; 0 again at every change of motion | Fighter_NoteCritical, Fighter_MotionChanged (0) | Fighter_HadCritical |
| +2c4 | u8 | set at the leader of a link who walks while the player holds the cross button; when he then guards he turns to his target first, and it is 0 again | Fighter_MindUpdate, Fighter_MotionChanged (0) | Fighter_MindUpdate, Fighter_MotionChanged |
| +2c5 | u8 | 2 = the wish to guard is only noted; counts down every round, and Fighter_State says guarding meanwhile | Fighter_Guard, Fighter_MindUpdate | Fighter_State, Fighter_TakeHit |
| +2c6 | u8 | a hit was guarded while the guard was only noted (+2c5): the next guard begins at once, without a glide | Fighter_TakeHit | Fighter_Guard |
| +2c7 | u8 | 1 = a guard was asked for in this round | Fighter_Guard, Fighter_MindUpdate (0) | Fighter_MindUpdate |
| +2c8 | u8 | link: how it goes to an attack: 0 walks up, 1 only turns, 2 strikes where it stands | Mind_SetApproach | Fighter_Act, Fighter_BigSpell |
| +2c9 | u8 | link: attacks and big spells switched off; the wish is noted at +2ce | Mind_SetAttacksOff | Fighter_Act, Fighter_BigSpell |
| +2ca | u8 | link: no further blow of a combo; the wish is noted at +2ce | Mind_SetCombosOff | Fighter_Act |
| +2cb | u8 | link: guard switched off | Mind_SetGuardOff | Fighter_CanGuard |
| +2cc | u8 | is in a link that has begun its work | Mind_SetInLink | Mind_IsInLink |
| +2cd | u8 | belongs to a link, from its beginning on, also while the members still gather | Mind_SetLinked (Mind_IsLinked reads it) | - |
| +2ce | u8 | was asked for something the link has switched off (+2c9, +2ca): 1 in this round, 2 in the next, then 0 | Fighter_Act, Fighter_BigSpell, Fighter_MindUpdate | Fighter_TriedAttack |
| +2cf | u8 | shouts: 1 = none, 2 = only the remarks 0-30 and 300-330 and a few signs | Mind_SetSilence | Mind_Silence |
| +2d0 | u8 | set of motions 0 or 1; changes with every rest | Fighter_MotionChanged | Fighter_MotionSet, Fighter_MotionChanged |
| +2d1 | u8 | comes back to life: step | Fighter_BeginReturn | Fighter_IsReviving |
| +2d2 | u8 | big spell: step, 1 walks up, 2 begins, 3 motion 13 runs, 4 the time counts, 5 gone off | Fighter_BigSpell, Fighter_DropAction | Fighter_BigSpell, Fighter_DropAction |
| +2d3 | u8 | big spell: 0 = big spell, 1 = miracle (made in the same way) | Fighter_BigSpell, Fighter_Miracle | Fighter_SpellLevel, Fighter_State |
| +2d4 | u8 | big spell: level | Fighter_BigSpell, Fighter_SetSpellLevel | Fighter_SpellLevel |
| +2d8 | float | big spell: time prepared, 1/60 s | Fighter_BigSpell, Fighter_MindUpdate | Fighter_SetSpellLevel, Fighter_MindUpdate |
| +2dc | float | big spell: time needed in all | Fighter_BigSpell, Fighter_Miracle, Fighter_SetSpellLevel | Fighter_SpellTime |
| +2e0 | u32 | how many miracles it has made (big spells are not counted); nobody reads it | Fighter_MotionChanged | - |
| +2e4 | float | time left until the next miracle, 1/60 s, 210 (decimal); a big spell neither sets it nor asks for it | Fighter_MotionChanged, Fighter_MindUpdate | Fighter_Miracle, Fighter_MiraclePauses |
| +2e8 | s32 | leader's command, -1 = none | Fighter_StartCommand, Fighter_EndCommand | Fighter_CanCommand, Fighter_IsCommanding |
| +2ec | ptr | command: on whom | Fighter_StartCommand, Fighter_EndCommand | Fighter_CommandWorks |
| +2f0 | ptr | command: about whom | Fighter_StartCommand, Fighter_EndCommand | Fighter_CommandWorks |
| +2f4 | s32 | number of the remark said with the command, -1 = none; kept only while the remark still waits to be heard, then -1; when the command ends before that, the remark is taken back | Fighter_StartCommand, Fighter_MindUpdate (-1) | Fighter_EndCommand |
| +2f8 | float | command: time until it works, 1/60 s: 120 (decimal), counted from the moment the remark begins to be heard | Fighter_StartCommand, Fighter_EndCommand | Fighter_MindUpdate |
| +2fc | u32 | thing used: number | Fighter_UseItem | Fighter_ItemInUse |
| +300 | u8 | thing used: way | Fighter_UseItem | Fighter_ItemWay, Fighter_MindUpdate |
| +301 | u8 | thing used: set of the motion; 1 = it is used at somebody else (kinds of thing 3 and 5, but not things with effect 7b hex); with way 3 it turns to him first | Fighter_UseItem | Fighter_MindUpdate |
| +302 | u8 | thing used: step: 1 turns, 2 begins, 3 runs | Fighter_UseItem, Fighter_MindUpdate, Fighter_MotionChanged, Fighter_DropAction | Fighter_MindUpdate, Fighter_Act, Fighter_BeginDodge |
| +304 | u16 | only way 4: person number of the thing that stands in the world; else 0 | Fighter_UseItem | Fighter_ItemNumbers |
| +306 | u16 | only way 4: which copy of that person (number of the copy, not a duplicate of +304) | Fighter_UseItem | Fighter_ItemNumbers |
| +308 | u8 | dodge: step: 1 turns, 2 runs | Fighter_BeginDodge, Fighter_DropAction | Fighter_BigSpell, Fighter_DropAction |
| +30c | float | time of the fight at which it last hit its own target | method 93, Fighter_NoteTargetHit | method 94, Fighter_HitTargetNow |
| +310 | u8 | what its hits show besides: 0 nothing, 1 figure fae (hex), 2 a second spark | Mind_SetLinkHitSign | Fighter_TakeHit, Mind_LinkHitSign |
| +320 | vec | place of the last blow | Touch_HitAll, Fighter_SetHitPlace | Fighter_TakeHit |

Nothing used is left without a meaning here.
All fields that were listed here as not understood (+2d, +26b to +26f, +29e, +2c5, +2c7, +2cd, +2ce, +301) now have their row above; +26c to +26f is one float.
Checked live (Cj1): +c = fighter, +1c = fighter for six minds (so the motion part is built in, not a pointer), +24 = 6, +60 = table 156240, +8c = table 15e8c8, +270 = fighter, +280 = 4, +281 = 1, 5, d, +2e8 = -1. +190 = 1 and 2 for the two ogres, the same as their hits taken (body +b4). In Al3 (fight over) all have state 13 (hex).

### 8d. Body: [fighter + 70]

Size cc. Table 15f680. Constructor Body_Construct2, set-up Fighter_BodySetUp (203b04a0), Fighter_BodyStart (203b00b0).

| offset | type | meaning | written by | read by |
|---|---|---|---|---|
| +1c | 18 | last hit it gave: +0 whom it hit, +4 not filled here, +8 damage (-1 none; set back at each attack), +c kind (1 guarded, 2 guard broken, 3 plain, 4 flew or fell, 5 defeated, kept only when he cannot begin to fall, else 4 is written over it), +10 time, +14 how many attacks it has begun | LastHit_NoteTarget, LastHit_BeginAttack, Fighter_BodyForget | Fighter_BodyForget, Body_LastDamage |
| +34 | 18 | last hit it took: +0 who hit, +4 his missile or helper, +8 damage, +c kind (as above), +10 time, +14 how many hits it has taken so far | LastHit_Note, Fighter_BodyForget | Fighter_BodyForget |
| +4c | w | the commands a companion knows, bit = 1 << command, from the file of attacks; Fighter_Order answers -2 for a command that is not in it; it is written through the pointer at +4 of the attack request (body + 4c), and method 84 (Fighter_FileHasWord4c) asks only the mark +50 | AttackRequest_Take | - |
| +50 | u8 | 1 = +4c was taken from the file | AttackRequest_Take | Fighter_FileHasWord4c |
| +54-58 | u8 x 5 | percent for the script question 24 (decimal; is it guarded?), usual 20 70 80 90 95 | Percents_SetUsual, Percents_Take | Fighter_GuardedPercent |
| +59-5c | u8 x 4 | percent for question 23 (does it hit?), usual 60 40 30 20 | Percents_SetUsual, Percents_Take | Fighter_HitPercent |
| +5d-60 | u8 x 4 | percent for question 22 (does it hit somebody who can guard?), usual 40 60 70 80 | Percents_SetUsual, Percents_Take | Fighter_HitPercentCanGuard |
| +61 | u8 | 1 = the percent values are filled in: from the file by Percents_Take, else with the usual ones by Percents_SetUsual | Percents_SetUsual, Percents_Take | Percents_SetUsual |
| +64 | 24 | attack notes, object 9, built in | - | - |
| +84 | u8 | step of the set-up: 2, 3, 4 = ready | Fighter_BodyStart | - |
| +88 | ptr | orders: two lists, without an end (+4) and with a time (+20); +1c = the order at hand, and in that order +14 number, +18 target | Fighter_BodySetUp | Fighter_BodyForget, Fighter_BodyUpdate |
| +8c | ptr | its values (STATS, 98 bytes) | Fighter_BodySetUp | Body_NameLength, Body_AbilityLevel |
| +90 | ptr | values of the one whose volty gauge it uses: its own at first, then on Jack's side those of the fighter the player leads, on the other sides those of the leader of its group | Fighter_BodySetUp, Fighter_ShareGauge, Fighter_JoinGauge | Fighter_AddGauge, Fighter_Gauge |
| +94 | ptr | target | Fighter_BodyForget, Fighter_SetTarget | Fighter_BodyForget, Fighter_SetTarget |
| +98 | ptr | ailment, 0 = none; how long it has lasted at +20 (1/60 s, counts up) | Fighter_StartAilment, Fighter_EndAilment | Fighter_ActiveAilment, Fighter_AilmentTime |
| +9c | ptr | set of attacks (table 15e378) | Fighter_LoadAttacks | Fighter_AttackSet, Fighter_FindAttack |
| +a0 | s32 | blow in use, -1 = none | Fighter_SetBlowInUse | Fighter_BlowInUse |
| +a4 | u8 | attack exchanged: the number whose motion plays | Fighter_ExchangeAttack | Fighter_FindAttack, Fighter_PlayedAttack |
| +a5 | u8 | attack exchanged: the number whose data count meanwhile | Fighter_ExchangeAttack | Fighter_FindAttack, Fighter_PlayedAttack |
| +a8 | u32 | hits given in this combo that were not guarded; 0 again when it ends | method 58, Body_SetHitsGiven | method 59, Body_HitsGiven |
| +ac | u32 | the same for hits that were guarded | method 60, Body_SetGuardedHitsGiven | method 61, Body_GuardedHitsGiven |
| +b0 | u8 | which hits taken are counted: 2 only those struck right after a just guard, 3 only volty blows, else all | method 62, Body_SetHitRule | method 63, Body_HitRule |
| +b4 | u32 | hits taken, by the rule at +b0 | method 64, Body_SetHitsTaken | method 65, Body_HitsTaken |
| +b8 | u32 | hits taken that were guarded | method 66, Body_SetGuardedHitsTaken | method 67, Body_GuardedHitsTaken |
| +bc | u16 x 5 | things already stolen, at most 5, noted at the thief, or at the player when an enemy robs him | Fighter_AddItem | Fighter_FirstItem, Fighter_TakeFirstItem |
| +c6 | u8 | how many | Fighter_AddItem, Fighter_TakeFirstItem | Fighter_AddItem, Fighter_TakeFirstItem |
| +c7 | u8 | was stolen from | Body_SetRobbed | Body_WasRobbed |
| +c8 | u8 | was in a link; for the learning of abilities | Fighter_NoteLinked | Fighter_WasLinked |
| +c9 | u8 | 1 = luck has just left it 1 HP; the next round shows the sign for it and sets it to 0 again, so it can happen more than once | Fighter_LoseHp, Fighter_BodyUpdate (0) | Fighter_BodyUpdate |
| +ca | u8 | hidden: cannot be a target | Fighter_SetHidden | Fighter_CanBeTarget |

Used, meaning only partly known: +4c, +50.
Checked live (Cj1): +64 = fighter (built in), +84 = 4, +94 = another fighter for the five looked at, +90 of 2, 3 and 44 = +8c of Jack; +34 of the ogres = the fighter 44 with damage 5 and the fighter 3 with damage e; percent rows 46 55 5a 5f 64 / 28 1e 14 0a / 32 3c 46 50 for Jack, set mark 1.

### 8e. Values block: [body + 8c]

Size 98. Table 15fd28 at +94, that of its base 15f498 at +58 (class FighterValues). Built by Stats_Init from the person's record and what is worn. docs/damage.md explains the use.

| offset | type | meaning | written by | read by |
|---|---|---|---|---|
| +0 | s16 | percent less damage: attacks without an element (no effect fills it) | FighterValues constructor (0) | Fighter_TakeHit |
| +2 | s16 | percent less damage: earth | EffectOf_ElementDefence_Apply | Fighter_TakeHit |
| +4 | s16 | percent less damage: water | EffectOf_ElementDefence_Apply | Fighter_TakeHit |
| +6 | s16 | percent less damage: fire | EffectOf_ElementDefence_Apply | Fighter_TakeHit |
| +8 | s16 | percent less damage: wind | EffectOf_ElementDefence_Apply | Fighter_TakeHit |
| +a | s16 | walks faster, percent; at most 50 counts, and the player's own person gets 20 when it is 0 | EffectOf_WalkSpeed_Apply | Motion_Walk, LinkMember_SpeedWithoutBonus |
| +c | s16 | spells ready sooner, by so many 1/60 s | EffectOf_SpellFaster_Apply | Spell_Time |
| +e | s16 | miracles ready sooner, by so many 1/60 s (a miracle takes 120) | EffectOf_MiracleFaster_Apply | Fighter_Miracle |
| +10 | s16 | gauge fills faster, percent; counts when he strikes and when he is struck (the latter only for those not on Jack's side) | EffectOf_GaugeGain_Apply | Fighter_TakeHit |
| +14 | float | his blows knock down more easily: 20 times this is added to the push of a blow that pushes at all | EffectOf_Knockdown_Apply | Fighter_TakeHit |
| +18-1b | u8 x 4 | extra practice points for each opponent defeated, by kind of weapon: one hand, two hands, axe, spear | EffectOf_WeaponSkill_Apply | Reward_CountPractice |
| +1c | s16 | percent chance to stay alive with 1 HP after a deadly hit | EffectOf_NineLives_Apply | Fighter_LoseHp |
| +1e | s16 | percent chance that who strikes him with a plain attack, not guarded, catches his ailment | EffectOf_BadCarrier_Apply | Fighter_TakeHit |
| +20 | s16 | percent chance that stealing from him fails | EffectOf_NoSteal_Apply | Effect_Start |
| +22 | s16 | percent chance that an attack that breaks a guard does not break his | EffectOf_GuardHolds_Apply | Fighter_TakeHit |
| +24 | s16 | percent chance that he is not knocked down | EffectOf_StandsFirm_Apply | Fighter_TakeHit |
| +26 | s16 | percent chance of no damage while he guards | EffectOf_PerfectGuard_Apply | Fighter_TakeHit |
| +28 | u8 | how many effects 84 (half speed) are on him; above 0 half speed; a grab does not count here | EffectOf_84_Apply | Motion_SpeedOf |
| +2a | s16 | barrier: the only kind of attack that still works, -1 = none | EffectOf_Barrier_Apply | Fighter_TakeHit |
| +2c-3d | s16 x 9 | resistance to ailments 1 to 9, percent, 100 = never | EffectOf_AilmentResistance_Apply | Ailment_Possible, Ailment_Works |
| +3e-45 | s16 x 4 | values of effect 109 (links), -1 = free; the largest goes to +46 | EffectOf_IronLink_Apply | EffectOf_IronLink_Apply |
| +46 | s16 | percent less loss of the link gauge, at most 100 | EffectOf_IronLink_Apply | Link_Update |
| +48 | s16 | volty blast stronger, percent (ability Full Power) | EffectOf_FullPower_Apply | Fight_WorkOutHit |
| +4a | s16 | critical hits: added to a throw of 0 to 99, 95 is needed | EffectOf_SharpEdge_Apply | Fight_WorkOutHit |
| +4c | s16 | commands, volty and links use less gauge, percent, at most 100 | EffectOf_SaveVolty_Apply | Fighter_StartCommand, Fight_WaitVolty, LinkSquare_Update, LinkWide_Update, LinkLine_TryWave |
| +4e | s16 | percent chance that enemies cannot take the party by surprise, added up over the party | EffectOf_NoSurprise_Apply | Fight_SetUpParty |
| +50 | s16 | percent of the damage he deals that comes back to him as HP | EffectOf_AbsorbHp_Apply | Fighter_TakeHit |
| +54 | float | he steals more easily (effect 125): 10 times this is added to the throw, 100 is needed; not read for ailments | EffectOf_BetterSteal_Apply | Steal_Works |
| +5c | ptr | the fighter the block belongs to | Stats_Init | Stats_Defence, Stats_KeepPerson |
| +60 | ptr | person's record in memory (+c of the person) | Stats_Init | Body_NameLength, Body_AbilityLevel |
| +64 | ptr | kept copy, 8 bytes: +0 HP, +4 gauge, +5 ailment, +6 affection | Stats_KeepPerson | Stats_RestorePerson, FighterValues_Destroy |
| +68 | u8 | 1 = the record at +60 is a copy of its own and is freed with the block | Stats_Init | FighterValues_Destroy |
| +69 | u8 | short record (monster) | Stats_Init | Body_AbilityLevel, Fighter_Ability |
| +6c | u32 | how many use the block | Fighter_JoinGauge, Fighter_ShareGauge, Body_Destruct | Fighter_JoinGauge, Body_Destruct |
| +70 | float | part of a gauge point not counted yet, 0 to 1. The volty gauge itself is the byte +24 of the record at +60 (0 to 100) | Fighter_AddGauge, Fighter_SetGauge | Fighter_AddGauge |
| +74 | u8 | ailment he has now, 0 = none; begins with the one in the record (+54) | Fighter_StoreAilment, Stats_Init | Fighter_ActiveAilment, Fighter_Ailment |
| +76 | u16 | one thing by chance: what can be stolen from it, and for a person also the thing left by luck. What a creature leaves is rolled for each of its things instead | Stats_Init | Fighter_LeftItem |
| +78 | u16 | attack | Stats_Compute | Fighter_Attack |
| +7a | u16 | defence | Stats_Compute | Fighter_Defence |
| +7c | u8 | resistance | Stats_Compute | Fighter_Resistance |
| +7d | u8 | extra damage | Stats_Compute | Fighter_ExtraDamage |
| +7e | u8 | luck with ailments | Stats_Compute | Fighter_AilmentLuck |
| +7f-89 | u8 x b | resistance to each ailment, percent; ailment n is at +7f + n | Stats_FromEquipment | Fighter_AilmentResistance |
| +8a | u8 | element of the weapon | Stats_FromEquipment | Fighter_AttackElement |
| +8b | u8 | element of the armour | Stats_FromEquipment | Fighter_DefenceElement |
| +8c | float | extra of the weapon: -20, 0 or 20 | Stats_FromEquipment | Fighter_WeaponExtra |
| +90 | s16 | value of the weapon | Stats_FromEquipment | Stats_Attack |
| +92 | s16 | value of the armour | Stats_FromEquipment | Stats_Defence |

Nothing used is left without a meaning here.
Checked live (Cj1): [+60] = the person's record: HP 88 of 88 for Jack (hex); attack 2c, defence 4a. +70 is 0; that is not the gauge, see the row.

### 8f. Figure part, touch, movement

Figure: [fighter + 40], table 15f0e0, size 30.

| offset | type | meaning | written by | read by |
|---|---|---|---|---|
| +1c | u8 | stage: ff look again what has to be loaded, 0 nothing ordered yet, 1 loading, 2 loaded, 3 shown, 4 its effects are there too | Figure_SetUp, Figure_Update, Figure_Show, Figure_Renew | Figure_FirstPicture, Figure_Show |
| +1d | u8 | set of motions : 0 none, 1 only the common ones of the person, 2 only the first set, 3 only the second (flies), 4 both, 5 both the other way round (flies) | Figure_SetUp | Figure_Motion |
| +1e | u8 | 1 = it is being renewed: Figure_Update shows it by itself as soon as it is loaded | Figure_Update, Figure_SetUp | Figure_Update |
| +20 | ptr | task that renews the figure (FigureLoader, size 18), 0 = none | Figure_Renew | Figure_Renew, Figure_Destruct |
| +24 | ptr | built-in block for the effects of the figure (to +2f); its first word is the fighter | FigureEffects_Load | FigureEffects_Update |
| +28 | u8 | stage of that block: 1 waits for the person's file, 2 its script runs, 3 done or nothing to do | FigureEffects_Load, FigureEffects_Update | FigureEffects_Update, Figure_Update |
| +29 | u8 | number of the script in that file | FigureEffects_Load | FigureEffects_Update |
| +2c | u32 | slot of the script it started, 0 to 2f (hex); not cleared when the script ends | FigureEffects_Update | FigureEffects_Update |

Nothing used is left without a meaning here.

### Touch: [fighter + a0], table 15ed70, size 70

| offset | type | meaning | written by | read by |
|---|---|---|---|---|
| +24 | s32 | a built-in target object (+1c to +37) that is aimed at the owner himself; here its kind: 0 none, 1 actor, 2 fighter, 3 gone | Target_Set | Target_GetPlace, Target_GetTurn |
| +30 | ptr | his actor, in that target object | Target_Set | Target_GetTurn, Target_NearestPart |
| +34 | ptr | the fighter himself, in that target object | Target_Set | Touch_Update |
| +38 | u8 | stage: 2 made, 4 hits | Touch_Reset, Touch_Begin | Touch_Update, Touch_Step (203a0bb0) |
| +39 | u8 | 1 = ends as soon as the fighter is ready | Touch_EndLater, Touch_Update | Touch_Update |
| +3a | u8 | 1 = the place of the picture before (+40) is known | Touch_Update, Touch_Reset | Touch_Update |
| +40 | vec | place in the picture before | Touch_Update, Touch_Reset | Touch_Update |
| +50 | vec | place now | Touch_Update | Touch_Update |
| +60 | float | angle that counts as in front, radians, usual 2.094 | Touch_SetSize | Touch_Angle |

Nothing used is left without a meaning here.

### Movement: [fighter + 88], table 15f1d0, size b0

| offset | type | meaning | written by | read by |
|---|---|---|---|---|
| +1c | u8 | 1 = is held still | Flight_SetHeldStill (203ac5a0) | Flight_IsHeldStill (203ac590) |
| +20 | ptr | counted pointer to a target object that is aimed at the walker himself; no way finder | Movement_Reset (what it points to), Movement_Destruct | Movement_Reset |
| +24 | ptr | counting block of that pointer | Movement_Destruct | Movement_Destruct |
| +28 | bits | what it goes round in this picture: 0 somebody, 1 a wall | Movement_Update (0), Movement_Steer | Fighter_BodyForget, Movement_Avoiding |
| +2c | s32 | result of the walk: -1 on the way, 0 arrived, 1 the target is gone, 2 the target holds somebody | Movement_StepToPoint, Movement_StepToFighter | Movement_Result |
| +30 | ptr | counted pointer to the target object it walks to | Movement_ToAttack, Movement_ToFighter, Movement_Clear | Movement_ToAttack, Movement_ToFighter, Movement_Clear |
| +34 | ptr | counting block of that pointer | Movement_Destruct | Movement_Destruct |
| +40 | vec | goal: a point | Movement_ToPoint | Movement_StepToPoint |
| +50 | float | angle, radians: the direction to the goal is turned by it; with Movement_Ahead a fixed direction of the room | Movement_ToPoint, Movement_Ahead | Movement_StepToPoint, Movement_StepToFighter, Movement_StepAhead |
| +54 | float | walk to an attack: reach of the attack | Movement_ToAttack | Movement_StepToAttackByBody, Movement_StepToAttackByPlace |
| +58 | u32 | way of walking, as given; nobody reads it | Movement_ToPoint | - |
| +5c | float | goal: speed | Movement_ToPoint | Movement_StepToPoint, Movement_StepToFighter, Movement_StepAhead |
| +60 | bits | how to walk: 0 goes round others, 1 goes round walls, 3 goes round enemies only | Movement_ToPoint | Movement_Steer |
| +64 | s32 | walk to an attack, way of measuring: 0 from the part of the body that strikes, else from his own place | Movement_ToAttack | Movement_BeginToAttack |
| +68 | float | walk to an attack: radius for the touch | Movement_ToAttack | Movement_BeginToAttack |
| +6c | float | walk to an attack: angle for the touch | Movement_ToAttack | Movement_BeginToAttack |
| +70 | u8 | walk to an attack: 1 = the extra of the weapon is added to the radius | Movement_ToAttack | Movement_BeginToAttack |
| +74 | float | near enough | Movement_SetNearEnough | Movement_NearEnough |
| +78 | float | how far it looks ahead; with Movement_Ahead also how far off its point lies | Movement_SetLookAhead | Movement_StepAhead, Movement_Steer |
| +7c | float | written by a setter, never read | Movement_StoreUnusedValue | - |
| +80-a3 | c x 3 | no vectors: three pointers to member functions of 3 words each: +80 begin, +8c step (each picture), +98 end | Movement_ToPoint, Movement_ToFighter, Movement_ToAttack, Movement_Ahead, Movement_Clear | Movement_Update, Movement_Clear |

Nothing used is left without a meaning here, but nobody reads +58 and +7c.

## 9. Attack notes: fighter body + 64

Built in, size 20. No table. Made by AiMoves_Build (20386770), freed by AiMoves_Free, cleared by AiMoves_Clear (20386680). A battle script asks for them (BattleScript_Answer).

| offset | type | meaning | written by | read by |
|---|---|---|---|---|
| +0 | ptr | fighter | AiMoves_Build | Fighter_HitEffectMask |
| +4 | ptr | list of pointers to moves; a move is 8 bytes: +0 s16 number for the attack order, +2 u8 kind: 0 blow, 1 shot, 2 help, 3 attack kind 4, 5 or a, 4 attack kind 6, 5 attack kind 7, +3 u8 motion number, +4 u8 1 = works on himself only, +6 bits, only for kinds 2 and 5: 0 heals HP, 1-9 ailments it cures | AiMoves_Build, AiMoves_Free | AiMoves_PickAny, AiMoves_Free |
| +8 | u8 | how many | AiMoves_Free | AiMoves_Free |
| +9-e | u8 x 6 | how many of each kind | AiMoves_Build | - |
| +f | u8 | 0 only blows, 1 only shots (moves of kind 4 count too), 2 both, 3 neither; help and the other kinds are not looked at | AiMoves_Build | BattleScript_Answer (question 6) |
| +10 | u8 | has a move that heals | AiMoves_Build | BattleScript_Answer (question 12) |
| +11 | u8 | the same without moves of kind 4 and 5 (attack number -3) | AiMoves_Build | BattleScript_Answer (question 12) |
| +12 | u8 x 2 | the same two, only for moves that can be used on others; both 1 for the fighter the player leads | AiMoves_Build | BattleScript_Answer (question 14), BattleScript_Search |
| +14 | u8 | has a move of kind 4 | AiMoves_Build | - |
| +16 | bits16 x 2 | ailments its moves can cure, bit n - 1 for ailment n; second one without attack number -3 | AiMoves_Build | BattleScript_Answer (question 13) |
| +1a | bits16 x 2 | the same for moves that can be used on others; both 1ff for the fighter the player leads | AiMoves_Build | BattleScript_Answer (question 15), BattleScript_Search |
| +1e | bits16 | effects its hits can have (table 3f3260) | AiMoves_Build | AiMoves_Build, Fighter_HitEffectMask |

Nothing used is left without a meaning here.
Checked live (Cj1): +0 = the fighter. The sum of +9 to +e is +8 for 15 of 15 fighters in three images (Jack 9 = 9 blows; person 44: 1 of kind 1 and 1 of kind 5, +f = 1). Things (body kind 402) have no notes.

## 10. Fight module object

[37f85c] when 37f858 is 4 (that is entry 0); [37f9d8] is the same pointer. Size about 68. Table 160560. Made by Fight_Init (203d34a0), freed by Fight_Free.

| offset | type | meaning | written by | read by |
|---|---|---|---|---|
| +0 | ptr | table | Fight_Destruct (203d36d0) | MemberPointer_Call, BattleObject_Delete |
| +4 | ptr | 37fa08, list it is in | module start | - |
| +8 | ptr | 37f9d4 | module start | - |
| +14 | ptr | fighters: +4 table 15e860, +20 one pointer for each actor index | Fight_Free, Fight_Init | Fight_Free |
| +18 | ptr | end conditions: +40 to +43 who may flee; +44 bit 6 is written, never read | Fight_Free, Fight_Init | Fight_Free |
| +1c | ptr | calls and shouts | Fight_Free, Fight_Init | Fight_Update, Fight_Free |
| +20 | ptr | battle data: files of fighters and attacks | Fight_Free, Fight_Init | Fight_Free |
| +24 | ptr | reward; extra percent: +244 dagols, +248 things, +24c experience | Fight_Free, Fight_Init | Fight_Free |
| +28 | ptr | mark on the target | Fight_Free, Fight_Init | Fight_Update, Fight_Free |
| +2c | ptr | mark of an order | Fight_Free, Fight_Init | Fight_Update, Fight_Free |
| +30 | u32 | person who asks for volty. A wish that cannot come true stays (Fight_Run does not clear it), so after his defeat nobody can ask again in this fight | Fight_AskForBlast, Fight_AfterVolty, Fight_BeginVolty, Fight_Init | Fight_Run, Fight_BeginVolty, Fight_WaitVolty, Fight_IsHeld |
| +34 | u32 | his copy number (+4 of the actor) | Fight_AskForBlast, Fight_Init | Fight_BeginVolty, Fight_WaitVolty |
| +38 | bits | colour of the flash after a critical hit, 20808080 | Fighter_TakeHit, Fight_Construct | DelayedFade_Step |
| +3c | u8 | 1 = a flash is asked for; it starts in the next picture | Fighter_TakeHit, DelayedFade_Step | DelayedFade_Step |
| +40 | float | length of the flash, 5 | Fighter_TakeHit | DelayedFade_Step |
| +44 | float | time left in which no new flash may be asked for, begins at 20 (1/60 s); no delay of the flash | Fighter_TakeHit, DelayedFade_Step | Fighter_TakeHit, DelayedFade_Step |
| +48 | ptr | screen state kept while the menu is open or a volty blast runs | Fight_AskForBlast, Fight_OpenMenu | Fight_Run, Fight_AfterVolty |
| +4c | float | time of the fight in 1/60 s | Fight_Run, Fight_Init | Shout_Update, Fighter_SetTarget |
| +50 | ptr | the one of Jack's side who defeated last | Fighter_DeathHits, Fighter_TakeHit, Fighter_Destruct (0) | Fight_Over, Fight_AfterScene |
| +54 | u8 | 1 = a side counts as fled | EndIfGone_Test, Fight_Init | FightEnd_Test, Fight_Over |
| +55 | u8 | step of Fight_Free | Fight_Free, Fight_Init | Fight_Free |
| +56 | u8 | pictures until the field's room is ordered again, begins at 3 | Fight_AfterScene, Fight_Init | Fight_AfterScene |
| +58-63 | 3 words | step that runs now (pointer to a member function) | Fight_SetFirstStep (203d2c90), every step | Fight_CallStep |
| +64 | s32 | place of the fight's room: 0 same as the field, 2 another | Fight_ChangeRoom | Fight_StartRoom |

Nothing used is left without a meaning here.
Checked live (Cj1): +14 to +2c are heap pointers, +8 = 37f9d4, +4c = 262.0 (Al3: 1302.0, and +50 = the fighter 3), +58 = 3d0a40 / 2 / 0 (a member pointer), five fighters under +14.

## 11. Room

[37fe78]; 62fca0 in Cj1. Size about 1524. Table 1554c0. Constructor Room_Construct. The files: docs/disc.md (206 + room), the floor in docs/walking.md, how a room is changed in docs/field.md.

| offset | type | meaning | written by | read by |
|---|---|---|---|---|
| +0 | ptr | table | Game_Shutdown, Room_Construct | Body_WallBetween, Cond_Height |
| +4 | c0 x 4 | four places for rooms, see 11b; the first is the one that is shown | Cmd4c_RoomValues, Room_Change | ActorValue_GroundPiece, BattleCamera_Update |
| +310 | 20 x 20 | turning parts: +0 quat, the turn for one picture (its y times the step), +10 node | Room_Start, Room_Update | Room_Update |
| +710 | 1c x 40 | tracks of values, see 11c. Track 0 belongs to the whole room | Cmd45_RoomMotion, Room_DropTrack | Room_DropTrack, Room_IsPartInTrack |
| +e10 | 8 x c4 | who hangs on a part of the room, one entry for each actor index: person, copy | Room_AttachActor, Room_DetachActor | Room_DetachActor, Room_DetachActors |
| +1430 | u8 x 4 | answer about the ground: the piece's own word, last byte (+1433) = number of the piece | Floor_Height | Body_StepRoom, Body_WallBetween |
| +1434 | bits | answer: events under the place, one byte each | Floor_Height | Body_StepRoom, Fight_NoteGround |
| +1438 | u32 | answer: camera area, last byte = number of the piece | Floor_Height | Body_StepRoom, Fight_NoteGround |
| +143c | u32 | meant for the zone (layer 4 of the floor), always 0: by a slip of the original `Floor_Height` writes the zone over the events at +1434 | Floor_Height | Body_StepRoom, Fight_NoteGround |
| +1440 | bits | which answers are there: 0 ground, 1 events, 2 camera area, 3 piece of kind 4 | Floor_Height | Body_StepRoom, Body_WallBetween |
| +1444-144f | - | always 0: part of the answer that nobody fills; it goes to +24 of the body | Floor_Height | Body_StepRoom, Fight_NoteGround |
| +1450 | vec | answer: direction of the ground | Floor_Height, Floor_Move | Body_StepRoom, Fight_NoteGround |
| +1460 | vec | colour of the room now | Room_Load, Room_FadeAmbient, Room_Update, MapMenu_Begin | MainLoop, MapMenu_Begin |
| +1470 | ptr | swing of the WHOLE room (command 4a), not of a part: where its value is written, the vec at +14a0 | Room_Construct | Cmd4a_RoomShake, Room_Update |
| +1474 | bits | swing: 0 to 2 the axes x, y, z; 3 half waves; 4 and 5 speed and size change once a wave; 6 ends when the size changes its sign; 7 cosine. Next byte, low 2 bits: what the length counts. Last byte, bit 6: stands still | Swing_Set, Swing_SetCount | Swing_Step |
| +1478 | float or s32 | swing: length in 1/60 s, or number of waves (s32) | Swing_Set, Swing_SetCount | Swing_Step |
| +147c | float | swing: angle it is at, radians | Swing_Set, Swing_SetCount | Swing_Step |
| +1480 | float | swing: speed of the angle | Swing_Set, Swing_SetCount | Swing_Step |
| +1484 | float | swing: how much that speed grows, per 1/60 s or per wave | Swing_Set, Swing_SetCount | Swing_Step |
| +1488 | float | swing: size | Swing_Set, Swing_SetCount | Swing_Step |
| +148c | float | swing: how much the size grows, per 1/60 s or per wave | Swing_Set, Swing_SetCount | Swing_Step |
| +1490 | float | swing: most that chance adds to the sine or cosine, before it is multiplied by the strength (so a share of it) | Swing_Set, Swing_SetCount | Swing_Step |
| +1494 | float | swing: how often chance adds, 0 to 1 | Swing_Set, Swing_SetCount | Swing_Step |
| +1498 | ptr | table 155458 | Room_Construct, Game_Shutdown | - |
| +14a0 | vec | value of the swing now | Swing_Step, Room_Construct | Room_Update |
| +14b0 | bits | sky colour | Room_SetSkyColour, Room_Reset | ScreenState_NoteColour |
| +14b4 | bits | bit 0: ready | Room_DropAll, Room_Construct | Room_DropAll, Room_Reset |
| +14b8 | u32 | size of the copy of the screen: 0 as the screen, 1 = 512 x 512, 2 = 512 x 256 | Room_Load, Room_Reset | Room_TellScreenCopy |
| +14bc | ptr | object that was the last one of the renderer when the room was built | Room_Load, Room_TakeOut | Actor_LoadModel, Actor_MakeCopy |
| +14c0 | ptr | cover over the picture | Room_Load, Room_TakeOut | Actor_LoadModel, Actor_MakeCopy |
| +14c4 | ptr | curve: colour of the room | Room_Start | Room_Update |
| +14c8 | ptr | curve: bright glow | Room_Start | Room_Update |
| +14cc | ptr | curve: soft glow | Room_Start | Room_Update |
| +14d0 | ptr | curve: focus | Room_Start | Camera_StepRoomValues |
| +14d4 | ptr | curve: sky colour | Room_Start | Camera_StepRoomValues |
| +14d8 | ptr | curve: fog begins | Room_Start | Camera_StepRoomValues |
| +14dc | ptr | curve: fog ends | Room_Start | Camera_StepRoomValues |
| +14e0 | s32 | there is no ground | Floor_Height, Floor_Move | Floor_Move, Fight_NoteGround, Floor_StopsHair |
| +14e4 | float | tolerance when the ground is asked; 0 = no limit | Steps_Update, Room_Reset | Room_SurfaceHeight |
| +14e8 | bits | 0-5 step of the change of room, 1 to 10; 6 holds step 6 while it is set (Field_RoomChange sets it in every ordinary change of room and clears it when Jack's figure is loaded and the weapons of the party are ordered; Night_Update sets it in its step 7 and clears it in step 9, so that the room is built only when Jack's figure is loaded); 7 keeps the switch (byte +0) of the files object during the change | Room_SwitchOrder, Room_SwitchUpdate, Room_Reset | Room_SwitchUpdate, Fight_ShowRoom, GameValue_Busy |
| +14e9 | u8 | place 0-3 that the change is about | Room_SwitchOrder, Room_Reset | Room_SwitchUpdate |
| +14ea | bits | how to change: 0 throw the old room away, 1 remove other people first (numbers from 1000 on and copies), 2 fade out first, without it the change begins at once, 4-7 handed to Room_Start as 0-3 (0 put the player in, 1 start the room's script, 3 nothing at all when the room was started before) | Room_SwitchOrder, Room_Reset | Room_SwitchUpdate |
| +14ec | ptr | first of the running fades of parts (list, end = its own address) | RingList_DeleteAll, RingList_Construct | ObjectFade_Stop, ObjectFades_Update |
| +14f0 | ptr | table 1553d0 (the end of the ring) | RingList_Construct, Game_Shutdown | - |
| +14f4 | u32 | how many fades | RingList_Construct, RingList_DeleteAll | - |
| +14f8 | ptr | table 155440 of that list | Room_Construct, Game_Shutdown | CounterTurn_Add, ObjectFade_Alpha |
| +14fc | ptr | model the fades belong to | CounterTurn_Add, ObjectFade_Alpha | ObjectFade_IsRunning |
| +1500 | u8 | parts in front of the person fade: 0 off, 1 round a person, 2 round a place that hangs on the camera | Room_FadeInFrontEnd, Room_FadeInFrontOf, Room_FadeInFrontOfPlace | Room_FadeInFrontEnd, Room_Update |
| +1501 | u8 | which of the colours of a part the fade works on | Room_FadeInFrontEnd, Room_FadeInFrontOf | Room_FadeInFront, Room_FadeInFrontEnd |
| +1502 | bits | 0 the next time at once, 1 nothing fades | Cmd4f_FadeWallsFor, Cmd50_CameraChoose, Cmd51_CameraMode, Cmd52_CameraPlace, Room_SetCamera, Fight_ShowRoom | Room_FadeInFront |
| +1504 | bits | bits for the fade; bit 19 hex (2000000) = the parts below fade too | Room_FadeInFrontOf, Room_FadeInFrontOfPlace | Room_FadeInFront, Room_FadeInFrontEnd |
| +1508 | float | time of that fading, 1/60 s | Room_FadeInFrontOf, Room_FadeInFrontOfPlace | Room_FadeInFront, Room_FadeInFrontEnd |
| +150c | float | radius round the one that +1510 follows | Room_FadeInFrontOf, Room_FadeInFrontOfPlace | Room_FadeInFront |
| +1510 | ptr | follow block (size b0) that says whom or what the fading follows | Room_DropAll, Room_FadeInFrontEnd | Room_DropAll, Room_FadeInFront |
| +1514 | ptr | camera lead, object 12 | Room_DropAll, Room_SetCamera | BattleCamera_Input, BattleCamera_Take |
| +1518 | ptr | running curve of the room colour | Room_FadeAmbient, Room_Construct | Room_FadeAmbient, Room_Update |
| +151c | ptr | table 155420 of a small object that tells figure shadows the ground (37f010 points here) | Room_Construct, Game_Shutdown | FloorShadow_Draw |
| +1520 | ptr | table 15542c of a small object that tells hair the ground (328ce0 points here) | Room_Construct, Game_Shutdown | Hair_Update |

Used, meaning only partly known: +143c, +1444-144f.
Used, not understood: none; +304, +306 and +e50 are +0, +2 of the fourth place and later entries of the table at +e10.

### 11b. One place for a room: [37fe78] + 4 + c0 * n

| offset | type | meaning | written by | read by |
|---|---|---|---|---|
| +0 | u16 | number of the room, at most 999. The packing "low 10 bits number, above them the door" belongs to the save block +84a, not here | Room_Change | Room_Start, Room_Load |
| +2 | bits16 | 1 ordered, but the reading could not begin yet (Room_Update tries again), 2 is read, 4 read, 40 built, 1000 runs, 2000 put aside | Room_Change, Room_Update, Room_Load, Room_Start, Room_TakeOut | Room_Update, Room_Drop |
| +4 | u8 | number of the zone that is shown | Room_ShowZone | - |
| +5 | bits | drawing groups; not 0 = Room_Update leaves the room alone | Room_SetGroups | Room_Update |
| +6 | bits16 | 0 the room is hidden, 1 wish that it be hidden | Room_Load, Scene_ShowAll, Room_Change, Room_SwapPlaces | Room_Load |
| +8 | ptr | model (piece 3) | Room_Load | Room_Drop |
| +c | ptr | motions (piece 4) | Room_Load | Room_Drop |
| +10 | ptr | the room's own settings (RBAD, piece 1): marks for the clocks of its values, and its doors (+8 how many, +c the list, see Doors_Update) | Room_Load | Room_Drop |
| +14 | ptr | ground (piece 5) | Room_Load | Room_Drop |
| +18-93 | ptr x 1f | ground grids of the model (node kind 5), by which the height of the drawn ground is found; the list ends with 0 | Room_Load | Room_SurfaceHeight |
| +98 | float | time offset for the motions, a multiple of 120 | Cmd4c_RoomValues, Room_Start (0) | Room_Update, Camera_StepRoomValues |
| +9c | ptr | shapes from the file (piece 8) | Room_Load | Room_Drop |
| +a0 | ptr | file the shapes lie in | Room_Load | Room_Drop |
| +a4 | u8 | mark: the shapes belong to another, do not free | Room_Load | Room_Drop |
| +ac | ptr | texts (piece 6) | Room_Load | Room_Drop |
| +b0 | ptr | scripts (piece 2) | Room_Load | Room_Drop |
| +b4 | ptr | vibration (piece 7) | Room_Load | Room_Drop |
| +b8 | ptr | sound set (piece 9), packed; it is unpacked again when the room comes back | Room_Load | Room_Drop |
| +bc | ptr | read request | Room_Change | Room_Drop |

Other offsets of this block were not listed by the program search.

### 11c. One track: [37fe78] + 710 + 1c * n

| offset | type | meaning | written by | read by |
|---|---|---|---|---|
| +0 | bits16 | bit 1 the parts below too, bit 2 those take over the times found for this part, bit 4 begin and end are given as values of the curve, bit 3 starts again when the part already moves, bit f (8000) the speed is that of an actor's motion | Room_StartTrack | Room_Update, Room_PlayPartOne |
| +2 | u16 | repeats left, ffff = for ever | Room_StartTrack | Room_Update |
| +4 | ptr | node it moves | Room_StartTrack | Room_Update, Room_TrackValue |
| +8 | float | time; starts one step (the speed) before the begin | Room_StartTrack, Room_Update | Room_Update, Room_TrackValue |
| +c | float | time at which the motion begins | Room_StartTrack | Room_Update |
| +10 | float | time at which it ends | Room_StartTrack | Room_Update |
| +14 | float | speed, or (bit f) u32 person whose motion speed is taken | Room_StartTrack, Room_SetTrackSpeed | Room_Update |
| +18 | u32 | copy of that person | Room_StartTrack | Room_Update |

Track 0 (the whole room) uses only +8 and +14: it runs for ever and goes back to 0 above 160704000.
Checked live (Cj1): place 0: word 1040003a = room 3a, bits 1040; [37f9b4]+84a gives the room before it. +14b0 = cdbc93, +14b4 = 1, +1504 = 400, +1508 = 12.0, +150c = 400.0.

## 12a. Camera lead

[[37fe78] + 1514]; 6311f0. Size 2d0. Table 1554d0 at +2c8. Constructor Camera_Construct, reset Camera_Reset (27aa20).

| offset | type | meaning | written by | read by |
|---|---|---|---|---|
| +0 | u8 | who leads: 0 nobody, 1 fight, 2 motion of the room, 3 rail, 4 curves, 5 fastened to something | Camera_PlayMotion, Camera_StartRails | Camera_Update |
| +1 | bits | groups; not 0 = the camera stands still, only the values by the hour go on | Fight_StartRoom, ScreenState_NoteCameraStop | Camera_Update, ScreenState_NoteCameraStop |
| +2 | bits16 | what still moves: lead 2: 6 target, 7 camera, 5 for ever; lead 4: 0 camera, 1 target | Camera_PlayMotion, Camera_StartRails | Camera_StepMotion, Camera_StepCurves |
| +4 | float | zoom, second factor, 1.0 | Camera_Reset, Camera_SetCurve, Camera_Update | Camera_SetShape |
| +8 | float | lens blur: f-number (larger = less blur), 2.8 (0.5 to 44) | Camera_Reset | Camera_Choose |
| +c | float | lens blur: distance, 10000 | Camera_Reset | Camera_Choose |
| +10 | ptr | camera, object 12b | Camera_Choose, Camera_Reset | BattleCamera_Take, BattleCamera_Update |
| +14 | ptr | node it looks at | Camera_ChooseTarget, Camera_Reset | BattleCamera_Take, BattleCamera_TowardsEnemy |
| +18-37 | ptr x 8 | curves: 0, 1 way of camera and target (lead 4) or the other way round (lead 2), 2 zoom second factor, 3 zoom, 4 roll, 5 angle of view, 6 opening, 7 distance that is sharp | Camera_Choose, Camera_PlayMotion | Camera_Choose, Camera_PlayMotion |
| +40 | a8 | follow block, as at mover +60 | Cmd55_CameraLook, Follow_FindMatrix | Camera_StepTarget, Cmd52_CameraPlace |
| +f0 | float | how much the target keeps its own place: 0 follows wholly, 1 not at all | Camera_SetTargetShare, Camera_Reset | Camera_SetTargetShare, Camera_StepTarget |
| +f4 | ptr | curve of +f0 | Camera_SetTargetShare, Camera_StepTarget | Camera_SetTargetShare, Camera_StepTarget |
| +f8 | float | smallest y of the target (y grows downwards: the highest place) | Cmd55_CameraLook, Camera_Reset | Camera_StepTarget |
| +fc | float | largest y of the target (the lowest place) | Cmd55_CameraLook, Camera_Reset | Camera_StepTarget |
| +100 | ptr | camera of its own | Camera_Reset | Camera_Choose, Camera_FindPart |
| +104 | ptr | target node of its own | Camera_Reset | Camera_ChooseTarget, Camera_FindTargetPart |
| +108-20b | - | rail: +108 motions, +10c how many rails, +10d bits, +10e only rail allowed (-1 = the nearest), +110 distance to the rail, +114 time on it, +118 rail in use, +11c rail before, +120 to +1e7 32 (hex) pointers to rails, +1e8, +1ec, +1f0 and +1f4 curves of the change, +1f8 time since the change began, +1fc its length, +200 length of the changes from rail to rail, +204 length of the first change, +208 table | Rails_Start, Rails_Update, Rails_EndBlend | Rails_Update, Rails_EndBlend |
| +20c | bits | camera of the fight (object of its own, to +26d): 0 the height counts from the root of the room's model, not from what the camera looks at, 1 walls come closer, 1f the pad may turn it | Cmd51_CameraMode | BattleCamera_Take, BattleCamera_Update |
| +210 | float | fight: angle, radians | BattleCamera functions, BattleCamera_Take | BattleCamera_Input, BattleCamera_TurnTo |
| +214 | float | fight: angle wanted, -100 = none | BattleCamera_Take, BattleCamera_TurnTo | BattleCamera_Update |
| +218 | float | fight: most speed added in each 1/60 s while it turns to the wanted angle | BattleCamera_TurnTo | BattleCamera_Update |
| +21c | float | fight: speed | BattleCamera_Push, BattleCamera_Take | BattleCamera_Push |
| +220 | float | fight: greatest speed, 0.227 | Cmd52_CameraPlace, Camera_Reset | BattleCamera_Push |
| +224 | float | fight: greatest speed the other way, -0.227 | Cmd52_CameraPlace, Camera_Reset | BattleCamera_Push |
| +228 | float | fight: loss of speed, 0.002618 in each 1/60 s | Cmd52_CameraPlace, Camera_Reset | BattleCamera_Update |
| +22c | float | fight: distance | BattleCamera_Take, Cmd52_CameraPlace | BattleCamera_Update, Cmd52_CameraPlace |
| +230-247 | - | fight: curve of the distance | Curve_StartLine, Playing_Clear | Curve_StartLine, Playing_Clear |
| +248 | float | fight: height | BattleCamera_Take, Cmd52_CameraPlace | BattleCamera_Update, Cmd52_CameraPlace |
| +24c-263 | - | fight: curve of the height | Curve_StartLine, Playing_Clear | Curve_StartLine, Playing_Clear |
| +264 | float | fight: how much lower the camera gets when a wall brings it closer, 0-1 | Cmd52_CameraPlace | BattleCamera_Update |
| +268 | float | fight: time not yet counted; the turning goes on in whole steps of 1/60 s | BattleCamera_Update | BattleCamera_Update |
| +26c | u8 | fight: was pushed, so the next 1/60 s brings no loss of speed | BattleCamera_Push | BattleCamera_Update |
| +26d | u8 | fight: turns to the wanted angle | BattleCamera_TurnTo | BattleCamera_Update |
| +280 | list | shaking of the eye: list of swings | Cmd57_CameraShake, Cmd58_CameraShakeEnd | Camera_Update |
| +290 | vec | shaking of the eye now | Cmd58_CameraShakeEnd, Room_Reset | Camera_Update |
| +2a0 | list | shaking of the target: list of swings | Cmd57_CameraShake, Cmd58_CameraShakeEnd | Camera_Update |
| +2b0 | vec | shaking of the target now | Cmd58_CameraShakeEnd, Room_Reset | Camera_Update |
| +2c0 | ptr | curve of the sky colour | Camera_SetSkyCurve, Camera_Reset | Camera_SetSkyCurve, Camera_StepRoomValues |
| +2c4 | u8 | focus blur on | Cmd5a_CameraFocus, Camera_Reset, Fight_Free (0) | Camera_Choose |
| +2c5 | u8 | focus blur strong | Cmd5a_CameraFocus, Camera_Reset, Fight_Free (0) | Camera_Choose |
| +2c6 | u8 | focus follows the target | Cmd5a_CameraFocus, Camera_Reset | Camera_Choose |
| +2c8 | ptr | table 1554d0 | Camera_Construct | Room_DropAll, ScreenState_RestoreCamera |

Checked live: +0 = 1 in both running fights, 0 at the end of a fight, 3 (rail) in the field; +4 = 1.0; [view + 94] = +10 and [camera + 210] = +14 in all four images.

### 12b. Camera: [[[37fe78] + 1514] + 10]

Size 880. A node (object 5a) with more behind it. Table 14e9a0. Constructor ViewCamera_Construct (1b5330).

| offset | type | meaning | written by | read by |
|---|---|---|---|---|
| +210 | ptr | node it looks at | Camera_ChooseTarget, Camera_CopyFrom | CameraBase_UpdateMatrix, Camera_UpdateView |
| +214 | float | roll | Camera_Choose, ViewCamera_Construct | CameraBase_UpdateMatrix, ScreenState_NoteCamera |
| +220 | ptr | table 14ea28 of the picture part | Camera_Destruct, ViewCamera_Construct | - |
| +230 | u64 | tag of its packet | ViewCamera_Construct | - |
| +240 | float | 64.0 | ViewCamera_Construct | - |
| +244 | float | distance that is sharp | Camera_Choose, Camera_CopyLens | View_Update |
| +248 | float | 1.0 | ViewCamera_Construct | - |
| +24c | float | copied with the lens, but nobody sets or uses it | Camera_CopyLens | - |
| +250 | float | f-number of the lens (larger = less blur), 11.0 at first | Camera_Choose, Camera_CopyLens, ViewCamera_Construct | View_Update |
| +254 | float | zoom | Camera_Choose, Camera_CopyLens | Camera_UpdateMatrix, BlindEnd_Construct |
| +258 | float | zoom, second factor | Camera_CopyLens, ViewCamera_Construct | Camera_UpdateMatrix, BlindEnd_Construct |
| +260 | float | angle of view, radians | Camera_CopyLens, Camera_UpdateMatrix | Camera_UpdateMatrix, Rails_Update |
| +264-273 | float x 4 | factors for red, green and blue of all lamps, 1.0 | Camera_CopyLens, ViewCamera_Construct | Lights_Prepare |
| +274 | float | share of +278; the depth value of that distance is kept at +3c4 | Camera_CopyLens, ViewCamera_Construct | Camera_UpdateMatrix |
| +278 | float | distance of the picture (960) | Camera_UpdateMatrix | BlindMosaic_Update, Camera_BuildPlanes |
| +27c | float | shape of a pixel | Camera_CopyLens | Camera_BuildPlanes, Camera_GetFrustum |
| +280 | float | minus the roll of the camera now, radians; read by Flare_Draw, which takes the minus away again | Camera_WritePackets, ViewCamera_Construct | - |
| +284 | float | middle of the picture across, 2048 | Camera_CopyLens, ViewCamera_Construct | Camera_ShiftedDepth, Camera_UpdateMatrix |
| +288 | float | middle of the picture down, 2048 | Camera_CopyLens, ViewCamera_Construct | Camera_ShiftedDepth, Camera_UpdateMatrix |
| +290 | vec | picture area: left, top, nearest distance | Camera_CopyLens, Camera_UpdateMatrix | BlindEnd_Place, Camera_BuildPlanes |
| +2a0 | vec | picture area: right, bottom, farthest distance | Camera_CopyLens | Camera_BuildPlanes, Camera_GetFrustum |
| +2c0 | mtx | matrix world to camera | Camera_UpdateMatrix | Camera_UpdateMatrix, Camera_WritePackets |
| +300 | mtx | matrix camera to screen | Camera_UpdateMatrix (through Projection_Screen) | Camera_ShiftedDepth, Camera_WritePackets, View_Update |
| +340 | mtx | matrix for cutting | Camera_UpdateMatrix (through Projection_Clip) | Camera_WritePackets |
| +380 | mtx | matrix from the cutting area to the screen, turned over | Camera_UpdateMatrix | Camera_ShiftedDepth, Camera_UpdateMatrix |
| +3c0 | u32 | value for the drawing test (register 47), 5000d | ViewCamera_Construct | ViewCamera_Construct |
| +3c4 | float | depth value at the distance +278 * +274 | Camera_UpdateMatrix | Camera_WritePackets |
| +3c8 | float | by how much the speed of the focus meter changes each round, 10.0 | Camera_CopyLens, ViewCamera_Construct | View_Update |
| +3cc | s32 | depth value at the farthest distance, 0 | Camera_CopyLens | Camera_ShiftedDepth, Camera_UpdateMatrix |
| +3d0 | s32 | depth value at the nearest distance, efffff | Camera_CopyLens | Camera_ShiftedDepth, Camera_UpdateMatrix |
| +3d4 | s32 | focus blur: how many steps, 3 at first; View_Update makes 4 of everything above 3 and one more of the rest | Camera_Choose, Camera_CopyLens | View_Update |
| +3d8 | u8 | focus blur: most doublings of the depth, 0-8 (lens blur +5fc); more = finer steps when the focus is far away | Camera_Choose, Camera_CopyLens | View_Update |
| +3d9 | u8 | focus blur: kind of mask (lens blur +604), 2 at first. Less than 3 is never handed on: View_Update makes 3 of it, and with 3 the layers keep their own values | Camera_Choose, Camera_CopyLens | View_Update |
| +3da | u8 | 1 = stands at the object [+3e4], looks at the camera of the view, angle 90 degrees | ViewCamera_Construct, Camera_CopyLens | Camera_UpdateMatrix |
| +3db | u8 | points the focus is measured with, 3 at first | ViewCamera_Construct, Camera_CopyLens | View_Update |
| +3dc | u8 | 1 = the fog colour is not sent | ViewCamera_Construct, Camera_CopyLens | Camera_WritePackets |
| +3dd | u8 | 1 = the nearest distance is +278 / 16 (decimal) | Camera_SetUsualLens, Camera_CopyLens | Camera_UpdateMatrix |
| +3de | u8 | focus follows the target | Camera_Choose, Camera_CopyLens | Camera_UpdateView |
| +3df | u8 | focus is measured in the picture | Camera_Choose, Camera_CopyLens | View_Update |
| +3e0 | u8 | focus blur on (blur of the lens) | Camera_Choose, Camera_CopyLens | View_Update |
| +3e1 | u8 | focus blur strong: what is nearer than the sharp distance is blurred too | Camera_Choose, Camera_CopyLens | View_Update |
| +3e4 | ptr | object for +3da | ViewCamera_Construct, Camera_CopyLens | Camera_UpdateMatrix |
| +3f0 | float | shift of the picture across | ViewCamera_Construct | Camera_ShiftedDepth, Camera_UpdateMatrix |
| +3f4 | float | shift of the picture down | ViewCamera_Construct | Camera_ShiftedDepth, Camera_UpdateMatrix |
| +400 | vec x a | ten points in the world: 0-3 corners of the picture at the distance +278, 4 one corner at the nearest distance, 5 the middle at the farthest distance, 6-9 corners of the larger area (2040 to each side); read when the planes are made, and sent to the vector unit by Vu0_SetViewPlanes | Camera_BuildPlanes | Camera_BuildPlanes |
| +4a0 | vec x a | planes made of them, picture and larger area; read by Vu0_SetViewPlanes | Camera_BuildPlanes | - |
| +540 | bits | fog colour | Camera_CopyLens, Fog_Set | Camera_SetSkyCurve, Fog_SendColour |
| +548 | float | fog number, worked out: the part that does not change with distance | Depth_TwoValues, Fog_SetNumbers | Camera_WritePackets, Fog_GetNumbers |
| +54c | float | fog number, worked out: the part divided by the distance | Depth_TwoValues, Fog_SetNumbers | Camera_WritePackets, Fog_GetNumbers |
| +550 | float | fog: far end, 0 to 1 of the way from +55c to +558 | Fog_SetFar, ViewCamera_Construct | Fog_Set, Fog_SetNear, Fog_SetFar |
| +554 | float | fog: near end, in the same way | Fog_SetNear, ViewCamera_Construct | Fog_Set, Fog_SetNear, Fog_SetFar |
| +558 | float | fog: distance far, 10000 at first | Camera_CopyLens, Fog_Set, ViewCamera_Construct | Fog_Set, Fog_SetNear, Fog_SetFar |
| +55c | float | fog: distance near | Camera_CopyLens, Fog_Set | Fog_SetFar, Fog_SetNear |
| +560 | float | fog value at the near end, 255 = clear | Fog_Set, ViewCamera_Construct | Fog_SetNear, Fog_SetFar |
| +564 | float | fog value at the far end | Fog_Set | Fog_SetNear, Fog_SetFar |
| +568 | ptr | place in the packet | ViewCamera_Construct | Fog_SendColour |
| +570-57b | float x 3 | the three angles of the camera's turn, radians | Camera_UpdateMatrixAndAngles | Emitter_Update |
| +5c0 | - | packet for the drawing chip: +5d0 matrix world to camera, +610 camera to screen, +650 cutting, +690 the distance +278, +694 the same times 1.414, +69c the depth value +3c4, +6a0 to +6df the matrix +380, +714 the roll, +718 and +71c the two fog numbers | ViewCamera_Construct, Camera_WritePackets | - |
| +780 | - | second packet, with the depth shifted: +790 camera to screen, +7e0 to +81f the matrix +380 | ViewCamera_Construct, Camera_ShiftedDepth | - |
| +860 | ptr | packet helper | ViewCamera_Construct | Fog_SendColour, Camera_Destruct |

Used, meaning only partly known: +24c.
+544: 1 = there is fog. Set by Scene_Build when the head of the scene file has fog_on, for all cameras of the file and the one in use; Room_Load sets it to 0 for the camera lead. With 0 Models_CullAll marks no model for fog (+67 = 0). With 1 it marks those that reach the distance where the fog begins, or all when the value at the near end is below 255. Copied by Camera_CopyLens. Written by ViewCamera_Construct: +3f8 and +3fc third and fourth number of the shift of the picture, 0; +5c4-5cc rest of the head of the first packet; +6e0-6ec setting of the depth buffer (GS register 4e) with writing on; +6f0-6fc the same, depth is only compared; +700-708 GIF tag before a depth setting; +720-728 GIF tag before a setting of the texture edges; +730-738 GS register 8, textures repeat; +740-748 GS register 8, textures keep their last point at the edge; +784-78c rest of the head of the second packet; +7d0-7dc next head inside the second packet.
Checked live (Ee1): +210 a node, +240 = 64.0, +254 = 1.0, +260 = 0.583 (another image 0.698), +278 = 960.0, +27c = 1.032, +284 = +288 = 2048.0.

## 13a. Lamp

In the light list, made by the factory (Scene_NewObject, kind 4), filled by Scene_Build. A node with more behind it. Size 2a0. Table 150600. Step Light_Update (1dd000). Start values (decimal): colour and strength 1, angles 40 and 44 degrees, +268 = 480, +298 = 7. docs/light.md.

| offset | type | meaning | written by | read by |
|---|---|---|---|---|
| +210 | ptr | node it looks at, 0 = none | Scene_Build, CameraNode_CopyFrom (1b3e20) | Light_Update |
| +214 | float | roll, only used with +210 | Scene_Build | Light_Update |
| +220 | vec | colour; fourth word (+22c) = strength, 0 = the lamp is off | Scene_Build, Motion_SetValues, Light_CopyFrom | Lights_Prepare, Lights_ForObject |
| +230-23f | vec | working colour: colour (+220) times the three colour factors of the drawing camera (camera +264, +268, +26c; not the lamp's +264) | Lights_Prepare | Lights_ForObject, Lights_ForObjectPerCorner |
| +240 | vec | place in the world, taken out of the matrix once per picture | Light_TakePlace | Lights_ForObject, Light_ConeFactor, Shadow_ForLamp |
| +250 | vec | direction in the world (second axis of the matrix), taken once per picture | Light_TakePlace | Light_ConeFactor, Light_DirectionTo, Shadow_ForLamp |
| +260 | float | spot: full angle in degrees inside which it is fully bright | Scene_Build, Motion_SetValues | Light_ConeFromAngles, Light_GetCone |
| +264 | float | strength at the object being asked about, worked out each time; while Lights_Prepare can use one sum for all objects, simply the lamp's strength | Lights_ForObject, Lights_ForObjectPerCorner, Lights_Prepare | Lights_ForObject |
| +268 | float | r of the fading: with kind 2 (+28b) half is left at this distance; the second way fades with r / distance | Scene_Build | Lights_ForObject, Lights_ForObjectPerCorner |
| +26c | float | cone number, worked out: square of the cosine of half the outer angle | Light_ConeFromAngles, Light_CopyFrom | Light_ConeFactor, Lights_ForObjectPerCorner |
| +270 | float | cone number, worked out: 1 / (the same square for the inner angle - +26c) | Light_ConeFromAngles, Light_CopyFrom | Light_ConeFactor, Lights_ForObjectPerCorner |
| +274 | float | weakest light that counts: a spot whose cone share is below it is left out; the whole strength is compared with it only when there are more lamps than places (or in the second way) | Scene_Build | Lights_ForObject, Lights_ForObjectPerCorner |
| +278 | float | spot: full angle in degrees at which it ends | Scene_Build, Motion_SetValues | Light_ConeFromAngles |
| +27c | float | how far it reaches; only used to work out +280 | Scene_Build | Scene_Build |
| +280 | float | fading at the reach, worked out: kinds 0 and 1 +268 / +27c, kind 2 the square of that. With +28d set the lamp only counts where its fading is above it | Scene_Build | Lights_ForObject, Lights_ForObjectPerCorner |
| +284 | float | how dark the shadow is: times the lamp's strength for the object, 1 = full | Scene_Build | Lights_ForObject |
| +288 | u8 | 1 = direction is taken from the lamp to the object, 0 = the lamp's own; a sun always uses its own | Scene_Build | Light_DirectionTo, Lights_Prepare |
| +289 | u8 | 1 = the fading counts, 0 = same strength at every distance (the WAY of fading is +28b) | Scene_Build | Lights_ForObject, Lights_Prepare |
| +28a | u8 | 1 = always counts: does not compete for one of the four places (three and two in the second way). It is still off with strength 0, wrong object bits, outside its cone or (with +289 and +28d) beyond its reach | Scene_Build | Lights_ForObject, Lights_ForObjectPerCorner |
| +28b | u8 | kind of FADING: 0 none, 1 r / sqrt(r + d * d) (sun: r / (r + t)), 2 r * r / (r * r + d * d). Sun, lamp or spot is +294 | Scene_Build | Lights_ForObject, Lights_Prepare |
| +28c | u8 | 1 = throws a shadow | Scene_Build | Lights_ForObject, Lights_Prepare |
| +28d | u8 | 1 = nothing beyond the reach (+280) | Scene_Build | Lights_ForObject, Lights_ForObjectPerCorner |
| +28e | u8 | only for a lamp of the second way (+294 bit 2): 1 = objects whose number has bit 0 get it in the ordinary way instead, once for the whole object. 0 in every file | Scene_Build | Lights_ForObject, Lights_ForObjectPerCorner, Lights_Prepare |
| +28f | u8 | 1 = the lamp is on in this picture (strength not 0) | Lights_Prepare | Lights_ForObject, Lights_ForObjectPerCorner, Lights_MarkInCone |
| +290 | u8 | 1 = the strongest such lamp gives the object one more direction (light list +350, marks +3d4 and +3d5). 0 in every file | Scene_Build | Lights_ForObject, Lights_Prepare |
| +291 | u8 | 1 = only figures at or below the lamp throw a shadow (heights grow downwards) | Scene_Build | Shadow_Draw, FloorShadow_Prepare |
| +294 | bits | 0-1: 0 sun, 1 lamp, 2 spot; bit 2 (value 4) second way of working it out, per corner | Scene_Build | Lights_ForObject, Lights_ForObjectPerCorner, Light_DirectionTo, Shadow_ForLamp |
| +298 | bits | which objects it lights (shares a bit with the object's +590); bits 0-7 from the file, bit 8 and up: one bit of its own for each spot of the second way, given anew | Scene_Build, Lights_MarkInCone | Lights_ForObject, Lights_ForObjectPerCorner |

Nothing used is left without a meaning here.

### 13b. Light list: [[37f250] + 4084], also [37f260]

| offset | type | meaning | written by | read by |
|---|---|---|---|---|
| +4 | ptr | last lamp | List_AddLast, List_Remove | List_AddLast |
| +8 | ptr | first lamp; the list itself is the end of the ring | List_AddFirst, List_Remove | Lights_Prepare, Lights_ForObject |
| +c | u32 | how many | List_AddLast, List_Remove | - |
| +10 | ptr | table 150c30 (at +10, not at +0) | Lights_Init, LightList_Destruct | - |
| +14-8b | - | update list, base class: +14 how many in each group, +5c to +74 as in the renderer; +78 table 150c68 of the entry by which the list itself hangs in the main update list | Lights_Init, LightList_Destruct | Engine_Shutdown |
| +310 | vec | colour of the room (light from everywhere), never below 0; when +3d7 is set, +390 is used in its place | MainLoop, Room_Update, Room_Start, Room_FadeAmbient, Motion_SetValues, MapMenu_Begin | Mesh_SetLight, Particles_SetLight, Room_Load |
| +320 | vec | factor, 1 at the start | Lights_Init | Lights_Prepare |
| +330 | vec | second factor, 1 at the start | Lights_Init | Lights_Prepare |
| +340 | vec | product of the two: every object's own colour (+580) is multiplied by it | Lights_Prepare | Mesh_SetLight, Particles_SetLight |
| +360 | vec | direction of the light from two sides (node 21 of a scene file) | Scene_Build | Lights_ForObject |
| +370 | vec | light from two sides: colour on the side turned against the direction +360 | Scene_Build, Motion_SetValues | Lights_SplitOpposing |
| +380 | vec | light from two sides: colour on the opposite side | Scene_Build, Motion_SetValues | Lights_SplitOpposing |
| +390 | vec | half of their sum, worked out; stands in for the colour of the room when +3d7 is set | Lights_SplitOpposing | Mesh_SetLight, Particles_SetLight |
| +3a0 | vec | half of their difference (+370 - +380), worked out: goes in as a fourth lamp whose cosine keeps its sign | Lights_SplitOpposing | Lights_ForObject |
| +3b0 | ptr | the view (object 14b): from its camera (+94) the lights are worked out | Game_Construct | Lights_Prepare |
| +3c8 | s32 | how many scenes with such a light are loaded | Scene_Build, Scene_DeleteObjects | Scene_DeleteObjects |
| +3cc | s16 | how many lamps are on (those of the second way only with +28e) | Lights_Prepare | Lights_ForObject |
| +3d2 | u8 | 1 = every object needs its own sum, 0 = all lamps are the same for all objects and the sum made once is used | Lights_Prepare | Lights_ForObject |
| +3d3 | u8 | 1 = there is a lamp of the second way (per corner) | Lights_Prepare | Mesh_SetLight, Particles_SetLight |
| +3d7 | u8 | 1 = the light from two sides is on, for EVERY object lit from this list: +390 replaces the colour of the room, +3a0 takes the fourth place, so only three lamps are left | Scene_Build | Lights_ForObject, Lights_Prepare, Mesh_SetLight, Particles_SetLight, Mesh_BuildPieceList |

Checked live (Ee1): one lamp in the list, +310 = 0.812, 0.863, 0.851.

## 14a. Renderer

[37f250] = 4938e0. Table 151030 stands at +10 (the first words are the list of objects). Constructor Renderer_Construct (1f5310).

| offset | type | meaning | written by | read by |
|---|---|---|---|---|
| +4 | ptr | last object | List_AddLast, List_Remove | Room_Load |
| +8 | ptr | first object; the renderer itself is the end of the ring | List_AddFirst, List_Remove | Models_CullAll, Renderer_FillSubPictures |
| +c | u32 | how many | List_AddLast, List_Remove | - |
| +10 | ptr | table 151030 | Renderer_Construct, Renderer_Destruct | CrossFadePicture_Setup, Draw_Setup |
| +14 | u32 x 11 | how many in each group (17 decimal) | UpdateList_AddFirst, UpdateList_Remove | UpdateList_Sort |
| +6c | ptr | table of the objects while the list is walked, else 0 (+5c place in it, -1 = not walked; +60 how many; +68 fixed table) | UpdateAll | UpdateList_Remove |
| +70 | ptr | second list that is walked together with this one, after it in each group; 0 = none (+74 = the list that has taken this one in) | HairList_SetNextList (1b3dd0) | UpdateAll, UpdateList_Sort |
| +78 | ptr | list that is drawn | Renderer_Frame, Renderer_Construct | Renderer_BuildPackets, Renderer_SendSecond |
| +7c | ptr | candidates, room for 800: what Models_CullAll found in the picture; how many = +fa00 | Renderer_Construct (memory), Models_CullAll | Renderer_OrderPicture, Renderer_CullByView, Renderer_CullByOccluders |
| +80 | ptr x 800 x 2 | two lists of objects to draw, one for each half of the double buffer | Renderer_OrderAll | Renderer_Frame |
| +4080 | ptr | view, object 14b | Engine_Init, Game_Construct | BlindMosaic_Update, BlindEnd_Place |
| +4084 | ptr | light list, object 13b | Game_Construct, Renderer_Construct | Renderer_BuildPackets |
| +4088 | ptr | screen, object 15 | Renderer_SetScreen | Object_Sent, Renderer_CloseSubPicture |
| +408c | u32 | objects of pass 0: place of the last one + 1; nobody reads it | Renderer_BuildPackets, Renderer_Frame | - |
| +4090 | s32 | set to -1 before pass 0 is built, nobody reads it | Renderer_BuildPackets | - |
| +4094 | u32 | how many are drawn now, 0 again after the wait | Renderer_Frame, Renderer_Wait | Renderer_BuildPackets, Renderer_SendSecond, Renderer_Frame |
| +4098 | u32 | length of the first list | Renderer_OrderAll, MainLoop (0 at a reset) | Renderer_Frame |
| +409c | u32 | length of the second list | Renderer_OrderAll, MainLoop (0 at a reset) | Renderer_Frame |
| +40a4 | u32 | time the drawing took so far, in counts of the timer 10000000: until the last object of pass 0, then of pass 1; nobody reads it | Object_Sent, Renderer_Frame | - |
| +40a8 | ptr | last object of pass 0 | Object_Sent, Renderer_BuildPackets | Object_Sent, Renderer_SendSecond |
| +40ac | ptr | last object of pass 1 | Renderer_SendSecond | Object_Sent |
| +40b0 | u32 | objects of pass 1: place of the last one + 1; nobody reads it | Renderer_SendSecond, Renderer_Frame | - |
| +40b8 | float | 0.25: an object with marks 2 and 800 (+6c) fades out below this measure of how squarely its front faces the viewer; opacity = measure / 0.25 | Renderer_Construct | Models_CullAll |
| +40c0 | u32 | timer when the first object of pass 0 was sent | Renderer_BuildPackets, Renderer_Frame | Object_Sent |
| +40c4 | u32 | blanks since the picture was sent, counted to 2: from then on the sound thread waits until the drawing is over | Sound_PumpInBlank, Renderer_Wait | Sound_PumpInBlank |
| +40c8 | u8 | pass 0 runs | Object_Sent, Renderer_BuildPackets | Renderer_SendSecond, Renderer_Wait |
| +40c9 | u8 | pass 1 runs | Object_Sent, Renderer_SendSecond | Renderer_Wait |
| +40ca | u8 | packets are being built | Renderer_BuildPackets, Renderer_Frame | Renderer_Wait |
| +40cc | u8 | 1 = the after-image comes behind the layers 0-3, 0 = behind layer 6 | Screen_SetUsualFeedback, Renderer_Construct | Renderer_OrderPicture |
| +40cd | u8 | 1 = the copy of the picture and layer 8 come behind layer 4, 0 = behind layer 7 | Renderer_Construct | Renderer_OrderPicture |
| +40ce | u8 | 1 = objects without a layer that have +66 set go into layer 0 | Game_Construct, Renderer_Construct | Renderer_OrderPicture |
| +40cf | u8 | scratchpad is in use | Renderer_BuildPackets | Renderer_BuildPackets |
| +40d1 | u8 | list that is being written, 0 or 1; turned over when Renderer_Frame takes the other one | Renderer_Frame, Renderer_Construct | Renderer_OrderAll, Renderer_Frame |
| +40d4 | ptr | picture memory object, kept while its copy in the scratchpad is used | Renderer_BuildPackets | Renderer_BuildPackets |
| +40d8 | - | list of invisible rectangles that hide what is behind them (occluders; table 150eb0 at +40e8, +40e4 how many) | Scene_Build, Scene_BuildShared | Renderer_CullByOccluders, Models_CullAll |
| +4150 | ptr x 80 | occluders chosen for this picture, at most 1a | Occluders_Choose | Renderer_CullByOccluders |
| +4350 | float | depth of the nearest chosen occluder: objects nearer than that are not tested | Occluders_Choose | Renderer_CullByOccluders |
| +4360 | mtx | from the world to the camera, x and y times the camera's +278 | Models_CullAll | Models_CullAll, Renderer_CullByOccluders |
| +43a0 | ptr | bounding balls of the candidates (vec x 800), only while the picture is culled and there are occluders, else 0 | Models_CullAll | Renderer_CullByOccluders |
| +43a4 | ptr | s16 x 800: which ball belongs to which candidate | Models_CullAll, Renderer_CullByView | Renderer_CullByOccluders |
| +43a8 | ptr x d | the 13 layers (decimal): places in the scratchpad, sizes from table 328d90 | Renderer_Construct | Renderer_OrderPicture |
| +43e0 | ptr | order of the main picture while there are sub-pictures (ptr x 800), else 0 | Renderer_FillSubPictures | Renderer_OrderAll |
| +43e4 | ptr x 20 | order of the objects of each of the 32 sub-pictures (ptr x 800 each), 0 = that one is not in use | Renderer_FillSubPictures | Renderer_OrderAll, Renderer_Destruct |
| +4464 | ptr | copy of the picture, class ScreenCopy: its +9c = 1 asks for one in this round, +9d = its size | Renderer_Construct | Particles_Update, Renderer_OrderPicture |
| +4468 | ptr | marker in the packets, comes right behind layer 8 | Renderer_Construct | Renderer_OrderPicture, Renderer_Destruct |
| +446c | ptr | object that clears the alpha of the picture before layer 7, only when a glow is on that works by marks | Renderer_Construct | Renderer_OrderPicture, Renderer_SetScreen |
| +4470 | ptr | soft glow | Renderer_Construct | MapMenu_Begin, PauseMenu_Begin |
| +4474 | ptr | bright glow | Renderer_Construct | MapMenu_Begin, PauseMenu_Begin |
| +4478 | ptr | after-image | Renderer_Construct | Renderer_OrderPicture, Renderer_SetScreen |
| +447c | ptr | lens blur | Renderer_Construct | Renderer_OrderPicture, Renderer_SetScreen |
| +4480 | 9c x 20 | views of the sub-pictures (as 14b) | Renderer_Construct | Renderer_Destruct |
| +5800 | 180 x 20 | objects that begin a sub-picture (class SubPictureStart); +69 its number, from 1 | Renderer_Construct | Renderer_OrderAll |
| +8800 | 160 x 20 | objects that end a sub-picture (class SubPictureEnd); +69 its number, from 1 | Renderer_Construct | Renderer_OrderAll |
| +b400 | 68 x 20 | descriptions of the sub-pictures, 0 = not in use: +0 width = height, +4 its view, +10 and +3c mark 4d6c5073, +14 and +40 number, +30 pointer to +38, +58 and +5a size as a picture head, +5c bytes (2 a point), +66 and +67 size as a power of two | Renderer_SetSubPicture | Renderer_OpenSubPicture, Renderer_FillSubPictures, Renderer_SubPictureWindow |
| +c100 | ptr x 20 | cameras of the sub-pictures | Renderer_Construct | Renderer_Construct, Renderer_Destruct |
| +c1c0 | 100 x 20 | tags and drawing registers for the start of a sub-picture | Renderer_Construct, Renderer_OpenSubPicture | - |
| +e1c0 | 60 x 40 | tags and drawing registers of the sub-pictures: the first 20 by number for the start, the next 20 for the end | Renderer_Construct, Renderer_OpenSubPicture, Renderer_CloseSubPicture | - |
| +fa00 | u32 | how many candidates (+7c) | Models_CullAll, Renderer_CullByView, Renderer_CullByOccluders | Renderer_OrderPicture |

+4090 is always -1 and nobody reads it. +40a0, +40b4 and +40cb are only set to 0, nobody reads them.
+40d0 (u8, 1 at the start): 1 = objects whose turned box is outside the view are left out (Renderer_CullByView). +40d2 (u8, 0 at the start, nobody changes it): occluders are only used while it is 0 or 1 (Models_CullAll).
+b40c to +b468 are no fields of the renderer: they lie in the first description at +b400, which looks like the head of a picture file, and are used by functions that get it as a picture (Mesh_LoadAllPictures, PictureMemory_Take, Projector_MakeMatrix). +40e8 and +40f8 belong to the list at +40d8.
Checked live (Cj1): +4080 = 4d7fb0 = [model + 30]; +4084 = 4d7bb0; +4088 = 45a900 = [37f2b8]; +40b8 = 0.25; +40d0 word 0d000001.

### 14b. View: [[37f250] + 4080]

Size 9c. Table 14ea70 at +10, second table 14eaa8 at +78. Constructor View_Construct (1b61b0). 37f268 is the view of the room, 37f278 a second one for flat things.

| offset | type | meaning | written by | read by |
|---|---|---|---|---|
| +0-8b | - | update list, base class; +78 the entry by which it hangs in the main update list | View_Construct, View_Destroy | - |
| +8c | ptr | screen; 0 = View_Update takes the renderer's (+4088) | View_SetFarBlur, View_SetScreen, View_Update | View_Update |
| +90 | ptr | measures the focus (class FocusMeter), made when the camera's +3df asks for it | View_Update | View_SetScreen, View_Update |
| +94 | ptr | camera that is drawn | Camera_Choose, Camera_Reset | BlindMosaic_Update, View_Update |
| +98 | u8 | 1 = the camera's packets for this picture are written | View_WritePackets, View_Update (0) | Renderer_BuildPackets |
| +99 | u8 | older blur of the distance (screen +3e7c) is on. The game only calls View_SetFarBlur with 0 (Camera_Reset), so it never is; the blur one sees is the renderer's +447c | View_SetFarBlur | View_Update, SoftFocusDraw_Build |
| +9a | u8 | also blur what is nearer than the sharp distance | View_SetFarBlur | View_Update |
| +9b | u8 | how many steps the blur has | View_SetFarBlur | View_Update |


## 15. Screen

[37f2b8] = 45a900. Size 3f10. Table 14e3f0 at +3f0c. Constructor Screen_Construct (12a2f0). The game sets it up in the scaled way (+3c76 = 1, 0.9 and 1.85): drawing buffer 240 x 1a0, copied to a TV picture 280 x e0. What only belongs to the direct way (+3e4c to +3e58, +3e66, +3e68) then does nothing.

| offset | type | meaning | written by | read by |
|---|---|---|---|---|
| +0 | 28 x 3 | output values, one set for each picture buffer; +78: 10 x 3, the same for the second circuit (+3e64) | Screen_SetOutput, Screen_SetUpDisplay | Screen_Present, Screen_VBlank |
| +a8 | 28 x 3 | second form of the output values (one mixed picture), used when +3e66 is on; +120: 10 x 3 for the second circuit | Screen_SetUpDisplay, Screen_VBlank | Screen_Present, Screen_VBlank |
| +150 | 510 x 3 | packets at the start of a picture, sets at +150, +660 and +b70 for up to three buffers. In the scaled way +150 is the drawing buffer and +660 the TV picture as the target of the copy | Screen_SetUpDrawing, Screen_SetUpDisplay, Screen_Start | Screen_Present, Screen_DrawWord |
| +260 | - | wipe packets, further sets at +770 and +c80 | Screen_MakeWipePacket | - |
| +1080 | 110 x 2 | drawing registers of the buffers +150 and +660 without the wipe; used for late packets that are marked | Screen_Start, Screen_SetUpDisplay, Screen_WaitPicture | Screen_QueueLatePackets |
| +12a0 | a70 x 4 | four pictures; in each +10 output values, +30 drawing registers, +a50 used, +a51 shown on circuit 1, +a52 field, +a53 copied from a buffer of its own, +a54 the blank handler shows it on circuit 1 as well, +a55 gets a copy of its own, +a56 takes picture memory of its own, +a57 its copy was sent, +a58 format, +a5a width, +a5c height, +a5e to +a64 (x, y, width, height) the part of the drawing buffer it shows. The game uses 0 (field 1) and 1 (field 0) | Screen_SetView, Screen_SetViewSource, Screen_SetUpDrawing, Screen_Present | Screen_Present, Screen_VBlank, Screen_MakeCopyPackets |
| +3c60 | float | size of the drawing against the TV picture, across: 0.9 | Screen_SetScale | DebugText_SetPlace, Screen_WorkOutDrawSize |
| +3c64 | float | the same downwards: 1.85 | Screen_SetScale | DebugText_SetPlace, Screen_WorkOutDrawSize |
| +3c68 | s16 | picture: width 280 | Screen_SetUpDrawing | Draw_FitScreen, Screen_GetScale |
| +3c6a | s16 | picture: height e0 | Screen_SetUpDrawing | Screen_GetScale, Screen_MakeCopyPackets |
| +3c6c | s16 | drawing buffer: width 240 | Screen_WorkOutDrawSize | Camera_SetShape, Camera_SetUsualLens |
| +3c6e | s16 | drawing buffer: height 1a0 | Screen_WorkOutDrawSize | Camera_SetShape, Camera_SetUsualLens |
| +3c70 | s16 | colour format of the drawing buffer; -1 = the same as the TV picture, replaced by it in Screen_SetUpDrawing | Screen_SetScale, Screen_SetUpDrawing | Screen_MakeCopyPackets, Screen_MakeSoftFocus |
| +3c72 | s16 | depth test (the game: 2), 0 = no depth buffer | Screen_SetUpDrawing | Screen_SetUpDisplay |
| +3c74 | s16 | format of the depth buffer: 30 = 32 bit, 31 = 24 bit (the game), else 16 bit | Screen_SetUpDrawing | Screen_MakeCopyPackets, Screen_MakeSoftFocus |
| +3c76 | u8 | the scaled way is on | Screen_SetScale | Screen_Present, Screen_RemakeCopies |
| +3c77 | u8 | the copies are smoothed | Screen_SetScale | Screen_WriteCopy |
| +3c78 | u32 | first free page of the picture memory | Screen_SetUpDrawing | Screen_Create, Engine_Init |
| +3c7c | u32 | page of the depth buffer | Screen_Create, Screen_Start | Screen_SetUpDisplay, Screen_SetUpDrawing |
| +3c80 | u32 | how many pages the depth buffer takes | Screen_SetUpDrawing | Screen_SetUpDisplay, Screen_SetUpDrawing |
| +3c84 | ptr | queue of the picture channel | Screen_Present | Screen_QueueLatePackets, Screen_QueueSoftFocus |
| +3c88 | ptr | soft focus: first buffer | Screen_SetSoftFocus | Screen_MakeSoftFocus, Screen_SetSoftFocus |
| +3c8c | ptr | soft focus: second buffer | Screen_SetSoftFocus | Screen_SetSoftFocus |
| +3c90 | s32 x 2 | soft focus: length of what is in each buffer, in blocks of 10 bytes | Screen_MakeSoftFocus | SoftFocusDraw_Build |
| +3c98 | ptr x 2 | soft focus: packet to send, 0 once it is queued | SoftFocusDraw_Build, Screen_QueueSoftFocus | Screen_QueueSoftFocus |
| +3ca0 | s32 x 2 | soft focus: length of that packet | SoftFocusDraw_Build | Screen_QueueSoftFocus |
| +3ca8 | ptr x 2 | soft focus: packet that is ready, 0 once it was taken | Screen_MakeSoftFocus, SoftFocusDraw_Build | SoftFocusDraw_Build |
| +3cb0 | u8 | soft focus: which packet was made last | Screen_MakeSoftFocus | Screen_MakeSoftFocus, SoftFocusDraw_Build |
| +3cb1 | u8 | soft focus: which packet is sent | SoftFocusDraw_Build | Screen_QueueSoftFocus |
| +3cb4-3d43 | ptr x 12 x 2 | buffers for copy packets, 530 bytes each, two sets: 0, 1 the finished picture, 2-5 the four pictures, 6 and on +3e78 | Screen_Start | Screen_MakeCopyPackets, Screen_Present |
| +3d44-3dd3 | s32 x 12 x 2 | lengths of those copy packets | Screen_MakeCopyPackets | Screen_Present, Screen_VBlank |
| +3dd4 | u32 | which of two sets of copy packets | Screen_MakeCopyPackets | Screen_MakeCopyPackets, Screen_Present |
| +3dd8-3e0f | ptr | late packets, for each set and field: +3dd8 start, +3de8 list of packets, +3df8 list of lengths; +3e08 marks of each set. All stay 0: nobody in the game gives them memory, so there are no late packets | Screen_Construct | Screen_Present, Screen_QueueLatePackets |
| +3e10 | s32 | most late packets, always 0 | Screen_Construct | Screen_ClearLatePackets |
| +3e14 | s32 | how many late packets there are | Screen_ClearLatePackets | Screen_Present |
| +3e18 | u32 | set of late packets that is being filled | Screen_Present | Screen_Present, Screen_ClearLatePackets |
| +3e20 | ptr | late packets: place to write, field 0 | Screen_ClearLatePackets | - |
| +3e24 | ptr | late packets: place to write, field 1 | Screen_ClearLatePackets | - |
| +3e28 | u32 | set of late packets that is being sent | Screen_Present | Screen_QueueLatePackets |
| +3e2c | s32 | how many late packets are being sent | Screen_Present | Screen_QueueLatePackets |
| +3e30 | u8 | who sends the late packets of the second field: 1 Screen_Present, 2 the blank handler; no writer found | - | Screen_Present, Screen_VBlank |
| +3e34 | ptr | fade: packet, sent when +3e48 is on. Always 0 in the game, so this fade is never used and Screen_SetFade does nothing | Screen_Construct | Screen_Present, Screen_VBlank, Screen_SetFade |
| +3e38 | ptr | fade: place of the colour in the packet | - | Screen_SetFade |
| +3e3c | s32 | fade: length of the packet | - | Screen_Present, Screen_VBlank |
| +3e40 | s32 | fade: level, 16.16; its whole part becomes the opacity of the colour | Screen_SetFade | Screen_SetFade |
| +3e44 | u32 | fade: colour (red, green, blue in bits 0-17); no writer found | - | Screen_SetFade |
| +3e48 | u8 | fade is on; always 0 in the game | Screen_Construct | Screen_Present, Screen_VBlank |
| +3e4c | s32 | field or circuit after the last wait, only set in the direct way; Shadow_Packet moves its picture by half a line when it is not 0. +3e50 the opposite of the field, nobody reads it | Screen_Start, Screen_WaitPicture | Shadow_Packet |
| +3e54 | s32 x 2 | direct way: which set of output values (+0 or +a8) each field shows | Screen_Start, Screen_WaitPicture | Screen_VBlank |
| +3e5c | s32 | how many picture buffers: 2 or 3 (the game: 2) | Screen_Start | Screen_Present, Screen_SetUpDrawing |
| +3e60 | u32 | how the two circuits are mixed (0-ff), 80 more in the other field | Screen_SetUpDisplay | Screen_VBlank |
| +3e64 | u8 | both circuits are used; always 0, nobody sets it | Screen_Start | Screen_Present, Screen_SetOutput |
| +3e65 | u8 | direct way: 1 = the blank handler sets the output, 0 = Screen_Present does | Pad_SetScreen, Screen_SetScale | Screen_Present, Screen_WaitPicture |
| +3e66 | u8 | the output values at +a8 are used (not in the scaled way); always 0, only Screen_SetScale writes it | Screen_SetScale | Screen_Present, Screen_VBlank |
| +3e67 | u8 | scaled way: the finished picture is copied (0 = no copy is sent); always 1 | Screen_Construct | Screen_Present |
| +3e68 | u8 | pictures until +3e66 counts, goes down | Screen_SetScale, Screen_WaitPicture | Screen_Present, Screen_VBlank |
| +3e6a | u8 | a picture is finished | Object_Sent, Renderer_SendSecond, Screen_Present (0) | Screen_VBlank |
| +3e6b | u8 | the game waits for the blank: the handler sends nothing | Screen_WaitPicture, Screen_Present (0) | Screen_VBlank |
| +3e6c | u8 | 1 = the copy is mixed with what the TV picture held before (after-image), 0 = it replaces it | Cmd68_ScreenLook, Game_Reset (0) | Screen_MakeCopyPackets |
| +3e6d | u8 | buffer that is drawn in | Screen_Present | Screen_DrawBuffer, Screen_DrawWord |
| +3e70 | float | share of the new picture when +3e6c is on: 1.0 = only the new one, 0 = only the old one. Without +3e6c it does nothing, so the 0 at the start is harmless | Cmd68_ScreenLook, Game_Reset (0) | Screen_MakeCopyPackets |
| +3e74 | u32 | colour for clearing, bytes red, green, blue, opacity; nobody reads it, the colour itself is written into the wipe packets | Screen_SetClearColour | - |
| +3e78 | s16 | how many further pieces are copied; always 0 | Screen_Start | Screen_Present |
| +3e7a | s16 | set in which they lie | Screen_Start | Screen_Present |
| +3e7c | u8 | soft focus: on. The game never switches it on (see view +99) | Screen_SetSoftFocus | Screen_MakeSoftFocus |
| +3e7d | u8 | soft focus: by depth: each copy is drawn only beyond its depth (+3e8c), marked in a step of its own before; 0 = over the whole picture | Screen_SetSoftFocus | Screen_MakeSoftFocus |
| +3e7e | u8 | soft focus: also what is nearer | Screen_SetSoftFocus | Screen_MakeSoftFocus |
| +3e7f | s8 | soft focus: how many copies, at most 6 | Screen_SetSoftFocus | Screen_MakeSoftFocus |
| +3e80 | float | soft focus: shift of the first copy | Screen_SetSoftFocus | Screen_MakeSoftFocus |
| +3e84 | float | soft focus: shift of the last copy | Screen_SetSoftFocus | Screen_MakeSoftFocus |
| +3e88 | u32 | soft focus: depth value for the near side, efffff | Screen_SetSoftFocus | Screen_MakeSoftFocus |
| +3e8c-3ecb | s32 x 10 | soft focus: depth from which each copy counts, far side | View_Update | Screen_MakeSoftFocus |
| +3ecc-3f0b | s32 x 10 | soft focus: the same for the near side | View_Update | Screen_MakeSoftFocus |
| +3f0c | ptr | table 14e3f0 | Screen_Destroy | Game_Main, Screen_Create |

Nothing used is left without a meaning here. +3e58 is the second word of +3e54; +3e69 = field that was shown last, turned over by Screen_WaitPicture.
Other offsets of this block were not listed by the program search.
Checked live (Ee1): 0.9, 1.85, 280, e0, 240, 1a0, +3c78 = 176, +3c80 = 75, +3c84 = 48f700.

## 16. Window list

[37fea0] = 681b90.

| offset | type | meaning | written by | read by |
|---|---|---|---|---|
| +0 | ptr | first window; the list itself is the end of the ring | RingList_DeleteAll, Window_Open | World_Update, Window_Tell, Window_CloseProgram |
| +4 | ptr | table 1553d0 (the end of the ring) | - | - |
| +8 | u32 | how many windows | Window_Open, World_Update, RingList_DeleteAll | ScreenState_NoteWindows |
| +c | ptr | table 155fe0 of the list | - | World_Update, Window_Tell, Window_Open, Window_CloseProgram |

Nothing used is left without a meaning here.

### 16b. Window

Size 38 and more in windows of the game. Table 158310 (others for each window). Constructor Window_Construct. The list also holds things that are no such window and have no page: place name (window 5), name plate (156e60), figure in the scene (window 15), question (1577a0), black bars (1577d0), hit numbers (160c80).

| offset | type | meaning | written by | read by |
|---|---|---|---|---|
| +0 | ptr | next window | Window_Construct | Window_Tell, World_Update |
| +4 | ptr | table | Window_Construct | MemberPointer_Call |
| +8 | ptr | page, 0 = not made yet | Window_Construct, Window_Destruct | Window_ComeIn, Window_EnsurePage |
| +c | s32 | 1 = is to be shown, 2 = shown, -1 = is to be hidden, -2 = hidden | Window_Show, Window_Hide, Window_Construct | Window_Update, Window_Show, Window_AnswerState |
| +10 | s32 | 1 = is to come in, 2 = is in, -1 = is to go out, -2 = is out; 0 at the start | Window_ComeIn, Window_GoOut | Window_Update, Window_ComeIn |
| +14 | s32 | answer that order 5 asks for (the choice), 0 from coming in on; -1 = none, also set when the last widget of the page is gone | Window_ComeIn, Window_Update | Window_Tell14 (302430), Window_Update |
| +18 | s32 | answer that order 6 asks for, 0 at the start | Window_Construct, BoxPage_Collect | Window_Tell18 (302460) |
| +1c | s32 | answer that order 3e8 asks for, -1 at the start | Window_Construct | Window_Tell1c (302480) |
| +20 | s32 | answer that order 3e9 asks for, -1 at the start | Window_Construct | Window_Tell20 (3024a0) |
| +24 | u32 | most widgets the page had so far; back to 0 when only the menu's own (2, or none without a menu) are left | Window_Update, Window_Construct | Window_Update |
| +28 | 3 words | step that runs now (pointer to a member function) | Window_Update, Window_Construct | Window_Update |
| +34 | bits | 0 its files are there, 1 held: its step does not run, 2 look for replaced files | Window_StepLoad (0), Window_Hold and Window_GoOn (1), Window_FilesReady and Window_OnClose (2) | Window_Update, Window_ComeIn, Window_AnswerState |

Nothing used is left without a meaning here.

## 17. Page: [window + 8]

Size 2a8 and more. Tables 158430 at +c, 158498 at +29c. Constructor Page_Construct. docs/systems.md, docs/widgets.md.

| offset | type | meaning | written by | read by |
|---|---|---|---|---|
| +0 | ptr | first widget; the page itself is the end of the ring | Page_AddWidget, Page_TakeOut | FieldPage_UpdateWidgets, Window_Show |
| +4 | ptr | table 1553d0 (the end of the ring) | PageWidgets_Destruct | - |
| +8 | u32 | how many widgets | Page_AddWidget, Page_TakeOut | Window_Update |
| +c | ptr | table of the page, 158430 (first the one of the widget list, 158570) | Page_Construct, PageWidgets_Destruct | BattleMenu_GiveCommand, BattleMenu_StartLink |
| +10 | ptr | the text side of the page: points to page + 29c, NOT to the page itself. Widgets ask it for texts, pictures and the menu | Page_Construct | Page_AddWidget, BattlePage_AddWidget |
| +14 | u32 | ffff; no reader found | Page_Construct | - |
| +18 | u32 | bit map of the owner numbers of texts and pictures: how many numbers, 8 | Window_EnsurePage | Widget_LetterOwner |
| +1c | u32 | the same map: how many words of 8 bytes, 1 | Window_EnsurePage | - |
| +20 | ptr | its bits, 1 = in use | Window_EnsurePage, Page_Construct (0) | Widget_LetterOwner, Widget_ReleaseLettersNow |
| +24 | u8 | 1 = its bits belong to somebody else and are not freed; always 0 | Page_Construct, Window_EnsurePage | Page_Destruct, PageWidgets_Destruct |
| +28 | ptr | its table 14faa0 | Page_Construct, PageWidgets_Destruct | - |
| +2c | s32 | first owner number, 30, added to the place in the map: numbers 30 to 37 (hex) | Window_EnsurePage | Widget_LetterOwner, Widget_ReleaseLettersNow |
| +30 | u8 | the map can be used, 0 = no numbers are given | Window_EnsurePage (1), Page_Construct (0) | Widget_LetterOwner |
| +34 | c x 33 | files it needs: +0 u8 kind: 1 flat picture (+2 place, +4 number), 2 picture (+2 place, +4 and +8 its numbers), 4 text (+8 object), 8 pack (+8 object); +1 u8 state: 1 ordered, 2 seen by the wait, 3 freed, 4 could not be ordered, is tried again every round | Page_NeedPack, Page_NeedPicture, Page_NeedFlatPicture, Page_NeedText | Page_FilesPending |
| +298 | u32 | how many files | Page_NeedFlatPicture, Page_NeedPack, Page_NeedPicture, Page_NeedText | Page_FilesPending, Page_NeedPack |
| +29c | ptr | table 158498 of the text side, the second base class, which begins here | Page_Construct | - |
| +2a0 | ptr | its window | Window_EnsurePage, Page_Construct (0) | BoxPage_Collect, Page_Window |
| +2a4 | ptr | its menu, 0 = none | FieldPage_MakeCursor, Page_Construct (0) | FieldPage_MakeCursor, Window_Update |

Used, not understood: none. +14 is only written.
Checked live: for 8 pages in Cj1, Ee1, ev60b and ev67 [page + 2a0] is the window it was found from.

## 18. Widget

Ring from [page + 0]. Size d0. Table 158bd0. Constructor Widget_ConstructBase.

| offset | type | meaning | written by | read by |
|---|---|---|---|---|
| +0 | ptr | next widget | Widget_ConstructBase | FieldPage_UpdateWidgets, Widget_Build |
| +4 | ptr | table | MenuPartyStrip_Create, CommonPicture_Construct | DamageTotal_Count, FieldPage_UpdateWidgets |
| +8 | bits | start of the order for the animation player (+8 to +2f): bit 0 = the first picture is shown at once; an animation that is over with it is not kept, any other goes on; bit 1 = +c is a pointer to the file; bit 2 = +14 are sprites, not a list of pointers to sprites | Page_AddWidget, Widget_Build | Animation_Setup, Animation_Start |
| +c | u16 | place of the picture file (from the page's text side, method 0), or with bit 1 of +8 a pointer | Page_AddWidget | Animation_Setup, Animation_Start |
| +e | u16 | which animation of the file | Widget_Animate | Animation_Setup, Animation_Start |
| +10-2f | - | rest of the order: +10 ptr layer, 0 = one is made; +14 ptr sprites, +18 u16 how many, 0 = they are made; +1c s16 upper half of the animation's number; +20 s16 place of the texture (-1 = the one the layer has); +24 s32 drawing order of the layer (-1 = leave it); +28 s32 how many times more it is repeated (-1 = for ever); +2c, +2e s16 where | Widget_Animate, Widget_Build | Animation_Setup, Animation_Start |
| +30 | s32 | shift for the wide picture that is contained in +2c | Widget_Animate, Widget_Build | Widget_Animate |
| +34 | u32 x 10 | numbers of the running animations (16 decimal), 0 = free | Widget_Animate, Widget_StopAnimations, Widget_IsAnimating | Widget_NextAnimation, Widget_StopAnimations |
| +74 | u32 x 8 | animations that wait, a ring (at most 7): which one | Widget_Animate | Widget_NextAnimation |
| +94 | u32 | first waiting | Widget_NextAnimation, Widget_StopAnimations | DamageTotal_Count, Widget_Animate |
| +98 | u32 | first free; equal to +94 = none waits | Widget_Animate, Widget_StopAnimations | DamageTotal_Count, Widget_Animate |
| +9c | u32 | first of the 16 places that may be used without being asked for, 0; 6 in the party bar | Widget_ConstructBase | Widget_Animate |
| +a0 | ptr | table of pointers to its parts | Widget_Build, Widget_DropContents | Widget_Show, Widget_Build |
| +a4 | s32 x 4 | owner numbers of its letters (30 to 37 hex), -1 = none yet | Widget_LetterOwner, Widget_ReleaseLettersNow | Widget_LetterOwner, Widget_ReleaseLettersNow |
| +b4 | u32 | how many parts | Widget_Build, Widget_ConstructBase | Widget_Animate, Widget_Build |
| +b8 | bits | 0 an animation is running, 1 deletes itself when the animation is over, 2 shown, 3 held back (not shown, animations stand still) while another widget of its kind that is not held back is on the page, 4 is shown when the picture of part 1 is there | Widget_Animate, Widget_Build | Widget_NextAnimation, Widget_Show |
| +bc | ptr | its layer in the drawing object | Widget_Build, Widget_DropContents | Widget_DropContents |
| +c0 | ptr | its sprites | Widget_Build, Widget_DropContents | Widget_Build, Widget_DropContents |
| +c4 | ptr | its page | Page_AddWidget, Page_TakeOut | Menu_Build, ResultPeople_LevelUp |
| +c8 | ptr | text side of its page: the value of [page + 10], that is page + 29c | Page_AddWidget, Widget_ConstructBase | Widget_FindFocus, Widget_DestructFull |
| +cc | ptr | fades | Widget_AddFade, Widget_DropFades | Widget_AddFade, Widget_FindFade |


### 18b. Widget with calls

Table 158a10. Constructor Widget_ConstructFull. +0 to +cf as above.

| offset | type | meaning | written by | read by |
|---|---|---|---|---|
| +d0 | ptr | second table, 158a3c | Widget_ConstructFull | - |
| +d4 | s32 | number (+18 of the menu's entry) on which the hand shall begin, -1 = none; back to -1 once it was looked for. No such entry = the first one | Widget_ConstructFull, Widget_FindFocus | Widget_FindFocus |
| +d8 | u8 | it is on: answers to the buttons and calls method 35, 1 | Widget_ConstructFull | Widget_UpdateFull, Menu_Update |
| +dc | ptr | its scroll bar, 0 = none | Widget_SetScrollBar, Widget_ConstructFull | Widget_ScrollTo, Widget_SetScrollBar |
| +e0 | ptr | bar over the chosen part (class 158b00), made together with the widget | Widget_BuildFull, Widget_ConstructFull | Widget_ShowFull, Widget_DestructFull |

Nothing used is left without a meaning here.

### 18c. List

Table 158910. Size 100. Constructor MenuList_Construct. +0 to +e3 as above.

| offset | type | meaning | written by | read by |
|---|---|---|---|---|
| +e4 | ptr | third table, 1589c8: 0 is it still moving, 1 a line down, 2 a line up, 3 a page up, 4 a page down, 5 after the movement. The menu calls them (menu +474) | MenuList_Construct | Menu_Update |
| +e8 | u32 | first line that is shown | MenuList_ScrollDown, MenuList_ScrollUp, MenuList_PageDown, MenuList_PageUp | MenuList_ScrollDown, MenuList_EntryChosen |
| +ec | u32 | how many lines the whole list has | MenuList_Construct (0), then the page that owns the list | MenuList_ScrollDown, MenuList_ScrollUp |
| +f0 | u32 | lines on the page | MenuList_Construct (0), then the page that owns the list | MenuList_ScrollDown, MenuList_ScrollUp |
| +f4 | s32 | animation that is played when it scrolls down | MenuList_Construct (0), then the page that owns the list | MenuList_ScrollDown |
| +f8 | s32 | animation that is played when it scrolls up | MenuList_Construct (0), then the page that owns the list | MenuList_ScrollUp |
| +fc | s32 | animation that is played when a movement is over, by a line or by a page | MenuList_Construct (0), then the page that owns the list | MenuList_AfterMove |

Nothing used is left without a meaning here.

## 19. Menu: [page + 2a4]

Table 158b30. Constructor Menu_Construct. It is a widget with calls that leads through the others.

| offset | type | meaning | written by | read by |
|---|---|---|---|---|
| +d0 | ptr | second table, 158b5c | Menu_Construct | Menu_Update |
| +d4 | 1c x 20 | 32 entries: +0 widget, +4 part, +8 up, +c down, +10 left, +14 right, +18 number | GotSwap_FillEntriesOwn, HowMany_Enter | Menu_DropWidget, Menu_GoTo |
| +454 | u32 | how many entries | Menu_AddEntry, Menu_Clear | Menu_AddEntry, Menu_DropWidget |
| +458 | ptr | chosen entry | Menu_GoTo, Menu_Clear | Menu_GoTo, Menu_HandPlace |
| +45c | ptr | curve of the hand's way, across | Menu_GoTo, Menu_StopMove | Menu_Update, Menu_StopMove |
| +460 | ptr | curve of the hand's way, down | Menu_GoTo, Menu_StopMove | Menu_Update, Menu_StopMove |
| +464 | float | time left of the hand's way, in 1/60 s; a move takes 6 | Menu_GoTo, Menu_StopMove | Menu_Update |
| +468 | float | place of the hand, across | Menu_PlaceHand | Menu_GoTo, Menu_Update |
| +46c | float | place of the hand, down | Menu_PlaceHand | Menu_GoTo, Menu_Update |
| +470 | u8 | locked: no moving | Menu_Construct, the pages (ShopList_Button, BoxList_Pressed) | Menu_GoTo, Menu_Update |
| +471 | u8 | deaf: no buttons | Menu_Construct, PauseMenu_Build | Menu_ReadPad, Menu_Update |
| +474 | ptr | object with the calls for scrolling | Menu_SetScrollList, Menu_DropCallback | Menu_Update |
| +478 | ptr | top entry of the page: up from here scrolls | Menu_SetScrollList | Menu_Update |
| +47c | ptr | bottom entry of the page: down from here scrolls | Menu_SetScrollList | Menu_Update |
| +480 | u8 | the list is moving | Menu_Update, Menu_DropCallback, Menu_Construct | Menu_ReadPad, Menu_Update |
| +481 | u8 | the next move of the hand takes no time (first one) | Menu_Construct, Menu_GoTo | Menu_GoTo |
| +482 | u16 | buttons: down. Nobody was found who reads it | Menu_ReadPad | - |
| +484 | u16 | buttons: pressed and repeated (after 12 pictures, then every 3). Nobody was found who reads it; the menu itself takes 37fd9c and 37fd9e | Menu_ReadPad | - |
| +486 | u16 | buttons: newly pressed | Menu_ReadPad | Menu_ReadPad, PauseMenu_Update |
| +488 | ptr | object that is told when no button is pressed: method 0 after how long, 1 now, 2 a button again. The pause menu puts itself + 10 here (table 16414c): after 300/60 s without a button the line of help comes, a button takes it away. 0 in the others | Menu_Construct, PauseMenu_Build | Menu_Update |
| +48c | float | how long no button has been pressed, in 1/60 s; 3.4e38 = already told | Menu_Update, Menu_Construct | Menu_Update |
| +490 | ptr | trail of the hand; Menu_Build makes it, Menu_Destruct deletes it, Menu_Update does not touch it | Menu_Construct, Menu_Build, Menu_Destruct | Menu_Build, Menu_Destruct |

Nothing used is left without a meaning here.
Live: none of the four images has a page with a menu ([page + 2a4] = 0 in all), so the menu is proven from the code only.

## 20a. Script machine

[37fe68] = 628d20. Size 5940. No table. Constructor Script_Construct (2c70a0). Handlers: table 37fef0 (12 bytes a command) and 34fe88 (16 bytes a command, handler at +8). docs/story-scripts.md, docs/story-commands.md.

| offset | type | meaning | written by | read by |
|---|---|---|---|---|
| +0 | e0 x 30 | 48 running scripts, see 20b | Script_RunAll, Script_SetMarks | Scene_Play, Script_RunAll |
| +2a00 | 20 x 2 | two requests for scene files: +18 state (4 = it is there, 40 = in use), +1c scene wanted | Scene_Play | Script_RunAll, Script_DropScene |
| +2a40 | bits | 0-3 scene file in use (0 or 1), 4-7 1 = it was changed just now | Scene_Play, Script_RunAll | Fight_StartRoom, Scene_Play |
| +2a41 | bits | scripts stand still while it is not 0; only bit 3 (8) is used: change of program, or the battle menu holds the picture | Program_StepChange, BattleMenu_HoldScreen, Field_Walk | Script_RunAll |
| +2a42 | u16 | how many scripts the scene file holds = entries of +2a44 | Script_RunAll, Script_StopScene | Script_StopScene |
| +2a44 | ptr | table of pointers: the unpacked script file of each number, 0 = not loaded | Script_File, Script_RunAll, Script_StopScene | Script_File, Script_OrderTexts, Cmd00_End |
| +2a48 | ptr x 3 | three layers of pictures | Script_Destruct, Script_ResetSprites | Script_ShowLayer, Cmd66_LayerOrder, Cmd69_LayerMode |
| +2a54 | 50 x 96 | 150 (decimal) pictures of scripts | Script_ResetSprites | Script_ResetSprites |
| +5934 | ptr | object of script command 11 | Cmd11_ScreenState, Script_Destruct | Cmd11_ScreenState, Script_Destruct |

Other offsets of this block were not listed by the program search.

### 20b. One running script: [37fe68] + e0 * n

| offset | type | meaning | written by | read by |
|---|---|---|---|---|
| +0 | bits | 0-3 kind, 4 runs for the first time, 5 it has passed its label of kind 7 (command f0 sets it): when it is stopped now, the end part is not run once more, it just ends where it is, 6 put off until the scene file is there, 7 has the name of a part | Script_Start, Script_SetPart | Cmd00_End, Script_Stop |
| +1 | bits | 0-1 waiting: 0 no, 1 only for conditions that do not hold it up, 2 stands still; 2 result of a condition tested at once; 3 its start was asked for again while it ran; 4 stops together with the groups of its actor | Script_Waits, Cmd03_Wait, Script_Start | Script_RunAll, Script_GetVar |
| +2 | u8 | groups that are stopped; above 0 it does not run | Script_RunAll, Script_SetMarks | Script_RunAll |
| +4 | u32 | number | Script_Start, Script_RunAll | Cmd00_End, Cmd0b_Stop |
| +8 | ptr | start of its file ("EVD") | Script_Start, Script_RunAll | Script_RunAll, Script_Stop, Cmd0d_Table |
| +c | ptr | next command; 0 = this place is free, unless bit 6 of +0 is set (put off) | Script_Start, Script_Run, Cmd02_JumpIf | Cmd01_Become, Cmd02_JumpIf |
| +10 | u16 | person | Script_Start, Script_SetOwner, Cmd01_Become | Cmd01_Become, Cmd04_Start |
| +12 | u16 | copy | Script_Start, Script_SetOwner, Cmd01_Become | Cmd01_Become, Cmd04_Start |
| +14 | char[10] | name of the part of an actor or of the room it belongs to | Script_SetPart, Cmd01_Become | Script_RunAll, Cmd04_Start, Cmd23_Motion |
| +24 | u8 x 2 | of the last command 0e: its bits, +25 its length | Cmd0e_Event | - |
| +28 | float | how much of the part of the day's plan is already over, in PERCENT (0 to 100): it begins behind the last label of kind 2 that is not above it; 0 = at the start. Kept here only while it is put off | Script_Start | Script_RunAll |
| +2c | ptr | function that command 0e calls. Only ever 0 as far as found, so 0e calls nobody | Script_Start, Cmd01_Become | Cmd0e_Event |
| +30 | ptr | data of the last command 0e | Cmd0e_Event | - |
| +34 | u32 x a | ten variables of its own, numbers 1000 to 1009 in scripts | Script_SetVar, Cmd04_Start, Cmd01_Become | Script_GetVar |
| +60 | vec | place, kept between commands | Cmd36_ActorAsk, Cmd04_Start, Cmdd4_GapToPlace | Cmd04_Start, Cmd23_Motion |
| +70 | vec | direction, kept | Cmd36_ActorAsk, Cmd4e_RoomAsk, Cmd04_Start | Cmd04_Start, Cmd23_Motion |
| +80 | c x 8 | conditions it waits for: +0 kind (0 none), +1 bits of the command (40 = does not hold it up), +2 u16, +4 value | Cmd03_Wait, Cmd04_Start | Script_Waits, Cmd03_Wait |

Nothing used is left without a meaning here.
Checked live: Ee1 slots 1, 2, 3, 7; Cj1 slot 1; ev60b 0 and 1: +c lies behind +8 in the same file; slot 7 of Ee1 belongs to person 2215 (decimal), copy 100. ev60b slot 1 waits with kind 7.

## 21a. People

Part [[37fe88]+54], table 155940 at +4; +20 = pointer to 131 (hex) = 305 records of 370. Number 0 stays empty.


### 21b. Person in memory: [[[37fe88]+54]+20] + 370 * number

Size 370. Set to nothing by Person_Clear, step Person_Update. The saved part begins at +c: saved offset + c = offset here.

| offset | type | meaning | written by | read by |
|---|---|---|---|---|
| +0 | u16 | number | People_Init, Person_Clear | Cmdc1_RoomOf, Person_KeepTime |
| +2 | u16 | step: 0 not in the room (only his clock runs), 1 loading, 2 and 3 start of the script, 10 (hex) normal, 20 to 26 (hex) somebody talks to him or kicked him: 20 + how he takes it (+330), 25 and 26 on the way back | Person_LoadPlan, Person_Update | Actor_FileEntry, Person_KeepTime |
| +4 | ptr | his actor, 0 = not in the room (0 in fights) | People_OnCreate, Person_Update | Person_KeepTime, Person_Unstick |
| +8 | bits | 0, 1 body bits 0 and 2 kept while he walks through others, 2-5 kind of motion before he was stopped, 6 a save was loaded and he has got no new plan or value 11 (hex) since | Person_Update, Field_Begin, ActorValue_DoingNow | Person_UnstickEnd, ActorValue_SaveJustLoaded |
| +c | s32 | HP | ActorValue_Hp, LevelNotice_Heal | ActorValue_Hp |
| +10 | s32 | highest HP | ActorValue_MaxHp | ActorValue_MaxHp |
| +14 | s32 | bonus on the highest HP, 0 in the file | - | ActorValue_Hp, ActorValue_MaxHp |
| +18 | s32 | how high the highest HP can go (9999) | ActorValue_MaxHpLimit | ActorValue_MaxHpLimit |
| +1c | bits | bit 4: a friend now, can be called into the party (`PartyList_Fill`); the story clears it for those who leave. Bit 0: a woman (set in file 18 of the disc for 64 of the 305; ActorValue_IsWoman, asked by Franklin and Paul, who only join when a woman is in the party). Bits 1-3: 1 to 4 for the dragons Baade, Kelvin, Parsec and Cepheid, 0 for everybody else; no code that asks was found | ActorValue_IsFriend | ActorValue_IsFriend, PartyList_Fill |
| +1d | bits | bits 3-4: 1 = was won over once; stays when he leaves | ActorValue_M11Bits3 | ActorValue_M11Bits3 |
| +20-2f | u16 x 8 | +20 attack, +24 defence, +28 evasion, +2c luck, each 0 to 999; the bonus of each stands 2 behind it | Level_GiveExperience, ActorValue_Eva, ActorValue_Luk | Status_Attack, Status_Defence |
| +30 | u8 | volty gauge, 0 to 100 percent | ActorValue_VoltyPercent | ActorValue_VoltyPercent |
| +31 | u8 | level | Level_GiveExperience | ActorValue_Level, Status_ExpToNext |
| +32 | u16 | number of the person | - | - |
| +38 | u16 x 12 | name, 18 letters | - | - |
| +5c | u32 | experience | Level_GiveExperience | ActorValue_Experience, Status_ExpToNext |
| +60 | u8 | ailment outside of fights; +61 u8 is the group | - | ActorValue_Ailment, ActorValue_Group |
| +64 | u8 | ability | Ability_Choose, Fight_CountUp | Effect_AddAbility |
| +65 | u8 | its level, at most 5 | Fight_CountUp | Effect_AddAbility |
| +66 | u8 | its points: won fights with it; at 2 * level + 5 the level rises | Fight_CountUp | Fight_CountUp |
| +67 | u8 | won fights in which this companion was in a link; at 15 Jack learns his ability | Fight_CountUp | Fight_CountUp |
| +68 | u32 | money, at most 99999999 | ActorValue_Money, Fight_CountUp | ActorValue_Money |
| +6c | u32 | second amount like money, at most 99999999 (value 13 hex for scripts, which no script uses; nothing else touches it) | ActorValue_M6c | ActorValue_M6c |
| +70 | u32 | time of day his plan is at (his own clock) | Person_KeepTime, Plan_SetPercent | Person_KeepTime, Plan_Percent |
| +74 | s16 x 4 | place x, y, z and turn (1000 hex = once round) where his figure is put next, used once. The code found only ever writes 0 | Person_DropPlan, Person_SetPlan | Person_EnterLeave |
| +7c | u16 | number of his plan, 0 = none; +80 u16 who gave it, +82 u8 how strong: a weaker one is refused; +83 u8 kind of his model (Cmdc4_MotionPacks) | Person_SetPlan, Person_DropPlan | Person_LoadPlan, Person_EnterLeave |
| +7e | u16 | plan he had the day before; had he one and has none today, his room becomes 0 and his figure goes | People_NewDay | People_RunNewDay, Cond_DayPlan |
| +84 | u16 | room, low 10 bits | Cmdc1_RoomOf, Room_Start, People_RunNewDay | ActorValue_Room, Person_EnterLeave, Cond_Room |
| +86 | s16 | affection, -1000 to 1000 (decimal) | ActorValue_Affection, MessageCmd_Affection | ActorValue_Affection |
| +88 | u8 | script value f: how often he was spoken to, counted by his scripts (bit 7 a mark of theirs). From 0 it is set one higher than asked. For those with bit 6 of +332: back to 1 (when not 0) if +8a changes, to 0 in the night | ActorValue_SpokenTo, ActorValue_DoingNow, People_NewDay | ActorValue_SpokenTo |
| +89 | u8 | script value 10 (hex): how often he was kicked, counted by his scripts; at 3 many begin a fight. Set and reset like +88 | ActorValue_Kicked, ActorValue_DoingNow, People_NewDay | ActorValue_Kicked |
| +8a | u8 | script value 11 (hex): what he is doing now, set by each part of his day; his talk scripts choose the text by it, 0 = he does not answer. 0 again every night | ActorValue_DoingNow, People_NewDay | ActorValue_DoingNow |
| +8b | u8 | script value 1b; no script found that uses it | ActorValue_M8b | ActorValue_M8b |
| +8c | u8 | script value 1c; no script found that uses it | ActorValue_M8c | ActorValue_M8c |
| +8d | u8 | script value 12 (hex): a number the scripts keep for him, how far his own story is (0, 1, 2 and up) | ActorValue_OwnStory | ActorValue_OwnStory |
| +8e | u8 | script value 1d: bits of the scripts; bit 0 he has been spoken to or kicked once, 5 to 7 are cleared by his day | ActorValue_OwnBits | ActorValue_OwnBits |
| +8f | u8 | script value 1e: how the last duel with this person ended: 0 Jack lost, 1 he did not. Scene 805 script 1 sets it, script 299 of the person reads it | ActorValue_DuelNotLost | ActorValue_DuelNotLost |
| +90 | 4 x a | things of the story, 10 places: number, how many, bits (never in use) | Items_Add | Person_ItemAt, Person_CountStoryItems |
| +b8 | 4 x 64 | all other things, 100 places of the same form; bit 0 of the last byte = in use or worn | Items_Add | Person_ItemAt, Person_CountItems |
| +248-24f | - | behind the saved part, which ends at +247 | - | - |
| +250-32f | e0 | the day's plan as a running script, same form as 20b | Person_LoadPlan, Person_DropPlan | Plan_NextPart |
| +258 | ptr | day's plan: start of its file, 0 = none | Person_LoadPlan | Person_DropPlan, Person_Update |
| +25c | ptr | day's plan: next command, 0 = over or not begun | Person_LoadPlan, Plan_Restart | Plan_NextPart |
| +260 | u16 | day's plan: person it belongs to | Person_LoadPlan | - |
| +330 | bits | 0-1 how he takes being kicked or spoken to (0 stops and turns round, 1 only looks, 2 takes no notice, 3 does not answer), 2-3 hurry (0 none, 3 he is late), 4-7 kind of the script of the running part | Person_SetReaction, Person_KeepTime | Person_Update |
| +331 | bits | 0 the part changes only by the real time, 1-2 his clock is behind (1) or ahead (2), 3 the part is broken off when its time is over, 4 second mark of Person_SetReaction, 5 his own clock stands still: from the making of his figure until the script of his part starts, and while he is spoken to or kicked, 6 his figure is only hidden | Person_KeepTime, Person_SetReaction | Person_KeepTime, Person_Update, Person_React |
| +332 | bits | 0 a plan is ordered but not loaded yet, 1 the script of the part was started, 2 he is spoken to, 3 he was kicked, 4 he comes along into every room, 5 his model is not loaded, 6 +88 and +89 begin at 0 again every night, 7 he is in a hurry (nobody sets it) | Person_SetPlan, People_Update, ActorValue_PersonBit | Person_Update, Person_EnterLeave, People_NewDay, ActorValue_InHurry |
| +333 | bits | 0 the plan is being begun anew, 1-2 state of the change of parts (1, 2, 3), 3 the next part begins a hundredth of its length in | Person_KeepTime, Plan_Restart | Person_KeepTime, Person_EnterLeave |
| +334 | u8 | stuck: rounds without getting on; at 1e (hex; 7 when he is not on a route) it becomes 80 (hex) and he walks through others while it counts on to 9d (hex) | Person_UnstickEnd, Person_Update | Person_Unstick, Person_UnstickEnd |
| +335 | s8 | point of his route he was walking to at the last look, -1 none | Person_KeepTime, Plan_NextPart | Person_KeepTime |
| +336 | s16 | script of the running part, 0 none | Plan_NextPart, Cmd04_Start | Person_KeepTime, Person_Update |
| +338 | u32 | time of day at which the running part began | Plan_NextPart, Person_Clear | Person_KeepTime, Plan_Percent |
| +33c | u32 | time of day of the next part, 1/60 seconds like [37f9b4] + 8, -1 = none | Plan_NextPart, Person_Clear | Person_KeepTime, Plan_CheckHour |
| +340 | u32 | time of day at the last step, 0 = begin the plan anew, -1 = catch up | Person_KeepTime, Plan_CheckHour | Person_KeepTime |
| +344 | u16 | where the running stretch of the part begins, hundredths of a percent | Plan_SetPart, Person_Clear | Person_KeepTime |
| +346 | u16 | where it ends, 2710 (hex) = the end of the part | Plan_SetPart, Person_Clear | Person_KeepTime |
| +348 | u16 | whom he follows, 0 = nobody | Cmdc6_Follow, Person_SetPlan | Person_KeepTime, Person_SetPlan |
| +34a | u16 | pack of motions for place 0 of his figure, 0 = the usual one | Cmdc4_MotionPacks, Person_Clear | Person_EnterLeave, Plan_Restart |
| +34c | u16 | pack of motions for place 1, 0 = none | Cmdc4_MotionPacks, Person_Clear | Person_EnterLeave, Plan_Restart |
| +34e | u16 | pack of motions for place 3, 0 = none | Cmdc4_MotionPacks, Person_Clear | Person_EnterLeave, Plan_Restart |
| +350 | u32 | first companion: bits 0-15 person, 16-23 copy, 24-31 kind of model | Person_SetCompanion, Person_EnterLeave | Person_RemoveCompanions, Person_Update |
| +354 | u32 | second companion, the same form | Person_SetCompanion, Person_EnterLeave | Person_RemoveCompanions, Person_Update |
| +358 | u16 | pack of motions of the first companion | Person_SetCompanion, Person_DropPlan | Person_EnterLeave |
| +35a | u16 | pack of motions of the second companion | Person_SetCompanion, Person_DropPlan | Person_EnterLeave |
| +35c | float | stuck: way that was left when it was last noted (not renewed while +334 counts); while he is spoken to: how he stood, then rounds to wait | Person_Unstick, Person_Update | Person_Unstick, Person_Update |
| +360 | ptr | table 1559a0 | PersonRecord_Construct | - |

Used, meaning only partly known: +6c, +8b, +8c. Bit 0 of +1c: a woman (actor value 38, hexadecimal).
Checked live (Ee1): record 1: number 1, +4 = Jack's actor 632340, HP a2 of a2, +18 = 270f, level 8, number 1. Records 1, 2, 3, 44 (Cj1): right number, +4 = 0.

## 22. Pads

[37f1f8] = 18e9c0, always. Constructor Pads_Construct (12d450), start Pads_Start (12d290), reading Pads_Read (12ccf0), blank VBlank_Work.

| offset | type | meaning | written by | read by |
|---|---|---|---|---|
| +4 | s32 | number of the blank handler | Pads_Start | - |
| +8 | u32 | time played, seconds; stops at 999:59:59 | PlayTime_Set, VBlank_Work | PlayTime_Get, VBlank_Work |
| +c | u32 | blanks for the main loop | VBlank_Work, WaitForVBlank | WaitForVBlank |
| +10 | u32 | blanks since the game asked last: length of its step | Pad_TakeVBlanks, VBlank_Work | Pad_TakeVBlanks |
| +14 | ptr | object that treats the pads itself (method 1 after each reading), 0 = none. Game_Construct puts the pads of the game (37fd74) there; the method called after each reading is empty | Pads_Construct, Pads_Start | Pads_Read |
| +40-23f | u8 x 100 x 2 | buffers of the pad driver | - | - |
| +240 | s32 x 2 | socket of each pad | Pads_Start | Pad_SendMotors, Pads_Read |
| +248 | s32 x 2 | state of each pad, 1 = there | Pads_Read, Pads_Start | Pad_SendMotors, Pads_Read |
| +250 | s32 | speed of the picture's fade, added in each blank. Nobody was found who sets it: this fade never runs | - | VBlank_Work |
| +260 | bits16 x 2 | buttons down now, pad 0 and 1 | Pads_Read, Pad_Clear | Pad_Buttons, Pads_Read |
| +264 | bits16 x 2 | buttons down before | Pads_Read, Pad_Clear | Pads_Read |
| +268 | bits16 x 2 | buttons down since the pad was cleared; nobody was found who takes them; collected only while +14 is 0, so not in the running game | Pads_Read, Pad_Clear | - |
| +26c | bits16 x 2 | buttons newly pressed since the pad was cleared; nobody was found who takes them; collected only while +14 is 0, so not in the running game | Pads_Read, Pad_Clear | - |
| +270 | u8 x 2 | pictures the same buttons are held, up to +2f8; counted only while +14 is 0, so not in the running game | Pads_Read, Pad_Clear | Pads_Read |
| +272 | u8 x 2 | pictures to skip after it was connected: 2 | Pads_Read, Pad_Clear | Pads_Read |
| +274 | u8 x 4 | sticks of pad 0: right x, right y, left x, left y; middle 80 (hex). 0 while no pad is there | Pads_Read, Pad_Clear | Pad_ReadSticks |
| +278 | u8 x 4 | sticks of pad 1 | Pads_Read, Pad_Clear | Pad_ReadSticks |
| +27c | u8 x c | how hard the buttons are pressed, pad 0 | Pads_Read, Pad_Clear | - |
| +288 | u8 x c | the same, pad 1 | Pads_Read, Pad_Clear | - |
| +294 | u8 x 2 | the pad has sticks | Pads_Read, Pad_Clear | Pad_ReadSticks |
| +296 | u8 x 2 | the left stick counts as direction buttons too; used only while +14 is 0, so not in the running game | Pad_SetStickAsCross, Pads_Start | Pads_Read |
| +298 | u8 x 2 | vibration is allowed | Pad_AllowVibration, Pads_Start | Pad_SendMotors, Pad_SetMotors |
| +29a | u8 x 2 | a stop of the motors must be sent | Pad_AllowVibration, Pad_SendMotors, Pads_Start | Pad_SendMotors |
| +29c | u8 x 2 | the pad has told what motors it has | Pad_SendMotors, Pad_Clear, Pads_Start | Pad_SendMotors |
| +29e | u8 x 4 x 2 | limits of the sticks, 4 for each pad: right x, right y, left x, left y; 50 (hex) at the start, 5a (hex) in the game | Pad_SetStickLimits, Pads_Start | Pad_ReadSticks, Pads_Read |
| +2a6 | u8 x 2 | dead zone, 20 (hex) | Pad_SetSticks | Pad_ReadSticks |
| +2a8 | u8 x 2 | only cleared with a pad that is gone (nobody reads it) | Pad_Clear | - |
| +2aa | 20 x 2 | what the pad says about its motors, 20 (hex) bytes for each pad up to +2e9; bits 0-1 of the first byte: which motors | Pad_SendMotors | Pad_SendMotors |
| +2ec | s8 x 4 x 2 | middle of the sticks, 4 for each pad; 0 | Pad_SetSticks | Pad_ReadSticks |
| +2f4 | u8 x 2 | small motor: 0 or 1 | Pad_SetMotors, Pad_AllowVibration | Pad_SendMotors, Pad_SetMotors |
| +2f6 | u8 x 2 | big motor: 0 to ff | Pad_SetMotors, Pad_AllowVibration | Pad_SendMotors, Pad_SetMotors |
| +2f8 | u8 | longest repeat count, c | Pads_Start | Pads_Read |
| +2f9 | u8 | blanks, counted to 60 (decimal) for the time played | PlayTime_Set, VBlank_Work | VBlank_Work |
| +2fa | u8 | field | VBlank_Work | VBlank_Work, WaitForVBlank |
| +2fb | u8 | the screen is on | Pad_SetScreen | VBlank_Work |
| +2fc | u8 | the fade runs. Nobody was found who sets it to 1 | VBlank_Work, Pads_Start | VBlank_Work |
| +300 | u32 | blanks since the start | VBlank_Work | Movie_Update, VBlank_Work |
| +304 | 18 | thread of the pads: +0 its number, +c (310) table 14e470, +10 (314) this object, +14 (318) it is reading now | PadThread_Construct, Pads_Start | Thread_WakeFromInterrupt, PadThread_Run |
| +314 | ptr | back to this object | Pads_Start | - |
| +31c | s32 | semaphore | Pads_Construct | Gs_WaitIdle |
| +320 | ptr | table 14e3b0 | Pads_Construct | - |
| +324 | ptr | screen the blank handler works for | Pad_SetScreen, Pads_Start | VBlank_Work |

Used, not understood: none. +2a8 is only cleared by Pad_Clear and nobody reads it (its row above says so).
Note: +18 to +24 are read by Pad_StickSpeed, whose object is another one (the game's own pad state, step Pad_Read 2bde20).
Checked live (Ee1): +8 = 3, +264 is 0, sticks 80 80 80 80 twice, +294 = 1 1, limits 5a, dead zone 20, +2f8 = c, +298 = 0 (no vibration), +29a = 1 1, +2fb = 1.

## 23. Disc queue

[37f1e8] = 19e764, always. Table 14e5d0. Constructor DiscQueue_Construct. docs/platform.md. One entry = 2c bytes at [+14] + 2c * n; entry 0 is the head of the ring.

| offset | type | meaning | written by | read by |
|---|---|---|---|---|
| +0 | ptr | table 14e5d0 | DiscQueue_Construct | - |
| +4-13 | - | update list entry: links and place | DiscQueue_Construct | - |
| +14 | ptr | places for orders | DiscQueue_SetPlaces | DiscQueue_AddMusic, DiscQueue_CountDown |
| +18 | u32 | how many places, 100 (hex) = 256, the head among them | DiscQueue_SetPlaces | DiscQueue_AddMusic, DiscQueue_CountFree |
| +1c | u32 | place that is worked on | DiscQueue_StartNext | DiscQueue_FinishCurrent, DiscQueue_StopCurrent |
| +20 | ptr | disc | DiscQueue_Construct | DiscQueue_FinishCurrent, DiscQueue_GiveBack |
| +24 | s32 | semaphore | DiscQueue_Construct | DiscQueue_Find, DiscQueue_IsEmpty |
| +28 | ptr | table 14e3b0 of the semaphore | DiscQueue_Construct | - |
| +2c | u8 | a film uses the disc | Movie_Start, Movie_Stop, Movie_Update | DiscQueue_GiveBack, DiscQueue_StartNext |
| +2d | u8 | an order is being worked on | DiscQueue_FinishCurrent, DiscQueue_StartNext | DiscQueue_FinishCurrent, DiscQueue_StartNext |
| +2e | u8 | stopped: begins nothing new | DiscQueue_StopCurrent (1), Disc_Cancel, DiscQueue_Clear (0) | DiscQueue_StartNext |
| +2f | u8 | a stopped read is wound up | DiscQueue_FinishCurrent, DiscQueue_StopCurrent | DiscQueue_FinishCurrent, DiscQueue_WasStopped |
| +30 | u8 | the music has the disc | DiscQueue_GiveBack, DiscQueue_StartNext | DiscQueue_FinishCurrent, DiscQueue_Update |
| +34 | ptr | table 14e5a0 of the part that the disc tells when a read is over | DiscQueue_Construct | Disc, by way of DiscQueue_ReadDone |

Nothing used is left without a meaning here.

### 23b. One order

| offset | type | meaning | written by | read by |
|---|---|---|---|---|
| +0 | ptr | who asked | Disc_Read, DiscQueue_AddMusic | DiscQueue_Find, Disc_Cancel |
| +4 | ptr | target | Disc_Read, DiscQueue_AddMusic | DiscQueue_Find, DiscQueue_StartNext |
| +8 | u32 | size | Disc_Read, DiscQueue_AddMusic | DiscQueue_Find, DiscQueue_StartNext |
| +c | s32 | waiting time in blanks, falls to 0: the smaller, the sooner, equal ones keep their order; -1 = to the front at once | Disc_Read, DiscQueue_AddMusic | DiscQueue_CountDown |
| +10 | u32 | file | Disc_Read, DiscQueue_AddMusic | DiscQueue_Find, DiscQueue_StartNext |
| +14 | u32 | next in the ring | Disc_Read, DiscQueue_AddMusic | DiscQueue_Find, DiscQueue_FinishCurrent |
| +18 | u32 | before in the ring | Disc_Read, DiscQueue_AddMusic | DiscQueue_FinishCurrent, Disc_Cancel |
| +1c | u32 | sector inside the file (kinds 2 and 3) | Disc_Read, DiscQueue_AddMusic | DiscQueue_StartNext |
| +20 | ptr | told when it is done (method 1) | Disc_Read, DiscQueue_AddMusic | DiscQueue_FinishCurrent |
| +24 | ptr | kind 4: object that reads by itself (method 1) | DiscQueue_AddMusic | DiscQueue_StartNext |
| +28 | u8 | place in use | Disc_Read, DiscQueue_AddMusic | DiscQueue_CountFree, Disc_Read, DiscQueue_AddMusic (look for a free place). DiscQueue_Clear and Disc_Cancel only write it (0; Clear puts 1 in the first place) |
| +29 | u8 | runs | DiscQueue_StartNext | Disc_Cancel. DiscQueue_StopCurrent only writes it (0) |
| +2a | u8 | kind: 1 whole file, 2 only choose, 3 part of a file, 4 music | Disc_Read, DiscQueue_AddMusic | DiscQueue_Find, DiscQueue_StartNext |

Other offsets of this block were not listed by the program search.
Checked live (Ee1): 100 (hex) places, +1c = 1, +20 = 18ed00 = [37f208]+4, nothing running.

## 24a. Sound manager

[37fe30] = 616e90. Size ec. No table. Constructor Sound_Construct, step Sound_Update (2dd580).

| offset | type | meaning | written by | read by |
|---|---|---|---|---|
| +0 | 14 x 3 | three places for music: +0 bits (0 is kept in the sound driver, 16 is in memory, 17 follows the clock), +4 u16 number, +6 u16 volume, +8 pictures in which the old piece fades out, +c pictures in which this one fades in, +10 read request | Music_Keep, Music_Play | Music_BackTo, Music_Keep |
| +3c | s32 | place that is to play next, -1 none | Music_BackTo, Music_Play | Music_Play, Sound_Update |
| +40 | u16 | next: number | Music_BackTo, Music_Play | Sound_Update |
| +42 | u16 | next: volume | Music_BackTo, Music_Play | Sound_Update |
| +44 | s32 | next: pictures in which the old piece fades out | Music_BackTo, Music_Play | Sound_Update |
| +48 | s32 | next: pictures in which the new piece fades in (not a place in the piece) | Music_BackTo, Music_Play | Sound_Update |
| +4c | bits | next: bit 0 is in memory, bit 1 follows the clock | Music_BackTo, Music_Play | Sound_Update |
| +50 | s32 | place that plays, -1 none | Sound_Reset | Music_BackTo, Music_Keep |
| +54 | ptr | entry in the update list (table 156490) that takes every playing sound to its object in each round | Sound_Construct | Sound_Destroy |
| +58 | float | fade of the music: time passed in 1/60 s, -1 none | Music_SetVolume, Sound_Update | Music_SetVolume, Sound_Update |
| +5c | float | fade: length in 1/60 s | Music_SetVolume, Sound_Reset | Sound_Update |
| +60 | float | fade: volume from | Music_SetVolume, Sound_Reset | Sound_Update |
| +64 | float | fade: volume to | Music_SetVolume, Sound_Reset | Sound_Update |
| +68 | u32 | step of the change of music, 0-7 | Sound_Update, Sound_Reset | Sound_Update, Wait_GoesOn, Settings_Build |
| +6c | ptr | listener: node in the driver | Sound_Construct | Cmd79_Listener, Sound_Destroy |
| +70 | ptr | listener: follow block | Sound_Construct | Listener_AtCamera, Listener_AtPart |
| +74 | s32 | added to the number of a voice file: 1000 (decimal) times the group of command 74 | Cmd74_SoundSet, Sound_Reset | Sound_Play |
| +78 | u32 | how many sounds there are for all | Sound_Reset | Sound_Play |
| +7c | u32 x 9 | how many sounds each set has: sets 1 to 7 the places of command 74, the eighth the room | Sound_Update, SoundSet_Load, Room_TakeOut | Sound_Play |
| +a0 | u32 x 7 | sets: 1 is read, 2 is sent | SoundSet_Load, SoundSet_LoadForAll | Fight_LoadEnemies, SoundSet_Load |
| +bc | ptr x 7 | sets: read requests; the number of the set at +1c | Sound_Construct, Sound_Destroy | SoundSet_FindPerson |
| +d8 | u32 | set of the room: step | Room_Load, Sound_Reset, Sound_Update | Fight_LoadEnemies, Room_Load |
| +dc | ptr | set of the room: memory | Room_Load, Sound_Reset | Sound_Update, Sound_Reset |
| +e0 | s32 | echo wanted, 0-f; 100 (hex) = is set; -1 none | Cmd78_Echo, Sound_Reset | Sound_Update, Fight_LoadEnemies, Load_StillBusy |
| +e4 | u32 | mark of the last sound that was begun: number given by the caller + 80000000 | Sound_Play, Sound_Reset | MessageCmd_Sound |
| +e8 | u8 | place 2 was called for; while it is 1 going back to another place is refused | Music_BackTo, Music_Play | Music_BackTo |
| +e9 | u8 | silent while the room changes | Sound_Reset, Room_SwitchUpdate | Sound_Play |

Nothing used is left without a meaning here.
Checked live (Ee1): place 0 = number b, volume 61a8, plays (+50 = 0); +78 = 11e, +7c = 5 4 4 4 0, set 6 = 12d; +58 = -1.0, +60 = 30.0.

### 24b. Sound driver

[37f208] = 18d540, always. Start Sound_DriverStart (1312c0).

| offset | type | meaning | written by | read by |
|---|---|---|---|---|
| +0 | ptr | port to the sound processor | Sound_DriverStart | Movie_FeedSound, MusicStream_Remember |
| +4 | ptr | disc | Sound_DriverStart | SoundSet_LoadAtStart, SoundDriver_PlayFromDisc |
| +8 | ptr | disc queue | Sound_DriverStart | SoundSet_LoadAtStart, SoundDriver_PlayFromDisc |
| +c | ptr | the renderer, [37f250] | Engine_Init | - |
| +10 | u32 | how many files of music | MusicStream_SetTable | MusicStream_Start |
| +14 | ptr | table of the music files | MusicStream_SetTable | MusicStream_Start |
| +18 | u32 x 3 | pieces that run: number of the sound processor, filled when it answers | MusicStream_Began, MusicStream_Forget | MusicStream_StopOne, MusicStream_Forget |
| +24 | u32 x 3 | pieces that run: number of the piece, 7530 (hex) for music from memory | MusicStream_Forget, MusicStream_Resume | MusicStream_Forget, MusicStream_IsPlaying |
| +30 | u32 | how many run | MusicStream_Forget, MusicStream_Resume | MusicStream_Forget, MusicStream_IsPlaying |
| +34 | u32 | how many of them the sound processor has begun; until it equals +30 nothing new is ordered | MusicStream_Began, MusicStream_Forget | MusicStream_Resume, MusicStream_Stop |
| +38 | s32 | place of the piece that is streamed from the disc, -1 = none; +3c pictures in which the new piece fades in (not where it starts), +40 its number (cleared with +38) | MusicStream_Forget, MusicStream_Resume | MusicStream_Forget, MusicStream_StartLoaded |
| +110 | u8 | order it is busy with, 0 = none: 1 set plays, 2 music file is read, 3 music from the disc, 4 set is sent, 5 set from the disc, 7 music goes on, 8 music from memory, 9 echo | Echo_Order, MusicStream_Resume | Echo_Order, Sound_DriverUpdate |
| +338 | u32 | number of the sound processor of the piece that began last; +33c piece that is kept to go on later, 0 = none | MusicStream_Began, MusicStream_Remember | MusicStream_Resume, MusicStream_Start |
| +340 | u32 | full volume of the music, 4000 (hex): every volume is taken times this / 7fff | Sound_DriverConstruct | MusicStream_SetVolume, Sound_DriverStart |
| +344 | u32 | volume of the music as it was sent last | MusicStream_SetVolume, Sound_DriverConstruct | Sound_FilmEnd, Sound_Update |
| +34c | float | factor for the volume of sounds in the room, 1.0 | Sound_DriverConstruct | Sound_Direction |
| +354 | u8 | echo that is set, ff = not known | Echo_Order, Sound_DriverConstruct | Echo_Order, Echo_Update |
| +360 | ptr | sound set that is sent or played; +368 music in memory that is to start; +400 buffer for a file from the disc, +404 its size | SoundSet_Send, MusicStream_StartLoaded, SoundSet_LoadAtStart | Sound_DriverUpdate |
| +370 | u8 | 1 = the music calls do nothing and report success; +371 the same for sounds and echo. Only ever 0 as far as found | Sound_DriverConstruct | MusicStream_Start, Sound_PlayAt |
| +450 | u8 | way of output (stereo or not) | Sound_SetOutput, Sound_DriverConstruct | Sound_DriverStart |
| +454 | s32 x 20 | numbers of the memory slots for the sound sets | SoundSet_MakeSlots | SoundSet_Send, Sound_PlayAt |
| +4dc | u32 | number the next sound gets, counted up | Sound_PlayAt, SoundDriver_PlayFromDisc | Sound_PlayAt, SoundDriver_PlayFromDisc |
| +4e0 | u32 | place of +4e4 where the search for a free one begins | Sound_FindFree | Sound_FindFree |
| +4e4 | 3c x 3c | 60 (decimal) sounds that run | Sound_PlayAt, Sound_End | Sound_ChangeId, Sound_IsAlive |

Used, meaning only partly known: +350 (1 = no music may start, read by MusicStream_Start and MusicStream_Resume; Sound_DriverStart and Sound_FilmEnd clear it, Movie_FeedSound sets it when it starts the packed sound of a film (kind 2)). +355 = step of the change of echo (order 9): 0 waits until no sound runs and sends it, 1 asks whether it is done, 2 waits for the answer. +356 is a step of the same kind for the piece that runs from the disc.
Used, not understood: +35c (size of the set, third argument of SoundSet_PlayLoaded; nobody reads it). +458 to +470 are the slots of +454.
