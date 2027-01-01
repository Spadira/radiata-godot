# What the hooks of `radiata_overrides.cpp` are for

Every function of the game that the file replaces or watches, compared with the finished decompilation (names as in `docs/functions.txt` there). `RADIATA.md` tells about the hooks for our own additions, which sit in `dispatchGuestBranch`.

- **needed**: the game would not run right without it, as far as code and comment show. Not tried by leaving each one out.
- **helper**: changes something, but the game would go on without it.
- **watch**: only looks and writes to the log, most of them with `PS2X_TRACE=1`, or stands behind a switch of its own that is off. They date from the time when the game was unknown; whoever wants a smaller file can take them out.
- **dead**: never registered, never reached, or not the start of a function in that program.

## Needed (7)

| address | in the game | what the hook does | when, why |
|---|---|---|---|
| 113258 | DelayThread | lets the scheduler put the thread to sleep, without semaphore and alarm | on unless PS2X_RADIATA_NATIVE_DELAY=0; the lost wake-ups were measured with an older thread model, not repeated with the present scheduler |
| 00119e10 | sceDevctl | answers 0 at once, sends nothing, fills no answer buffer | without it PowerOffThread_Run repeats command 4402 for ever as long as nobody serves 80000001; not tried whether the sound processor's emulation answers it today |
| 12b480 | SLZ_Unpack | unpacks type 3 (SLZ and SLE) itself, returns 1; all other types go to the game | replaces the function; PS2X_NO_NATIVE_SLE=1 gives it back to the game. Module images and all type 3 packs come through here |
| 1418e0 | Image_Activate | if the constructor table is empty or senseless, copies the segment of the ELF over the image, once for each place; then the game | keeps the main image when start-up has cleared it; PS2X_MODRESTORE=0 off. With 12b480 unpacking right only the images without constructors still trigger it (see X) |
| 1418e0 | Image_Activate | bank_switch.cpp: puts in the functions of the image that was loaded, then original | without it field, battle and menu would run the code of the start-up images. Must stay last: it notes the start-up hooks |
| 1a8578 | Mpeg_GetPicture | takes the next picture of the host's film decoder instead of the console's picture unit; first lets the game send more data (1a87e8) | without it the picture unit has to be emulated and the film hangs; off with PS2X_RADIATA_FMV=0 |
| 1a86f0 | Mpeg_Register | at event 1 keeps the film's decoder object and resets our decoder for the new film | the replaced 1a8578 calls the film's feeder through this object |

## Helper (6)

| address | in the game | what the hook does | when, why |
|---|---|---|---|
| 103398 14511c 145174 1451c4 1d5920 1d5cc0 1d5f60 1d8df0 1d8eb0 203d50 203e04 209700 2134b0 232530 245080 245780 245e0c 24651c 2472e8 2480d4 29d8b0 2c0970 3142c0 | Answer_1d5920, Answer_1d5cc0, Answer_1d5f60, Answer_1d8df0, Answer_1d8eb0, Answer_209700, Answer_232530, Answer_29d8b0, Answer_2c0970, Answer_3142c0; the other 13 are the last two instructions of longer functions | returns its first argument (23 addresses, one body) | no longer needed: ten are functions of their own in today's table (src/runner/register_functions.cpp), 13 are ends of functions nobody calls; PS2X_NO_LEAF1D5920=1 off |
| 0011d090 | Timer_InsertCounter | sorted insert into the list 146620 in C++; takes a counter out first when it is in the list already | does the game's work; the double insert it guards against needed threads in parallel, which are gone; runs in every start |
| 11ded0 | Alarm_Ring | calls the alarm's function, gives the alarm back to the free list under a lock | only with PS2X_RADIATA_TRAMPOLINE, which no starter script sets; answer and list equal the game's |
| 13f120 | Sound_IsAnswerMissing | prints the answer; with the switch it also writes a rising number to +3c0 of the driver | writes only with PS2X_SND_POS or PS2X_SND_HOLD set; else it only prints (PS2X_TRACE) |
| 142560 | Statics_Construct | counts empty places; makes the range empty when its bounds are unaligned or beyond memory; then the game | safety net: the headers of all six images are sound, so it acts only after a failed unpacking; PS2X_NO_CTORCLAMP=1 off |
| 383af0 | Title_ShowLogo | in logo step 3 ends the card watch, sets +7b = 3 and starts a film file in the window | on when PS2X_SKIPFMV is unset; play.py, drive.py and wintest.py set it to 0, then it only calls the game |

## Watch (260)

| address | in the game | what the hook does | when, why |
|---|---|---|---|
| 00101658 | sceCdDiskReady | counts the first four calls | PS2X_TRACE; runs the original |
| 112220 | WaitSema | prints semaphore and caller, before and after; marks calls out of Disc_Thread | PS2X_TRACE; always registered; calls the original, only prints |
| 00112460 | FlushCache | counts, prints who calls | PS2X_TRACE; runs the original |
| 00116128 | sceSifCallRpc | prints the first twelve answers | PS2X_TRACE; runs the original |
| 0011df30 0011e150 0011d150 0011cdf0 0011e060 0011e1f8 0011d620 0011d8e8 | SetTimerAlarm ReleaseTimerAlarm Timer_Interrupt StartTimerSystemTime iSetTimerAlarm iReleaseTimerAlarm FreeTimerCounter StopTimerCounter | calls the original; for 11df30 looks at the list afterwards; mutex only with the switch | PS2X_TRACE, mutex PS2X_RADIATA_ALARM_LOCK; installed always; no code of the game calls 11d8e8 |
| 11df30 11e150 11d150 11cdf0 11e060 11e1f8 11d620 11d8e8 | SetTimerAlarm, ReleaseTimerAlarm, Timer_Interrupt, StartTimerSystemTime, iSetTimerAlarm, iReleaseTimerAlarm, FreeTimerCounter, StopTimerCounter | original; checks the list of alarms after SetTimerAlarm | PS2X_TRACE (lock: PS2X_RADIATA_ALARM_LOCK); always registered; no effect on the game without the lock |
| 121ae8 | sceMcOpen | logs calls that come from the card steps 305340-305790 | PS2X_TRACE; always registered |
| 121d08 | sceMcSeek | the same | PS2X_TRACE; always registered |
| 122128 | sceMcSync | the same, with the result word 18a080 | PS2X_TRACE; always registered |
| 1240d0 | GetProgram | prints registers, calls the game | PS2X_TRACE; registered unless PS2X_RADIATA_SCENE_TRACE=0; prints only with PS2X_TRACE=1; the function takes no arguments, so a0-a3 are leftovers |
| 124630 | StartUp | counts, calls the game | PS2X_TRACE; registered unless PS2X_RADIATA_SCENE_TRACE=0; prints only with PS2X_TRACE=1 |
| 124f10 | operator_new | prints size and answer, every NULL; also wrapped at the hook of 124f10 and another place | PS2X_TRACE; always registered; calls the original, only prints |
| 124f10 | operator_new | logs the memory for the sound manager and for the film player at the start | PS2X_TRACE; always registered; wrapped again at another place |
| 124f10 | operator_new | logs size and answer, and the heap when there was no room | PS2X_TRACE; as above, round 6013 |
| 00126a80 | Screen_WaitPicture | counts, prints who calls and the title's step | PS2X_TRACE; only MainLoop calls it |
| 001271a0 | Screen_Present | counts, prints who calls | PS2X_TRACE; only MainLoop calls it |
| 12b420 | SLE_DescrambleBlock | compares the key in memory with the known one, prints; writes it with PS2X_FIX_SLEKEY=1, dumps with PS2X_DUMP_SLE | PS2X_TRACE; registered unless PS2X_RADIATA_SCENE_TRACE=0; prints only with PS2X_TRACE=1; reached only when 8625 passes an SLE file on (PS2X_NO_NATIVE_SLE=1 or another type), or from SLZ_UnpackBegin |
| 12bdd0 | Heap_Free | walks the free list before the original | PS2X_RADIATA_HEAP_AUDIT; search for a circular list, log only |
| 0012c050 0012bdd0 | Heap_Alloc Heap_Free | looks for a ring in the free list before each call, second thread reports a standstill | PS2X_RADIATA_HEAP_AUDIT (prints need PS2X_TRACE too); runs the original |
| 12c050 | Heap_Alloc | walks the free list before the original | PS2X_RADIATA_HEAP_AUDIT; search for a circular list, log only |
| 12c740 | WaitForVBlank | prints word +c and field +2fa of the pads object; wrapped again at another place (switch), other places | PS2X_TRACE; always registered; calls the original, only prints |
| 12c740 | WaitForVBlank | counts calls and measures their time | PS2X_COUNT12C740; not registered without the switch, prints only with PS2X_TRACE as well |
| 12c740 | WaitForVBlank | logs the first four words of the image at 381180 when they change | PS2X_TRACE; as above; wrapped again at another place with PS2X_BANKSWAP |
| 12c740 | WaitForVBlank | asks for the number of the image in 381184, puts in the field's code once, arms PS2X_MENUPROBE | PS2X_BANKSWAP; overtaken by bank_switch.cpp (1418e0); play.py and drive.py take the switch out of the environment |
| 12d960 | Thread_Main | counts thread starts | PS2X_TRACE; always registered; calls the original, only prints |
| 12edd0 | Sound_ListArrived | counts calls | PS2X_TRACE; always registered; calls the original, only prints |
| 12eef0 | Sound_Began | counts calls | PS2X_TRACE; always registered; calls the original, only prints |
| 12efb0 | MusicStream_Began | prints the count of answered pieces (+34) before and after | PS2X_TRACE; always registered; calls the original, only prints |
| 12f010 | MusicStream_Forget | prints the caller and the step of the title program | PS2X_TRACE; always registered; calls the original, only prints |
| 12f0a0 | MusicStream_StopOne | counts calls | PS2X_TRACE; always registered; calls the original, only prints |
| 12f110 | Sound_MusicPlays | counts calls | PS2X_TRACE; always registered; calls the original, only prints |
| 12f140 | MusicStream_Stop | counts calls | PS2X_TRACE; always registered; calls the original, only prints |
| 12f240 | Sound_DriverUpdate | prints every call | PS2X_TRACE; always registered; calls the original, only prints |
| 12f360 | none: piece of Sound_DriverUpdate, order 3 | prints the order at +110 before and after, and the music state | PS2X_TRACE; reached by the jump at 12f2b0; always registered; calls the original, only prints |
| 12f560 | Echo_Update | prints every call | PS2X_TRACE; always registered; calls the original, only prints |
| 12f728 | Sound_DriverUpdate_Rest | prints counts, streamed place and music place of the driver when they change | PS2X_TRACE; always registered; calls the original, only prints |
| 130e90 | MusicStream_StartLoaded | prints counts and lists of the running pieces before and after | PS2X_TRACE; always registered; calls the original, only prints |
| 131000 | MusicStream_Start | prints counts and lists of the running pieces before and after | PS2X_TRACE; always registered; calls the original, only prints |
| 1314f0 | Sound_DriverConstruct | the same prints around the constructor of the driver; once | PS2X_TRACE; always registered; calls the original, only prints |
| 134e90 | Disc_BeginWork | prints bytes left (+80) at each order to the reading thread | PS2X_TRACE; always registered; calls the original, only prints |
| 134f60 | Disc_ReadHardDisk | prints stage +60, semaphore +30, bytes left +80; runs only when the game reads from a hard disk | PS2X_TRACE; always registered; calls the original, only prints |
| 135560 | Disc_Thread | prints entry and exit; the loop never ends, so one entry and no exit is right | PS2X_TRACE; always registered; calls the original, only prints |
| 137290 | Disc_FileSize | prints file number and size, keeps the number for the line of 139690; also wrapped at another place | PS2X_TRACE; always registered; calls the original, only prints |
| 137290 | Disc_FileSize | calls the game, prints file number and answer (a size) | PS2X_TRACE; registered unless PS2X_RADIATA_SCENE_TRACE=0; prints only with PS2X_TRACE=1; chained on 3367 |
| 138670 | DiscQueue_StartNext | prints lock, busy, running, stopped and the head of the disc queue | PS2X_TRACE; always registered; calls the original, only prints |
| 138b30 | DiscQueue_FinishCurrent | prints the busy byte and (wrongly read) places of the disc queue | PS2X_TRACE; always registered; calls the original, only prints |
| 139690 | Disc_Read | prints the arguments of a disc order | PS2X_TRACE; always registered; calls the original, only prints |
| 00139f60 | UpdateAll | counts walks, own count for Update_List; [walk] part can never print | PS2X_TRACE; wrapped again at the hook of 139f60, both run |
| 139f60 | UpdateAll | every 20th round: +5c and +60 of the update list; also wrapped at the hook of 139f60 | PS2X_TRACE; always registered; calls the original, only prints |
| 13aff0 | Stream_End | prints the music state +ac before and after | PS2X_TRACE; always registered; calls the original, only prints |
| 13b0a0 | Voice_MusicBegan | prints +ac before and after; another place wraps it with PS2X_AC_NOLATCH | PS2X_TRACE; always registered; calls the original, only prints |
| 13b0a0 | Voice_MusicBegan | sets the state of the music back to 0 after the call | PS2X_AC_NOLATCH; changes the game; own comment says it makes things worse |
| 13b3d0 | Music_PlayDisc | prints the music state it tests (+ac) and the command number it answers | PS2X_TRACE; always registered; calls the original, only prints |
| 13ba50 | Voice_Update | prints the music state +ac before and after; another place wraps it with PS2X_SND_IOPACK or PS2X_WRAP_CENSUS | PS2X_TRACE; always registered; calls the original, only prints |
| 13ba50 13aff0 13b0a0 | Voice_Update, Stream_End, Voice_MusicBegan | log arguments and the state of the music | PS2X_AC_TRACE; three hooks; print needs PS2X_TRACE |
| 13ba50 | Voice_Update | writes 1 (music sounds) into the status block; logs the state before and after | PS2X_SND_IOPACK (or PS2X_WRAP_CENSUS: log only); stands in for an answer of the sound processor |
| 13c680 | Voice_Construct | prints +ac before and after; a constructor, so only at the start | PS2X_TRACE; always registered; calls the original, only prints |
| 13ca20 | Sound_OnMessage4 | prints every message 4 | PS2X_TRACE; always registered; calls the original, only prints |
| 13ca20 13ca60 13caa0 13cae0 | Sound_OnMessage4, 2, 1, 0 | count the messages of the sound processor | PS2X_SND_IOPACK / PS2X_WRAP_CENSUS; four hooks |
| 13ca60 | Sound_OnMessage2 | prints every message 2 | PS2X_TRACE; always registered; calls the original, only prints |
| 13caa0 | Sound_OnMessage1 | prints every message 1 | PS2X_TRACE; always registered; calls the original, only prints |
| 13cae0 | Sound_OnMessage0 | prints every message 0 | PS2X_TRACE; always registered; calls the original, only prints |
| 13cdb0 | Music_SendBlock | logs $v0 behind the call | PS2X_SND_IOPACK / PS2X_WRAP_CENSUS; the function gives no answer, only the count says something |
| 13d270 | SoundThread_Answer | every 25th answer: the command in the ring | PS2X_TRACE; always registered; calls the original, only prints |
| 13d3c0 | SoundThread | counts entries; the loop never ends, so once | PS2X_TRACE; always registered; calls the original, only prints |
| 13ddc0 | Music_AskPlace | prints the arguments and the number of the command | PS2X_TRACE; always registered; calls the original, only prints |
| 13efa0 13c2f0 | Sound_Message, Sound_StatusArrived | log the message and +28 before and after | PS2X_SND_IOPACK / PS2X_WRAP_CENSUS; two hooks; for 13efa0 $a0 is the port, so its +28 is not the stream's |
| 13f920 | Sound_IsHandlePlaying | prints the answer and the lists of running pieces; another place wraps it with PS2X_SND_HOLD | PS2X_TRACE; always registered; calls the original, only prints |
| 13f920 | Sound_IsHandlePlaying | answers "plays" N times for each piece of music | PS2X_SND_HOLD; changes the game; from the time without a sound processor |
| 13f970 | Sound_SendEnd | prints the arguments; $t0 is the sound to end | PS2X_TRACE; always registered; calls the original, only prints |
| 00140f80 | JobQueue_IsBusy | prints the mark "running" of the queue at entry | PS2X_TRACE; runs the original, waiting loop included |
| 141000 | JobQueue_Next | counts calls | PS2X_TRACE; always registered; calls the original, only prints |
| 141160 | JobQueue_Add | counts jobs, prints write and read place for those of the film | PS2X_TRACE; always registered; calls the original, only prints |
| 1418e0 | Image_Activate | counts, calls 9391 | PS2X_TRACE; registered unless PS2X_RADIATA_SCENE_TRACE=0; prints only with PS2X_TRACE=1; ps2InstallBankSwitch (bank_switch.cpp, called at the hook of 389720) wraps it last |
| 141980 | Statics_ConstructMain | counts, calls the game | PS2X_TRACE; registered unless PS2X_RADIATA_SCENE_TRACE=0; prints only with PS2X_TRACE=1 |
| 1425c0 | MemberPointer_Call | counts script commands by number, prints handlers in 2c4000-2ca000, calls the game | PS2X_TRACE; registered unless PS2X_RADIATA_SCENE_TRACE=0; prints only with PS2X_TRACE=1; counts g_evdOpDispatches also without the switch |
| 1ad7f0 | Movie_UpdateGroup | counts calls | PS2X_TRACE; always registered |
| 1ad8b0 | Object_SetPlaceNumbers | counts calls | PS2X_TRACE; always registered; method 5 of every placed object |
| 1add40 | Movie_Update | counts calls | PS2X_TRACE; always registered; wrapped again at another place (film), calls on |
| 1add40 | Movie_Update | runs the original; afterwards raises the stream pump once a round | PS2X_FMV_OLDPUMP; without the switch it only passes the call on; the raise per round lost most of a film. Also wrapped at the hook of 2c69d0 |
| 1ae190 | Movie_Leave | counts calls | PS2X_TRACE; always registered |
| 1ae1d0 | Movie_Destruct | counts calls | PS2X_TRACE; always registered |
| 1ae360 | Movie_Construct | counts calls | PS2X_TRACE; always registered |
| 1ae7f0 | Movie_SendPicture | logs the drawing list of the film (+15e7a4), calls the original | PS2X_TRACE; always registered |
| 1ae870 | Movie_QueuePicture | counts calls | PS2X_TRACE; always registered; calls the original, only prints |
| 1ae8a0 | Movie_Draw | prints whether drawing is allowed and two pointers of the film | PS2X_TRACE; always registered; calls the original, only prints |
| 1ae8a0 | Movie_Draw | counts calls (the card columns mean nothing) | PS2X_TRACE; always registered, round the hook of 5161 |
| 1af330 | Movie_NextPicture | original; prints why no picture is decoded | PS2X_FILMLOG (texts PS2X_TRACE); the film works through 1a8578 alone, this one only looks |
| 1b2240 | MoviePictures_BuildList | prints states, counts and size of the two film pictures | PS2X_TRACE; always registered; calls the original, only prints |
| 1b2240 | MoviePictures_BuildList | counts calls | PS2X_TRACE; always registered, round the hook of 5187 |
| 1b2f10 | MoviePictures_Filled | prints the count of filled pictures before and after | PS2X_TRACE; always registered; calls the original, only prints |
| 001ce910 | Object_GetOpacity | goes up the chain of parents and looks for a ring; until one is found it does so on every call | PS2X_TRACE; runs the original; the chain is walked even when nothing is printed |
| 001eb170 | Matrix_InvertRigid | prints the row lengths of matrix and inverse | PS2X_LOOKAT (prints need PS2X_TRACE too); runs the original |
| 1f48e0 | Renderer_BuildPackets | counts calls | PS2X_TRACE; always registered; calls the original, only prints |
| 1f4dd0 | Renderer_Frame | counts calls | PS2X_TRACE; always registered; calls the original, only prints |
| 26c1c0 | Cache_Get | prints the first 49 calls and those with the key MpEg; stores the film texture address in g_fmvDbp | PS2X_TRACE; always registered; g_fmvDbp is read by nobody (radiata_override_support.cpp) |
| 271a40 | Room_SwitchUpdate | prints the step of the room change, once the jump table 3721c0 | PS2X_TRACE; always registered; calls the original, only prints |
| 272080 | Room_Update | prints the step of the room change at the start of the round | PS2X_TRACE; always registered; calls the original, only prints |
| 2742e0 | Scene_ShowAll | counts calls, prints the caller | PS2X_TRACE; always registered; calls the original, only prints |
| 274d20 | Room_SwapPlaces | counts calls and returns (table kBi) | PS2X_TRACE; always registered; calls the original, only prints |
| 00275030 | Room_SwitchOrder | prints place, bits, step and number of the room in that place | PS2X_TRACE; runs the original |
| 275150 | Room_Drop | counts calls (table kBk) | PS2X_TRACE; always registered; calls the original, only prints |
| 2753b0 | Room_TakeOut | counts calls and returns (table kBi) | PS2X_TRACE; always registered; calls the original, only prints |
| 276170 | Room_IsLoading | prints the places of the room and the answer | PS2X_TRACE; always registered; calls the original, only prints |
| 276200 | Room_Change | prints place, room number and state before, and the answer | PS2X_TRACE; always registered; calls the original, only prints |
| 276fc0 | GetFlag | logs flags asked on 37f850 with pad words; with PS2X_FORCEFLAG answers 1 for named flags | PS2X_TRACE; changes the game only with PS2X_FORCEFLAG |
| 277000 | SetFlag | counts calls and returns (table kBi) | PS2X_TRACE; always registered; calls the original, only prints |
| 277000 | SetFlag | calls the game, prints flag writes | PS2X_TRACE; registered unless PS2X_RADIATA_SCENE_TRACE=0; prints only with PS2X_TRACE=1; the hook of 277000 and the hook of 277000 chain on it |
| 277000 | SetFlag | logs flag number, value and caller | PS2X_TRACE; wrapped once more at the hook of 277000, both stay in the chain |
| 277000 | SetFlag | original, prints writes of story flags 0 and 63 | PS2X_LOOKUPPROBE; log only; also wrapped at another place and the hook of 277000, they chain |
| 2775a0 | Calendar_Runs | original, prints its answer | PS2X_LOOKUPPROBE; log only |
| 27a080 | Camera_ChooseTarget | counts calls, prints the caller | PS2X_TRACE; always registered; calls the original, only prints |
| 27a180 | Camera_Choose | counts calls, prints the caller | PS2X_TRACE; always registered; calls the original, only prints |
| 280e50 | Actor_FindIndex | original, prints why the leader has no place in the list | PS2X_LOOKUPPROBE; log only |
| 280eb0 | Actor_Find | original, keeps its answer for person 26ac | PS2X_LOOKUPPROBE; feeds the text of 280e50 |
| 282940 | Actor_MakeCopy | original, prints the end of the list afterwards | PS2X_LOOKUPPROBE; log only |
| 282d90 | Actor_Create | original, prints person and end of the list before and after | PS2X_LOOKUPPROBE; log only |
| 0028bdd0 | Player_NextEvent | counts | PS2X_TRACE; runs the original |
| 002a8e90 | IsPaused | counts, prints the answer and the eight module places | PS2X_TRACE; the original's answer goes on unchanged |
| 2a8e90 | IsPaused | logs every 64th answer with step, standstill, change of program and settings page | PS2X_SND_IOPACK / PS2X_WRAP_CENSUS; wrapped again at the hook of 2a8e90, both stay |
| 2a8e90 | IsPaused | original, prints its answer | PS2X_LOOKUPPROBE; log only; chained over the ones at the hook of 2a8e90 and another place |
| 2a9000 | Room_FindFile | counts, prints the file number, 0 = no such room (table kBk) | PS2X_TRACE; always registered; calls the original, only prints |
| 2a9380 | LoadTexture | calls the game, prints arguments and answer | PS2X_TRACE; registered unless PS2X_RADIATA_SCENE_TRACE=0; prints only with PS2X_TRACE=1 |
| 002a9e80 | Bundle_State | prints four words of the request of the bundle | PS2X_TRACE; runs the original |
| 2b1770 | Fades_State | logs the state of the fades and pad 1 | PS2X_TRACE; as above; wrapped again at the hook of 2b1770 (PS2X_FORCE2B1770 answers 0) and another place |
| 2b1770 | Fades_State | logs what Cond_Buttons gets; with PS2X_FORCE2B1770 answers 0 to it, so face buttons count during a fade | PS2X_TRACE; changes the game only with PS2X_FORCE2B1770 |
| 2b1770 | Fades_State | counts callers and logs answers | PS2X_REQWATCH; wraps another hook; prints only with PS2X_TRACE, too |
| 2b4370 | Module_State | logs the state of module 2, the field program | PS2X_TRACE; wrapped again at the hook of 2b4370, both stay |
| 2b4370 | Module_State | original, prints how far the menu program is loaded | PS2X_LOOKUPPROBE; log only |
| 2b43e0 | Module_SetValue | logs program number and value | PS2X_TRACE; as above; wrapped again at another place always and at another place behind a switch |
| 2b43e0 | Module_SetValue | calls the game, prints module and value | PS2X_TRACE; registered unless PS2X_RADIATA_SCENE_TRACE=0; prints only with PS2X_TRACE=1; chained on 6925; another place chains on it |
| 2b43e0 | Module_SetValue | logs calls with another object or a bad $ra | PS2X_SND_IOPACK / PS2X_WRAP_CENSUS; print needs PS2X_TRACE |
| 2b4440 | Module_EndAt | logs the place before and after | PS2X_TRACE; as above |
| 2b4540 | Module_EndObject | logs the step of the title and place 1 of the programs | PS2X_TRACE; as above |
| 2b4600 | Module_Start | logs program number, stop bits, answer | PS2X_TRACE; as above |
| 2b4d40 | Module_Update | calls the game, lists the eight module places every 30th round; with PS2X_FORCE_BANK3=1 clears bit 1 of the menu place once | PS2X_TRACE (writes memory only with PS2X_FORCE_BANK3); registered unless PS2X_RADIATA_SCENE_TRACE=0; prints only with PS2X_TRACE=1 |
| 2b4d40 2b5320 2b6810 3843d0 383ff0 | Module_Update, MainLoop, Game_Main, Title_Begin, Title_Update | count calls | PS2X_SND_IOPACK / PS2X_WRAP_CENSUS; five hooks; the last two only while the title's image is in |
| 002b5320 | MainLoop | counts entries, prints who calls | PS2X_TRACE; wrapped again at the hook of 2b5320, both run |
| 2b5320 | MainLoop | prints entry and resumed places of the main loop; also 1232, and the hook of 280e50 with PS2X_FRAMEPROBE | PS2X_TRACE; always registered; calls the original, only prints |
| 2b5320 | MainLoop | counts entries, then original | PS2X_FRAMEPROBE; does not count rounds, see X |
| 2b6810 | Game_Main | prints pointer 37f1f8, caller and stack; the function runs once | PS2X_TRACE; always registered; calls the original, only prints |
| 2b88d0 | PadsGame_OnDone | looks for changes in the save block around an empty function | PS2X_TIMERPROBE; can never show a change: the function between the two looks is empty |
| 2b88d0 | PadsGame_OnDone | prints buttons and 37f9c4 around an empty function | PS2X_LISTENPROBE; shows that buttons arrive; the byte cannot change here |
| 2bd780 | Film_Start | counts calls | PS2X_TRACE; always registered; wrapped again at the hook of 2c5990 and another place |
| 2bd780 | Film_Start | second wrapper round 5801 | PS2X_TRACE; says nothing new |
| 2bd780 | Film_Start | prints arguments, calls the game | PS2X_TRACE; registered unless PS2X_RADIATA_SCENE_TRACE=0; prints only with PS2X_TRACE=1 |
| 2bdac0 | Film_Update | logs the film in use (+4c) and whether it runs (+15e794) | PS2X_TRACE; always registered |
| 2bdc80 | Film_Construct | logs that it ran | PS2X_TRACE; always registered |
| 2bde20 | Pad_Read | counts calls, then original | PS2X_FRAMEPROBE; log only; called once a round, so this is the counter of rounds |
| 2c3080 | Program_ToMenu | prints entry, calls the game | PS2X_TRACE; registered unless PS2X_RADIATA_SCENE_TRACE=0; prints only with PS2X_TRACE=1 |
| 2c3700 | Fight_Enter | counts calls, prints first argument and caller | PS2X_TRACE; always registered; calls the original, only prints |
| 2c42c0 | Program_ToField | counts calls, prints first argument and caller | PS2X_TRACE; always registered; calls the original, only prints |
| 2c45c0 | Program_StepChange | counts calls, prints first argument and caller | PS2X_TRACE; always registered; calls the original, only prints |
| 002c4be0 | World_Update | counts, prints the entry's table and its bytes +e, +f | PS2X_TRACE; wrapped again at the hook of 2c4be0, the hook of 2c4be0, the hook of 2c69d0 |
| 2c4be0 | World_Update | room step +14e8, the first script place and the title step; also 1378, the hook of 2c4be0, another place | PS2X_TRACE; always registered; calls the original, only prints |
| 2c4be0 | World_Update | prints when the music step (+68 of the sound manager) is not 0 before or after the round | PS2X_TRACE; always registered; calls the original, only prints |
| 2c4be0 | World_Update | counts calls | PS2X_TRACE; always registered; one of five wrappers of it, the last is 10415 |
| 2c4be0 | World_Update | lists the open windows, calls the game | PS2X_TRACE; registered unless PS2X_RADIATA_SCENE_TRACE=0; prints only with PS2X_TRACE=1; PS2X_OBJLIST=0 off; chained on 1378, the hook of 2c4be0, the hook of 2c4be0 |
| 2c4fc0 | Time_Step | original, prints both calendar clocks and the time step | PS2X_LOOKUPPROBE; log only |
| 2c5240 | Time_CheckDisc | logs pad 1 (held, just pressed) when it changes, calls the original | PS2X_TRACE; always registered; the function only looks at START |
| 002c55d0 | CmdXX_None | counts, prints who calls | PS2X_TRACE; no script on the disc uses such a number, so it stays silent |
| 002c55e0 | Script_RunAll | counts; with switches prints memory card object, command table, search for a name in memory | PS2X_TRACE, PS2X_MGRDUMP, PS2X_EVDCMD; wrapped again at the hook of 2c55e0, both run |
| 002c55e0 | Script_RunAll | prints stop flags +2a40, +2a41 and script 0; measures the time of the call | PS2X_TRACE; runs the wrapper of 1661 |
| 002c5990 | Script_Run | counts; histogram of its four arguments with the switch | PS2X_TRACE, PS2X_EVDCMD; wrapped again at the hook of 2c5990, other places |
| 2c5990 | Script_Run | logs the command table once and counts commands of script place 0 only (see X) | PS2X_TRACE; always registered; wrapped again at another place and, with PS2X_CURWATCH, another place |
| 2c5990 | Script_Run | logs when script place 0 stands at the same command (see X) | PS2X_TRACE; as above, round 5839 |
| 2c5990 | Script_Run | notes the next command at each entry, times how long it stays the same; feeds g_curLoopCursor | PS2X_CURWATCH; without it loopCursor is 0 in all other logs |
| 002c5da0 | Script_Stop | counts | PS2X_TRACE; runs the original |
| 002c6390 | Script_Start | counts | PS2X_TRACE; wrapped again at the hook of 2c6390, the hook of 2b1770 |
| 2c6390 | Script_Start | counts calls, prints the caller; the hook of 2b1770 wraps it again | PS2X_TRACE; always registered; calls the original, only prints |
| 2c6390 | Script_Start | logs the first 12 starts of scripts | PS2X_TRACE; installed by default |
| 002c69d0 | Script_FindSlot | prints the running scripts of the 48 places | PS2X_TRACE; wrapped again at the hook of 2c69d0, another place |
| 2c69d0 | Script_FindSlot | logs question and answer of the title's call (ra 383884), can answer -1 there after n calls | PS2X_TRACE; changes the answer with PS2X_FORCE2C69D0; always registered; wrapped again at other places |
| 2c69d0 | Script_FindSlot | calls the game, prints answers, those of the title apart | PS2X_TRACE; registered unless PS2X_RADIATA_SCENE_TRACE=0; prints only with PS2X_TRACE=1; chained on 2558 and the hook of 2c69d0, another place wraps it |
| 2c69d0 | Script_FindSlot | follows script 100 (hex), the title menu: its next command, operands, table entry | PS2X_TRACE; works on every search with number 100; keeps counters even when silent |
| 2c6aa0 | Script_FindFree | counts calls, prints the caller | PS2X_TRACE; always registered; calls the original, only prints |
| 2c7310 | Script_SetVar | logs variable, value, caller | PS2X_TRACE; as above; wrapped again at the hook of 2c7310 always |
| 2c7310 | Script_SetVar | logs variable, value, caller; first call prints the table of conditions | PS2X_TRACE; installed by default |
| 2c7310 2c7390 277c90 239960 1eac50 1ea360 | Script_SetVar, Script_GetVar, Room_PartMotionValue, Scene_FindByName, Matrix_ToAngles, Quat_ToAngles | counts calls, those from command 4e apart | PS2X_SIGWATCH; six hooks; print needs PS2X_TRACE |
| 2c7310 | Script_SetVar | logs the value command 4e stores | PS2X_ANGWATCH; wraps the hooks before it |
| 2c7390 | Script_GetVar | logs variable and value | PS2X_TRACE; as above; more lines with PS2X_SCRIPTLOG; wrapped at other places behind switches |
| 2c7390 | Script_GetVar | logs the variable read | PS2X_VARWATCH; print needs PS2X_TRACE |
| 2c7840 | Script_ResolveActor | counts calls | PS2X_TRACE; always registered; calls the original, only prints |
| 2ca180 | Script_Condition | logs kind of condition and answer | PS2X_TRACE; registered unless PS2X_RADIATA_SCENE_TRACE=0; another place wraps it with PS2X_CONDWATCH |
| 2ca180 | Script_Condition | logs kind, argument, place in the script and yes/no per kind | PS2X_CONDWATCH; print needs PS2X_TRACE |
| 002ca310 | Script_Waits | counts, prints the eight waits and the answer | PS2X_TRACE; wrapped again at the hook of 2ca310 |
| 2ca310 | Script_Waits | every 250th call: the waits of the script and the sound manager; also wrapped at the hook of 2ca310 | PS2X_TRACE; always registered; calls the original, only prints |
| 2ccfe0 | Cmd10_Flags | logs which story flags a script writes | PS2X_TRACE; as above |
| 002cd630 | Cmd04_Start | counts | PS2X_TRACE; runs the original |
| 2cd970 | Cmd03_Wait | counts script waits | PS2X_TRACE; always registered; calls the original, only prints |
| 2cdc90 | Cmd02_JumpIf | logs place, jump word and condition | PS2X_TRACE; registered unless PS2X_RADIATA_SCENE_TRACE=0 |
| 2ce030 | Cmd00_End | counts script ends | PS2X_TRACE; always registered; calls the original, only prints |
| 002d4940 | Cmd4e_RoomAsk | counts, prints arguments and answer | PS2X_TRACE; runs the original |
| 002d8970 | Cmd7d_FilmEnd | counts, prints who calls | PS2X_TRACE; runs the original |
| 2d89a0 | Cmd7c_FilmStart | counts calls | PS2X_TRACE; always registered |
| 002d89f0 | Cmd7a_SoundMute | counts, prints who calls | PS2X_TRACE; runs the original |
| 002d8a40 | Cmd79_Listener | counts, prints who calls | PS2X_TRACE; runs the original |
| 2dad90 | Cmdc1_RoomOf | counts, calls the game | PS2X_TRACE; registered unless PS2X_RADIATA_SCENE_TRACE=0; prints only with PS2X_TRACE=1; the count is printed by 10479 |
| 2daff0 | Cmdc0_Plan | counts, calls the game | PS2X_TRACE; registered unless PS2X_RADIATA_SCENE_TRACE=0; prints only with PS2X_TRACE=1; the count is printed by 10479 |
| 2dd580 | Sound_Update | prints the ordered music: place, flags, fade, step +68. Seen by player_hooks.cpp as well | PS2X_TRACE; always registered; calls the original, only prints |
| 2de1f0 | Sound_StopKind | counts calls and returns (table kBi) | PS2X_TRACE; always registered; calls the original, only prints |
| 2f36f0 | Wait_GoesOn | original, then counts kinds of waits; can declare waits for films, loading and the night as over | PS2X_MOVIEWAIT_SHIM, PS2X_SUBSYSWAIT_SHIM, PS2X_SEL09_SHIM (texts PS2X_TRACE); always registered; without switches it changes nothing but takes a lock and a map entry for every wait in every round |
| 301200 | Window_Tell | prints arguments and caller, calls the game | PS2X_TRACE; registered unless PS2X_RADIATA_SCENE_TRACE=0; prints only with PS2X_TRACE=1; other places chain on it |
| 301200 | Window_Tell | counts orders by window, prints those to window 19; with PS2X_RADIATA_FORCE_W writes the answer | PS2X_TRACE (writes memory only with PS2X_RADIATA_FORCE_W); registered unless PS2X_RADIATA_SCENE_TRACE=0; prints only with PS2X_TRACE=1; chained on 10329 |
| 301200 | Window_Tell | logs order, list of open windows and the answer W before and after | PS2X_RADIATA_FACTORY_TRACE; wraps the hook of 10617 |
| 301440 | Window_Open | counts by window number, calls the game | PS2X_TRACE; registered unless PS2X_RADIATA_SCENE_TRACE=0; prints only with PS2X_TRACE=1 |
| 304500 | Request_State | prints object and answer, counts g_pollCalls (read at the hook of 2c55e0 and the hook of 2c55e0) | PS2X_TRACE; always registered; calls the original, only prints |
| 304850 | Request_Start | notes the file number in g_lastSizeFileNo during the call, dumps state +18 before and after | PS2X_TRACE; registered unless PS2X_RADIATA_SCENE_TRACE=0; prints only with PS2X_TRACE=1; g_lastSizeFileNo only feeds other probes |
| 3049a0 | Request_ReadDone | counts finished reads | PS2X_TRACE; always registered; calls the original, only prints |
| 305340 | Card_ReadStep | logs bytes of the wrong object (a0 instead of a1, see X), can write 1 there | PS2X_TRACE; writes with PS2X_MC_FORCE_E54; always registered |
| 003055d0 and others | Card_Watch and others | prints the step of the card slot (+46) before and after a function | PS2X_TRACE; only the template is in this part, the addresses are registered in part 3 |
| 3055d0 | Card_Watch | logs +46 of the slot whose turn it is, before and after | PS2X_TRACE; probeE46Writer, always registered |
| 305790 | Card_Update | counts calls | PS2X_TRACE; always registered |
| 3059d0 | Card_Exists | the same log | PS2X_TRACE; always registered |
| 305a50 | Card_List | the same log | PS2X_TRACE; always registered |
| 305b00 | Card_Delete | the same log | PS2X_TRACE; always registered |
| 305b70 | Card_WriteFiles | the same log | PS2X_TRACE; always registered |
| 305be0 | Card_Read | the same log | PS2X_TRACE; always registered; the hook of 2c69d0 wraps it a second time, every line comes twice |
| 305be0 | Card_Read | second wrapper round 5741 | PS2X_TRACE; says nothing that 5741 does not say |
| 305ca0 | Card_Format | the same log | PS2X_TRACE; always registered |
| 305ff0 | Card_Ready | original, prints the five conditions | PS2X_LOOKUPPROBE; log only |
| 30c170 | Texture_IsLoading | calls the game, dumps the disc order of the place | PS2X_TRACE; registered unless PS2X_RADIATA_SCENE_TRACE=0; prints only with PS2X_TRACE=1 |
| 30fd80 | RingList_Append | logs the first 8 calls | PS2X_RADIATA_FACTORY_TRACE; print needs PS2X_TRACE |
| 00314fe0 | DebugText_Begin | counts, prints who calls | PS2X_TRACE; runs the original |
| 3175f0 | Window_Update | logs the values that decide whether the answer is put back to -1 | PS2X_RADIATA_FACTORY_TRACE; only -1 is written here, not the answer |
| 3177c0 | Window_StepRun | prints window, page, page methods, calls the game | PS2X_TRACE; registered unless PS2X_RADIATA_SCENE_TRACE=0; prints only with PS2X_TRACE=1; PS2X_TICKDISP=0 off |
| 317970 | Window_Order | keeps the window in g_menuInstance, prints order and answer, calls the game | PS2X_TRACE; registered unless PS2X_RADIATA_SCENE_TRACE=0; prints only with PS2X_TRACE=1 |
| 381b70 384ed0 386870 38b2d0 385380 2a98d0 3866a0 385880 385580 385620 3856f0 30dfb0 | Install_End, (inside Title_CardWarning), Title_LoadPage, (inside TitleSaveList_Step), Save_Apply, File182_Order, Title_ApplySave, (inside Save_Apply), -, -, -, Layer_Clear | count, call the game | PS2X_TRACE; registered unless PS2X_RADIATA_SCENE_TRACE=0; prints only with PS2X_TRACE=1; 385580, 385620, 3856f0 are dead (no entry in the title image); only 2a98d0 and 30dfb0 outlive the title |
| 382c50 (title) | Title_Settings | logs the fields of the settings, can write their +30 = 1 once | PS2X_TRACE; writes with PS2X_FORCE_MENU30; as above; the hook of 382c50 wraps it with PS2X_LOOKUPPROBE; play.py and drive.py take the force switch away |
| 382c50 (title) | Title_Settings | original, prints changes of the title's step, a dump after 200 rounds in step 71 | PS2X_LOOKUPPROBE; log only |
| 382f10 (field) | Jack_LoadFigure | original, prints the end of the actor list | PS2X_MENUPROBE with PS2X_BANKSWAP; log only |
| 383380 (title) | Title_NewGame | logs the step before and after | PS2X_TRACE; as above |
| 383400 (title) | Title_MenuChosen | logs $s2, $s3, two story flags and the step, calls the original; can write step 41 once | PS2X_TRACE; writes with PS2X_FORCE3F; always registered; the hook of 383400 (PS2X_LOOKUPPROBE block) wraps it again and calls on |
| 383400 (title) | Title_MenuChosen | prints flags 3a0 to 3a3, then original | PS2X_LOOKUPPROBE; log only; in the start-up image, so gone while field or battle is active and back with the title |
| 383500 | middle of Title_MenuChosen (383400) | logs [37f864] before and after | PS2X_TRACE; no function of the game; 37f864 is not the title's step, so the log says nothing (X below) |
| 383610 (title) | Title_RunMenu | logs ten words at 1d5a910 when they change, calls the original | PS2X_TRACE; always registered; wrapped again at other places, both call on |
| 383610 | Title_RunMenu | prints steps and some fields of the title object, calls the game | PS2X_TRACE; registered unless PS2X_RADIATA_SCENE_TRACE=0; prints only with PS2X_TRACE=1; title image only (the slot is replaced when another image is activated); chained: 8912 wraps it |
| 383610 | Title_RunMenu | prints inner step and the busy bits of the room object, calls the game | PS2X_TRACE; registered unless PS2X_RADIATA_SCENE_TRACE=0; prints only with PS2X_TRACE=1; title image only (the slot is replaced when another image is activated); outermost of three on this address |
| 383940 (title) | Title_SetMenuCursor | logs +7a (a card has a save) and flags 3a2, 3a3; first call: six entries of the condition table | PS2X_TRACE; as above; wrapped again at another place |
| 383940 | Title_SetMenuCursor | prints flags 3a0-3a3 before and after, calls the game | PS2X_TRACE; registered unless PS2X_RADIATA_SCENE_TRACE=0; prints only with PS2X_TRACE=1; title image only (the slot is replaced when another image is activated); chained on 6679 |
| 383e50 | Title_StartLogo | counts calls, prints the caller; only in the title program, other programs replace the entry | PS2X_TRACE; always registered; calls the original, only prints |
| 383ff0 (title) | Title_Update | logs the step and the number of the image at 381184 | PS2X_TRACE; as above; another place wraps it again |
| 383ff0 | Title_Update | notes the step at [title+14] and publishes it (g_radiataSceneState); logs window answer W, flag word, order counts | PS2X_TRACE; installed by default (off with PS2X_RADIATA_SCENE_TRACE=0) but prints only then; nobody reads the published step |
| 384930 (field) | Field_Walk | prints 37f9c4, then original | PS2X_MENUPROBE with PS2X_BANKSWAP; log only |
| 384ce0 | Title_CardWarning | counts calls, prints the caller; only in the title program, other programs replace the entry | PS2X_TRACE; always registered; calls the original, only prints |
| 384ed0 (field) | Field_Begin | prints step and 37f9d2 before and after | PS2X_MENUPROBE with PS2X_BANKSWAP; log only |
| 385380-386694, each word | title: Save_Apply; field: Field_Step, Field_Construct, Kick_Wall ... | logs where the range is entered | PS2X_RANGE385 (inside the IOPACK block); goes when the field image is put in: its table is written over |
| 385380 | title: Save_Apply | logs pc, $ra, $sp | PS2X_SND_IOPACK / PS2X_WRAP_CENSUS; sits on one place only, so its MID-BODY case can not come; Field_Step is never seen |
| 385e90 385f30 385f60 3864f0 3865d0 3866a0 3866d0 | title: five places in Save_Apply, Title_ApplySave, a place in it | count calls | PS2X_SND_IOPACK / PS2X_WRAP_CENSUS; seven hooks; gone once field or battle image is in, where these addresses are real functions |
| 386c20 | TitleSaveWindow_Number | meant as the order handler of window 19, prints left-over registers, calls the game | PS2X_TRACE; registered unless PS2X_RADIATA_SCENE_TRACE=0; prints only with PS2X_TRACE=1; title image only (the slot is replaced when another image is activated) |
| 386c40 | TitleSaveWindow_MakePage | logs +14 before and after | PS2X_RADIATA_FACTORY_TRACE; function never writes +14 |
| 3872f0 (field) | Doors_Update | counts, then original | PS2X_MENUPROBE with PS2X_BANKSWAP; log only |
| 387e90 (field) | Jack_Update | prints the conditions for opening a menu and changes of the field's step | PS2X_MENUPROBE with PS2X_BANKSWAP; log only |
| 3884f0 | TitleSavePage_Finish | prints the answer (+14) of the last window told something, calls the game | PS2X_TRACE; registered unless PS2X_RADIATA_SCENE_TRACE=0; prints only with PS2X_TRACE=1; title image only (the slot is replaced when another image is activated) |
| 389060 | in the title inside TitleSavePage_IsLoading (10388ed0); Person_SetPlan only in the field image | counts, calls the game | PS2X_TRACE; registered unless PS2X_RADIATA_SCENE_TRACE=0; prints only with PS2X_TRACE=1; title image only (the slot is replaced when another image is activated); so it never counts Person_SetPlan |
| 389450 | TitleSavePage_Step | notes changes of the step pointer +7e4, prints the counters, calls the game | PS2X_TRACE; registered unless PS2X_RADIATA_SCENE_TRACE=0; prints only with PS2X_TRACE=1; title image only (the slot is replaced when another image is activated); the hook of 389450 may chain on it |
| 412270 | MenuModule_Construct | calls the game, then dumps the new menu object and its method table | PS2X_TRACE; registered unless PS2X_RADIATA_SCENE_TRACE=0; prints only with PS2X_TRACE=1; image 5 at 3f5800 |
| 417a00 (menu program) | Settings_Update | logs list, open page and answers, can overwrite the row taken | PS2X_TRACE; writes with PS2X_FORCE_ENTRY; as above; RADIATA.md: the row "Screen" is taken over before, in dispatchGuestBranch |
| 417e90 (menu program) | Settings_End | logs +30 and the sound manager's +68 | PS2X_TRACE; as above; another place wraps it behind a switch |
| 417e90 | Settings_End | in step 71 sets the sound manager's step (+68) to 0 before the call | PS2X_SND68_INTHREAD; way round, changes the game; not on by default |

## Dead (13)

| address | in the game | what the hook does | when, why |
|---|---|---|---|
| 12a440 | SLZ_Unpack16 | was to exchange the code when the head of an image is unpacked | behind PS2X_BANKSWAP, and the hook on 12b480 unpacks type 3 itself; it runs only with PS2X_NO_NATIVE_SLE=1 as well |
| 12a840 | SLZ_Unpack16Tail | was to run the end of the unpacker without yielding | as 12a440 |
| 2c3080 | Program_ToMenu | stands in the table kDp and its counter is printed, but no registerFunction(kDp[3].a) exists | only kDp[0] to kDp[2] are registered (3264-3269), so caseC always prints 0 |
| 34f2b0 | none: data between code and Film_Table | would count calls | not code: no function and no table entry there |
| 00374fe0 | Init_ScriptCommands | original, then 376fe0 if there is such a function | the function is whole today; register_functions.cpp has no entry at 376fe0, so hasFunction is false and only the original runs |
| 383630 | none: middle of Title_RunMenu | sits on an address inside the title's 383610, where nobody calls | no function begins there in the title; 383630 is one only in the fight (Reward_Start), whose table is put in later without this hook; caller 383678 belongs to 383610 |
| 384080 | inside Title_Update (10383ff0) | meant to log the title step in $v0 and publish it as g_radiataSceneState | no function begins there in the title image: the base table has no entry, Title_Update runs as one body from 383ff0. In a fight 384080 is ItemAttacks_Load, but activating image 4 replaces the slot |
| 385380 (field) | Field_Step | prints the jump table 3c0460 | armed only by the hook on 12a440, which no longer runs |
| 389450 | - (middle of Person_EnterLeave 389430 in the field) | counts calls | no function begins there in the field image, so hasFunction is false after the exchange; the start-up image has another function there (TitleSavePage_Step) |
| 389720 | - (middle of a field function; Fighter_HasWorn in the battle image) | counts calls | only the battle image has a function at this address (register_functions_b4.cpp) |
| 38eac0 (title) | none: middle of TitleSave_Read (38e990) | would log only if a thread were resumed exactly there | no call goes there in the title; field and fight put their own tables over it (bank_switch.cpp), so the fight's Ailment_PlaceFigure is not seen either |
| 38eb50 (title) | none: middle of TitleSave_Read | as above | JobList_FillEntries of the field has this address, but its table replaces the hook |
| 38f510 (title) | none: middle of TitleSave_List (38f280) | as above | FigureOrderEnd_Destruct of the fight has this address, but its table replaces the hook |

## Where a hook does not do what the game does

Found by reading both sides, not by running. Almost all of it is in logs or behind switches that are off. The address or mark is the nearest one in the file.

- [lookat]: sceDevctl always answers 0. For command 4807 to hdd0: 0 means that a disk is there: HardDiskThread_Run then notes +14 and +55 = 0, works on (partition, free room) and sets +1c = 1, so HardDisk_IsThere gives 1. A missing device needs an answer that is not 0. Output buffer t0/t1 stays unwritten (asm/elf/f_00132da0.s 132dd8-132e30, 133060; functions.txt 00132c40; f_00119e10.s)
- [0]: the search for the counter and for its place stop after 64 entries; the game has 128 counters and goes to the end of the list. With more than 64 in it the new one lands out of order and a double one is not seen (not to be expected: only 64 alarms) (asm/elf/f_0011d090.s 11d0c0-11d0e8; functions.txt 0011d4c8, 0011de80)
- [evdwalk]: [walk] looks for the entry in the array +6c before UpdateAll has made it; +6c is 0 outside the walk, so it is never found; the count +c also leaves out the lists behind (+70) (asm/elf/f_00139f60.s 139f88-139fdc, 13a0f0)
- [copydst]: prints "hw 0x003804BC" as the right place of 2d89a0; by the code it is 3804c8, and 3804bc belongs to command 7b (CmdXX_None) (named/game/Init/Init_ScriptCommands.cpp Table[123], Table[124])
- [evdgate]: wouldRetire asks for bit 4 of +1 to be clear; the game only takes over the stopped groups of the actor (+2) in that case and goes on to Script_Waits all the same (named/game/Script/Script_RunAll.cpp; asm/ovl_1a2380/f_002c55e0.s 2c5634-2c5690)
- [sp]: [scanret] reads the first wait at the fixed address 628da0, right only for a runner at 628d20 and for script 0; the comments of this file have the runner at 628ac0 and 628730. It must be a1 + 80 of the call (named/game/Script/Script_Waits.c)
- 0x002A9E80: [fork] prints +0 to +c of the request; the state that is asked for stands at +18 (data +14) and is not shown (named/game/Request/Request_State.c)
- [4]: the fourth entry (2c3080) is never registered, its counter always prints 0: "never entered" from this probe proves nothing (lines 3264-3269; named/game/shared/ovl_1a2380_1.c)
- [3]: 383630 is not a function of the title; the caller 383678 lies in 383610 (Title_RunMenu). Hook the latter (docs/functions.txt 10383610)
- [reap]: 138b30 has one argument, the queue in $a0. $a1 is read as the queue, so srv+2D is chance; it should be a0 + 2d (named/system/DiscQueue/DiscQueue_FinishCurrent.cpp)
- [fsslot]: takes *(queue+14) for an array of pointers; it is an array of orders of 2c bytes. Right: bse + q * 0x2c (named/system/Disc/Disc_Read.cpp)
- [ack]: request pointer of a place read at a0 + c0*n + bc; the place begins at +4, so it is at +c0. obj[+BC] is the word before it (named/game/Room/Room_Change.cpp roomPlace = rooms + n*c0 + 4, +bc)
- [0]: the "!CLEAR-BLOCKED" test reads ea + 2; the code tests bit 0 of +2 of the place, that is ea + 6, and it blocks no clearing (named/game/Room/Room_Change.cpp; machine code 276250-276268)
- [poll]: the same: the request is at ea + c0, not ea + bc; "obj=0" in the log was read off the wrong word (named/game/Room/Room_Change.cpp)
- 0x002DD580: "TAKES-ENQUEUE" leaves out the step (+68 has to be 6) and +3c = -1 (nothing ordered), where it even reads 14 (hex) bytes before the object (named/game/Sound/Sound_Update.cpp case 6)
- [0]: with PS2X_SND_POS or PS2X_SND_HOLD it writes its own counter over the answer that SoundThread_Answer has put at +3c0; with the sound processor emulated the real place in the music is lost (named/system/SoundThread/SoundThread_Answer.cpp, docs/functions.txt 0013ddc0)
- 0x0013D270: "WOULD-CALL" wants command +4 == 0; the function is called whenever +8 is not 0, with or without +4 (named/system/SoundThread/SoundThread_Answer.cpp)
- 0x0012EFB0: "NO-INCREMENT(bailed early)": the function has no early way out (named/system/shared/elf_2.c MusicStream_Began)
- [fmvup]: decodeRing reads film + 15e640; the player lies at +c0, so its pictures are at film + 15e700, the word printed before it. The second number is something else (named/game/Movie/Movie_Draw.c; docs/globals.txt 0014e730, 0014e938)
- [fmvup]: names exchanged: +80a0 is the width, +80a4 the height (named/game/MoviePictures/MoviePictures_BuildList.cpp)
- 0x00383400: $s2 is read at the start of Title_MenuChosen, where it is still the caller's; the flag number is put into it at 3834f0. word0, bit0, bit1 are therefore meaningless. The line printed at the hook of 383400 says 0x383500 but 383400 is hooked. To see the choice read flags 3a0 to 3a3 (word +84 of the save block) (named/title/Title/Title_MenuChosen.c; first lines of func_00383400_0x383400.cpp)
- [st3f]: PS2X_FORCE3F writes step 41 without Game_EnteredFrom (37f9d2) = 2, Text_FreeGroup(3), Room_Drop and clearing +510 of the save block, which the game does before it (named/title/Title/Title_MenuChosen.c)
- [titlepad]: the log shows UP and CROSS, but the hooked function looks only at START (8) of the pressed buttons (named/game/Time/Time_CheckDisc.cpp)
- [0x54]: the three addresses are not starts of functions in the title image the hooks are put on: middle of TitleSave_Read (38e990) and TitleSave_List (38f280). Hook 38e990 and 38f280 instead, or leave them out (func_0038E990_0x38e990.cpp, func_0038F280_0x38f280.cpp, named/title/TitleSave/TitleSave_Read.cpp)
- [2]: reads script +8 and +c from $a0, which is the runner; the script is $a1. As the runner begins with script 0 the histogram counts the command of place 0 again at every call, whichever script runs, and only the first command of a call. A film command (7c) in any other script is never seen: use $a1, or trust the hook on 2d89a0 (named/game/Script/Script_Run.cpp, docs/fields.md 20a and 20b)
- 0x00305340: Card_ReadStep(card, slot): the slot is $a1. The hook takes $a0, the card object of 20 bytes, so e46 and e54 are read from the heap block behind it (named/game/Card/Card_ReadStep.cpp, Card_Update.cpp, Game_Construct.cpp (operator new(0x20)))
- [0]: PS2X_MC_FORCE_E54 writes 1 to card + 54, past the end of that object: it can damage another heap block, and never reaches the slot. In the slot it would claim a save that is not there (the same, and named/title/Title/Title_WatchCards.cpp)
- [widgetvt]: +298 of the page is its number of files, the log calls it number of entries to select (named/game/Page/Page_FilesPending.cpp)
- [forcemenu30]: PS2X_FORCE_MENU30 sets +30 without the rest of Settings_End: Settings_DropPage, Room_SetSkyColour, Pad_StickAsCross put back; it also does not wait for fade and music (named/menu/shared/ovl_3f5800.c:205)
- [guard2obj]: [guard2obj] reads the sound manager as an object with a class table and a list: it has no table, +68 is a step number, +6c and +70 are pointers to the listener's parts. All "entries" printed are other objects of the heap (docs/fields.md 24a, named/game/Sound/Sound_Update.cpp)
- [menustate2]: $a2 is read at the start of Settings_Update, where it is the caller's; the 1 it is compared with is set inside. It only adds noise to the key that decides about printing (named/menu/Settings/Settings_Update.cpp)
- [menustate2]: "GUARD2 FAILS" is printed for +e4 not 1, but 2 (a row taken, also End) is the usual good case; only 0 means no answer yet (named/menu/Settings/Settings_Update.cpp)
- [vmpark]: the same mistake in [vmpark]: slot = $a0 is the runner, so always script place 0; its "same place" count rises whenever several scripts run in one round (named/game/Script/Script_Run.cpp)
- [w928]: dst = $a0 is the unused unpacker object, not the target ($a2): the "nonZero" counts of [slz] and the file of PS2X_DUMP_PLAIN say nothing about the unpacked data (named/system/SLZ/SLZ_Unpack.c)
- [0]: the block number ($a3) is not looked at: always block 0. SLZ_Unpack walks +c a3 times first and returns 0 when there are fewer blocks. No harm today: only StartUp passes a number above 0, for file 1, whose blocks are type 2 and go to the game (named/system/SLZ/SLZ_Unpack.c; named/system/StartUp/StartUp.cpp:182; docs/recomp-engine.md:111)
- [i]: leaves an SLE block scrambled at its place and uses a fixed key; the game descrambles in place, makes the third letter Z and uses the key at 19e9f0. Same result in the target; matters only to somebody who reads the source afterwards (named/system/SLE/SLE_Descramble.c)
- [fmv]: (only with PS2X_SKIPFMV not 0) ends the card watch in the middle of a round: +7a (a card has a save) can stay 0, then the title menu starts on New Game instead of Load; +7b = 3 also hides the warning when no card is there (named/title/Title/Title_WatchCards.cpp; named/title/Title/Title_SetMenuCursor.c)
- [modrestore]: Not run in the program, read only: `!boundsSane` is also true for a right image without constructors (+18 = +1c), so the ELF segment is copied over the image that has just been unpacked. Harmless when title (2) and menu (5) come first at their places, as after a normal start (Title_StartLogo orders the menu). But if a saved state is loaded before that and the first image activated at 3f5800 is the results (6), its data 401440-401680 is overwritten with menu code (496 of 576 bytes differ: part lists and step pointers of the results page); if the first one at 381180 is the field (3), its header becomes the title's (381184 reads 2, which the engine takes for "title") (image headers in input/overlays; segments 2 and 3 of ps2recomp/banks/base/radiata_combined.elf; docs/globals.txt 204014b0-20401650; named/system/Image/Image_Activate.c (the game only skips an empty list))
- [0]: counts before it compares with the head: an empty list is printed as nodes=1 with methods 1553d0 (the head itself), and "LIST EMPTY" can never be printed. The game compares first (named/game/World/World_Update.cpp)
- [w14]: g_menuInstance is the window told last, whichever it is, not window 19; [w14] can therefore watch the wrong window (named/game/Window/Window_Order.cpp (all windows))
- [cmd]: 386c20 has no order and no value: it returns 13. cmd ($a2) and arg ($a3) are leftovers of Window_Tell (named/title/shared/ovl_381180_a.c (10386c20))
- [sceneobj]: reads [0x37F864] as the title's step. That is game object +14, inside the first program place (+4 to +2f); the step is +14 of the title's own object ($a0 of 383ff0, 0x01D5A924 in these runs). "[sel] state" is never the step (docs/globals.txt 0037f850, named/title/Title/Title_MenuChosen.c)
- [ramtab]: the "elf says" line is wrong by one record: 256 = 2ca170 (always), 257 = 2ca070 (flags), 258 = 2c9fd0 (variable), 259 = 2c9dd0 (buttons). Compared with it a right table looks shifted (docs/functions.txt 002ca170, 002ca070, 002c9fd0, 002c9dd0)
- [0]: PS2X_FORCEFLAG=1 forces 891, 892 = talking and kicking locked: Cond_Buttons then clears bits 2 and 3 of the functions in the script itself, for good. Does the opposite of helping a script that waits for a button (named/game/Cond/Cond_Buttons.cpp)
- [64]: takes the number of arguments from bits 16-23 of the command; the game takes bits 8-15 (16-23 are the command's own marks). nOper and the ASCII dump are wrong; [curwatch] at another place has it right (named/game/Script/Script_Run.cpp)
- [varwatch]: reads variables up to 4095 from the save block. Only 0-255 lie there; 1000-1009 are at +34 of the script, 1100-1102 are bits of its record, others give 0 (named/game/Script/Script_GetVar.cpp)
- [setter]: "resetFires=YES" for a1 < +24 alone. The game also wants the answer not -1, a page, no files pending and widget count (page+8) == a1, so YES is printed for every normal page (named/game/Window/Window_Update.cpp)
- [0]: sets the sound manager's step to 0 from any step 1 to 7. In 1 to 6 the piece in work, its place (+3c) and its file order (step 5) are left as they are; case 0 then begins the change anew. Only from 7 is it what the game does itself (named/game/Sound/Sound_Update.cpp)
- [m]: writes "the music sounds" into the status block whenever the state is 1 or 2, whether a block has come or not, so Voice_Update goes to state 2 at the next status before anything sounds; words 20 and 24, by which it sends blocks and ends, stay untouched (named/system/Voice/Voice_Update.cpp)
- [gate02]: calls bits 2-3 of 0x37F9C4 a menu selection ("WAITING", "should advance to state 4"). They are the kind of night or waking up and are 0 in normal play (docs/globals.txt 0037f9c4)
- [gate02]: prints "G3 BLOCKS" / "G4 BLOCKS" and the next step from the settings page in every step; it is true only in step 0x71 (named/title/Title/Title_Settings.cpp)
- [gate02]: log says NO-WRITER for 0x02; bit 2 of 0x37F9C7 is written every round by Time_CheckDisc. "fade!=0 pump COLD" is a standstill still running (named/game/Time/Time_CheckDisc.cpp, named/game/Module/Module_Update.cpp)
- [0]: log says messages 4 and 2 arm +28. Only 0 does; 2 sets +74, 4 sends the next block (named/system/Sound/Sound_StatusArrived.c)
- [1]: logs $v0 of 13cdb0 as the answer that decides the branch. The function gives none; +28 of the stream decides (named/system/Music/Music_SendBlock.c, asm/elf/f_0013ba50.s 13bcc8)
- [0]: answers 1 for every question while a piece plays, also for other sounds (fifth argument not 1 or 2). There the game sends command 13 and gives back the number of the order; here no order goes out and the caller waits for order 1 (named/system/shared/elf_1.c Sound_IsHandlePlaying)
- [31]: Never reports pictures it still holds: Movie_Update ends a film once the file is read, the stream is empty and Mpeg_NothingKept says yes. That asks a word of the game's own decoder (+4), which stays 0 here, so the last one or two pictures in the host's queue can be lost. By reading, not seen in a run. The end mark (first word) is never set either; Movie_DecodeRest (1af9e0) would loop for good, but only Movie_Drain calls it. (named/game/Movie/Movie_Update.cpp; asm f_001a8698.s, f_001a86a8.s, f_001a7cd8.s)
- [4]: Without a decoded picture the hook fills the target magenta and returns; Movie_NextPicture then counts it as a picture and shows it. The game's function stays in its loop, calling for data, until a picture is there; when it gives up it returns -1 and leaves the target alone. (asm/ovl_1a2380/f_001a7cd8.s; named/system/Movie/Movie_NextPicture.cpp)
- [wait09]: Log only: a wait has 12 bytes, from script + 80 on, and need not lie on a multiple of 16; the mask 0x01FFFFF0 prints bytes of the wait before it. Should be 0x01FFFFFC. (named/game/Script/Script_Waits.c (wait += 0xc))
- [gate09]: Log only: "SHOULD RELEASE" / "BLOCKED" is the test for value 0; for value 1 (the night, the case the switch was made for) the game asks bits 2-3 of 37f9c4 instead. (named/game/Wait/Wait_GoesOn.cpp case 9)
- [subsyswait]: Behind switches: v0 = 0 is written without looking whether the original has come to its end (pc == ra); Wait_GoesOn calls other functions and may have been interrupted, then a register is changed in the middle of it. The same at another place. (named/game/Wait/Wait_GoesOn.cpp case 2 and 11; docs/recomp-engine.md (a hook must check pc == ra))
- [film]: Log only (PS2X_FILMLOG): "low" leaves out that the disc must be reading (+d983), and the start condition of 80000 bytes. (named/system/Movie/Movie_NextPicture.cpp)
- [fmvgate]: Log only: E tests waiting + sent bytes; the game tests only the waiting ones, and only while the disc reads and the state is not 2. D is not reported at all. So "blocks: E" can be missing or wrong. (named/system/Movie/Movie_NextPicture.cpp pos() and its third condition)
- [wedge71]: Log only: 200 calls in step 71 are taken for a fault, but the settings page stays in this step until the player answers. (named/title/Title/Title_Settings.cpp)
- [frame]: Log only: counts entries of MainLoop as rounds; its loop only ends with the game. (named/game/MainLoop/MainLoop.cpp)
- [modinit]: Not reached any more: takes +c of the head for the size of the image. It is the code alone, so the "gap" is the image's own data and good data would be overwritten with those of a running game. (head of input/overlay_381180.bin: +c 34040, +10 b780, constructors at 3c0980)
- [bankswap]: Behind PS2X_BANKSWAP: says that the wrong image runs when a battle or the title comes; bank_switch.cpp has put in the right one. (ps2xRuntime/src/runner/bank_switch.cpp)
- [bankswap]: Behind PS2X_BANKSWAP_REARM: writes the hooks of the title's functions over the field's at the same addresses (383400, 385380 and others are different functions in the two). Leave off. (docs/functions.txt 10383400, 10385380 against 00385380)
