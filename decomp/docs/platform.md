# The border to the machine: what a port has to replace

Every place where the game's own code reaches the console or Sony's library. For a port that keeps the game's C++ and gives it a new floor.
The lists were computed from the code of all images (jumps, constants, register addresses). "Likely" marks what the code does not prove. Numbers are hexadecimal unless a unit follows. Counts of places, calls, functions, pictures and lines of code are decimal; lines of the picture that timer 0 counts (110, 221, 106, 20c) are hex.
Read first: [porting-guide.md](porting-guide.md) (memory, global objects, exact arithmetic), [systems.md](systems.md) (address map), [recomp-engine.md](recomp-engine.md) (what went wrong in the running port).

## 1. Whose code is it

| Addresses | Owner |
|---|---|
| 100000-123940 | Sony's and the C library |
| 123940-142b00 | the game's base layer: disc, sound, pads, threads, heaps, screen, packets |
| 142b00-14e110 | data and vector unit programs (see [not-functions.md](not-functions.md)) |
| 14e110-14e398 | the game: small tables of constructors |
| 1a2380-1acfc0 | Sony's film decoder |
| from 1acfc0 | the game, except the vector programs in 3272b8-373300 |

**Sony's own names.** The game is built with version 3.0 of Sony's libraries (it says so itself: `PsIIlibkernl3000` and its like), its
compiler library is that of GCC 2.96. `tools/py/libnames.py` compares the game with library files somebody has: with version
2.4.2 it finds 283 functions word for word, nearly the whole kernel library, so their names in functions.txt are Sony's. Disc, film,
pad and picture libraries changed more between the versions; 29 functions of the film decoder were recognised by their shape,
their texts say so. The kernel calls 0, 3, 5, 8, 9, 3c, 3d, 3f, 49 and 50 to 5b (hex) are called RFU there, reserved for later.

No game code takes the address of a library function; it only calls them. So a call list is complete.
The base layer is the best border. The code above it calls about 180 of its functions, and calls the library directly only in few places: films, memory card (304fc0-305ff0), `sceGs*` in the depth reader, FlushCache, and the C library.

**Three heights:** (a) Replace functions of the base layer. (b) Keep the base layer and replace Sony's functions. (c) Emulate the hardware. The running recompilation uses mostly (b) and (c) with single functions of (a). Each part below names the cheapest height.

## 2. Start and memory

Program_Start 100008 clears 17e300-41b000, sets gp 1862f0, stack 1fe0000 + 20000, heap from 41b000, starts the kernel library (11c558) and calls StartUp 124630.

StartUp in order, with what it needs:

| Step | Call | It goes on when |
|---|---|---|
| free memory | Memory_Probe 125100: malloc of 2000000 minus the end of the program minus the stack, then free | nothing is waited for: the result of malloc is not looked at |
| timer | 10000010 = 83, 10000000 = 0 | |
| global objects | Statics_ConstructMain 141980 makes the global objects of the start program | |
| second processor | sceSifInitRpc, sceCdInit(0), sceCdMmode(2), sceSifRebootIop("cdrom0:\\IOPRP300.IMG;1"), sceSifSyncIop | the last two return not 0 (loops) |
| main thread | ChangeThreadPriority(self, 2d) | |
| disc | Disc_Start, Disc_LoadDirectory 137930, files 1 and 2 | busy byte (disc object +d983) is 0 (loop) |
| programs of the second processor | file 1, twelve blocks: sceSifAllocIopHeap, sceSifSetDma, sceSifDmaStat, sceSifLoadModuleBuffer | the last one returns >= 0; below 0 is repeated for ever |
| picture chip | sceGsResetPath, sceDmaReset(1), sceGsResetGraph(0,1,2,1); 16 pictures of 100 x 100 clear its memory | |
| pads, sound | part 9 = pads, part 8 = sound | Sony's Init calls return not 0; the sound program answers |
| DMA | D_CTRL 1000e000 = 503, set directly before the next step; Engine_Init 1cf6f0 (called by Game_Construct 2b5f10) sets the same value again later | |
| disc key | Sound_GetDiscKey 13da00, then a VU0 program from chain 142b00 | command e answers, vcallms ends |
| programs | file 2: Image_Unpack 124290, Program_StartMain 124220 | |
| game | method 0 of object 19ea50 -> Game_Main 2b6810 | never comes back in play |

**The smallest set.** Write a new StartUp that makes the global objects in the same order and leaves out: the restart of the second processor, file 1, the key exchange, the picture chip's reset. Write the key (four words: the answer of the sound program to its command e, run through the VU0 program at 142b00) to 19e9f0 (details in [recomp-engine.md](recomp-engine.md), cold start).
- Two blocks of file 1 are started only if disc object +d984 is set (hard disk). Leave it 0.
- The start number of the random numbers comes from timer 0. Disc_GetClock only decides how many numbers are thrown away at the start (minute, second and hour byte added): any value is right.

Load addresses of the images are in table 17e2b0, the modules in table 34fab0. Exchange of the images: part 16.

## 3. Heaps

| Level | Functions |
|---|---|
| system | sbrk 1128e0, EndOfHeap 1121c0. Only these touch the machine |
| C library | malloc 105fe8 (23 places in game code), free 106040 (7), memalign 105db8 (6), realloc 108048 (1: SLZ_TakeRoom) |
| game | operator new 124f10 / 124f50, delete 125030 / 124f90, Heap_Alloc 12c050, Heap_Free 12bdd0 |

Game_MakeHeap 2b67c0 takes 1900000 bytes in one malloc. Everything later comes out of it by the game's own heap, except what the base layer allocates with malloc. Game_Construct 2b5f10 cuts heaps of 31000, 180000 and 40000 out of it; a film has its own.
**Smallest set:** nothing but `sbrk`, or malloc/memalign/realloc/free. Keep the game's heap: it is plain C++ without machine calls.
- memalign is called with 40. Several places clear the low bits of the address themselves and count on it.
- Blocks are not cleared; the game reads old bytes in places (porting guide, part 8).
- Release_Drain 12b780 frees memory only after the picture chip is done with it. If your graphics keep pointers into game memory, keep this queue.

## 4. Threads

Wrapper: Thread_Create 12da80, Thread_Start 12d930, Thread_Sleep 12d900, Thread_Wake 12d870, Thread_WakeFromInterrupt 12d840, Thread_Destroy 12d9d0. Only these and the disc and library starts make threads. A smaller number is more important.

| Priority | Thread | Waits by | Woken by |
|---|---|---|---|
| 1 | Sony's top thread 112ee0 | semaphore | iWakeupThread and the like inside interrupts |
| 24 | Sony's disc callback thread 100430 | semaphore | disc interrupt |
| 24 | power switch 134cc0 | sleep | PowerOff_Pressed 134dd0 |
| 25 | disc reader Disc_Thread 135560 | DelayThread(411a), semaphores | order flag +5c; +38 from Disc_ReadDone 136660 |
| 25 | ClockThread 136400 | DelayThread(411a) | itself, one clock read per 30 rounds |
| 25 | HardDiskThread_Run 132da0 | sleep | only if +d984 |
| 26 | pads PadThread_Run 12d120 | sleep | VBlank_Work, each blank |
| 27 | ThreadShare_Run 12d670 | sleep | end of the blank, if sound driver +351; that is always 0, so it sleeps for ever |
| 28 | StoreImageFromGS 268bf0 (reads depth back) | sleep, semaphore +1c | DepthProbe 2694a0, 269470 |
| 2a | SoundThread 13d3c0 | semaphore +340 | Sound_Command 13d010 |
| 2b | VoiceThread_Run 13c2a0 (fills streams) | sleep | VoiceThread_Pump 13f090 |
| 2c | film reader 1ada30 | sleep | Movie_Update 1add40, Movie_FeedDecoder 1af1a0 |
| 2d | main thread | hardly ever: it spins | |

ThreadShare_Run would give its members (the voice thread) more or less time by changing their priority between 2c and 32, with an alarm. It never runs in this game: nothing sets +351 of the sound driver, so nobody wakes it and the voice thread keeps its priority.

**The main thread spins.** It is the least important thread, so on the console the others run while it asks. In a port with threads that take turns only by themselves, these places must give way:

| Place | Waits for |
|---|---|
| StartUp 124630, 137930, 2aa260 | disc busy byte |
| 12c740 WaitForVBlank, 126a80 Screen_WaitPicture | next blank |
| 2b5320 MainLoop, 1af330 | timer 0 lines (part 5) |
| 12ebc0, 1312c0, 13da00, 140920, 140ac0 | answer of a sound command (Queue32_Has 13cef0) |
| 315370 | letters read by the queue |
| 125850 DmaQueue_Wait, 12c5b0 Gs_WaitIdle, 1f46b0 Renderer_Wait, 1f48e0 | drawing sent |
| 26c820 VectorPrograms0_Wait | program load for VU0 |
| 1add40, 1af330, 1af9e0, 1afe10 | film reader and decoder |
| 1be590, 1beb50, 1bf500, 1ec910, 200f70 | scratchpad DMA |

The same holds for the disc thread (135560: watches the disc by polling and PollSema/iPollSema).

**Interrupt safety.** Before SignalSema the game asks InterruptsAreOff 112cb0 (242 places) and takes the `i` form if so. DIntr is called in 48 places, EIntr in 70: they protect small lists shared with the blank and DMA handlers. If your handlers run on the main thread between two steps and no other thread is left (or they only take turns at waits), both may be empty; with real threads they have to be one common lock that may be taken twice, because the voice thread also uses the disc queue, and main, voice and sound thread the ring of sound orders.
Semaphores are made in 17 places of game code and used as locks, except +10 and +20 to +38 of the disc object (+10 and +20 are never waited for), +340 of the sound thread and +1c of the depth reader, which are signals. CreateSema reads the highest count at +4 and the first at +8.

**Smallest set:** the wrapper, WaitSema/SignalSema/PollSema/iPollSema/CreateSema/DeleteSema, DelayThread 113258, SetTimerAlarm 11df30 and ReleaseTimerAlarm 11e150. With native disc, sound, pads and film no thread is needed at all, only the done calls.
Not needed: FlushCache (59 calls), iReferThreadStatus, reads of the Status register (24 functions), the clearing of debug registers in UpdateAll 139f60.

## 5. Vertical blank and clock

Only two interrupt handlers for the picture exist: AddIntcHandler(2) VBlank_Interrupt 12d150 (start, set in Pads_Start 12d290) and AddIntcHandler(3) VBlankEnd_Interrupt 1313b0 (end, set in Sound_DriverConstruct 1314f0).

| Handler | Does |
|---|---|
| VBlank_Work 12cbd0 | field from GS CSR bit 13 to pad object +2fa; frame counter +300; play time; Screen_VBlank; fade; DiscQueue_CountDown; +c and +10 for the main loop; wakes the pad thread |
| VBlankEnd 1313b0 | wakes the time sharer and listed threads; Sound_PumpInBlank 12ece0 fills the streams |

- Without the second handler the music stops.
- While the game stands still, World_Update 2c4be0 leaves out scripts, motions, camera, room, windows, texts, fades and sound, but goes on with the loading of figures, Film_Update, Files_Update and the count of letters. Loading must not stop with the pause.
- Game_Main waits until WaitForVBlank(pads, 0) gives a field that is not 0, and Screen_VBlank uses the field. It must change from blank to blank.
- Pad_TakeVBlanks 12c730 returns the blanks since the last question. The step of the whole game (37f330) is this number times the speed factor 37f9bc, in 1/60 second. Never return 0 for a picture that is played: Renderer_Frame 1f4dd0 makes 37f338 = 1/step from it at once. The places that divide by the step are in [port-traps.md](port-traps.md).
- Order inside Time_Step 2c4fc0: a new random number into the saved part (+410); step = blanks x speed; seconds = step / 60; then the question whether the game is paused. See [drawing.md](drawing.md), "A colour fade": Fades_Start draws once itself, so a fade begun before the fades of the same round is one step ahead: 60/60 s are over after 59 rounds. Not paused: one step of the change of program, then both calendar clocks. Paused: seconds = 0 and the standstill picture is drawn, the clocks stand; a change of program still goes on, except in a standstill for a disc fault or the hard disk notice (value 2 of IsPaused 2a8e90). Neither START nor a standstill from a hit or a script can stop it: while a change of program or room, a night or a film is under way Pause_IsAllowed 2a8cc0 says no, and then IsPaused leaves out both reasons (values 1 and 10 hex); the step 37f330 itself is NOT set to 0, so whoever moves by it has to ask IsPaused.
- The step has no upper limit. A round that took 10 blanks (a load, a slow picture) is followed by one round with step 10, and everything moves that far at once. After a long stop of the window a port should cut the number itself.
- The very first round is such a case: blanks are counted from Pads_Start 12d290 on, and nobody asks for them before the first Time_Step. So the first step holds the whole time Game_Construct took. Call Pad_TakeVBlanks once before the main loop and drop the answer.

Timer 0 counts picture lines. MainLoop sets it to 0 each round and, when 30 pictures per second are asked for, spins until 110 lines (221 with progressive scan) are over. Movie_NextPicture waits in the same way for 106 (20c). All other uses only measure.
Alarms are counted in lines too (Alarm_SetLines 1240e0) and have three users: ThreadShare_Run, Disc_Thread (watch over a read) and SoundThread_Connect.
Clock of the console: only Disc_GetClock 137e70, eight BCD bytes as sceCdReadClock gives them, for the saves and the random numbers.

**Smallest set:** call 12cbd0 and the body of 1313b0 once each per picture from your own timer; give timer 0 as 15,734 lines per second, or 31,469 in progressive mode (see the last part); Disc_GetClock.

## 6. Disc

What the files are and how the queue looks: [disc.md](disc.md).

| Height | Replace |
|---|---|
| highest | Disc_Read 139690, DiscQueue_Update/Find/IsEmpty/WasStopped, Disc_Cancel 139400, Disc_FileSize 137290, plus the rows below |
| middle | Disc_StartRead 137470, Disc_IsFree 137140, Disc_StopRead 1372b0, Disc_ChooseFile 137680 / 1373a0; the queue stays |
| low | sceCdRead 1018a8 (three places, all in Disc_Thread), sceCdSync, sceCdGetError, sceCdStatus, sceCdDiskReady, sceCdBreak, sceCdCallback, sceCdGetReadPos, sceCdReadClock, power-off calls |

Users of Disc_Read: Request_Start 304850 and Request_State 304500 (nearly everything), SoundSet_LoadAtStart 12ea80, SoundDriver_PlayFromDiscAt 130480, SoundDriver_PlayFromDisc 130710, MusicStream_Start 131000, DebugText_LoadLetters 315370, Install_Update 10381ce0.
Readers that go past the queue: StartUp (files 1, 2), Disc_LoadDirectory (file 0), Files_LoadIndex 2aa260 (file 5) and films (Disc_ReadStream 136e70). All but the film spin on +d983.

Rules:
- Disc_Read returns 0 when all places are taken. Callers repeat later; Request_Start then returns -1.
- Request_State finds a lost order by itself and orders again.
- When a read ends, +d983 becomes 0 and then method 1 of the object at +9c is called (Disc_SetDoneCall 137830). The queue goes on from there.
- A read may be done inside the order if +d983 is 0 and the done call comes on the next DiscQueue_Update or blank. A done call from inside Disc_StartRead would come before the queue has noted the order as running (138670 sets +2d after the call). So do not call back at once.
- Low height: sceCdGetError 0 = good, 1 = broken off if a stop was asked for (+68), else the read is repeated, -1 = ask again, other = repeat the read. sceCdStatus -1 or bit 0 = tray open, wait. Disc_ReadDone wants reason 1. If no answer comes for 708 (hex) pictures the disc library is started anew.
- **Order of kind 4** (music): the queue only hands over the drive. Music_DiscTurn 13ad30 lets the second processor read; DiscQueue_GiveBack 138380 ends it. With your own music player end it at once, otherwise nothing else is ever loaded.
- Disc_ErrorTime 1371e0 counts pictures without a successful read; from 180 (decimal) on Time_CheckDisc 2c5240 raises the disc fault flag (37f9c7). It also does so when disc object +cc (the state that sceCdStatus gave) is 0 or odd, or when less than a quarter of the queue is free. So a port without ClockThread must keep +cc even and not 0.

**Film ring:** Disc_ReadStream(ring, size multiple of 10000). Its only user Movie_Start 1ae000 gives 90000. Disc_StreamFilled 136d90 and Disc_StreamUsed 136ce0 are the two ends; the reader stays 4000 behind. The hook at disc object +64 unscrambles each piece.

**Leave out:** 132860-134f60 (hard disk, install, `sceOpen`..`sceDevctl`), power switch, ClockThread. HardDisk_* are called from the title (10381890, 10381ce0) and Time_DrawStandstill; with +d984 = 0 they rest, on every way through the title.

## 7. Unpacking

| Function | Returns |
|---|---|
| SLZ_Unpack 12b480 (43 places above the base layer) | 0 = no pack or no such block, else not 0 |
| SLZ_UnpackBegin 132650, SLZ_UnpackSome 132560 (figures only: PersonModel_Unpack 2ac110, 10000 bytes a time) | Some: 1 = finished |
| SLZ_TakeRoom 12b610, SLZ_Block 12b730 | place for the result; the n-th block |

Plain C++; only the inner loops are assembly. Replacing 12b480 with a native function that returns 1 works (the recompilation does it).

## 8. Sound: the two processors

What music, sets and echo are: [sound.md](sound.md). What the second processor does with all this, with every command, the state block and the formulas for volume and pitch: [sound-processor.md](sound-processor.md). Here only the talk between the processors. The sound program is number 1234 on the second processor, loaded from file 1.

**Commands** go through Sound_Command 13d010 -> ring of 32 -> SoundThread_SendCommand 13d1c0 -> sceSifCallRpc: number, 40 bytes out, 40 bytes back, one at a time. SoundThread_Answer 13d270 copies the answer and calls the asker's function. Sound_Command returns a ticket (0 = ring full).

| Number | Meaning | Answer the game uses |
|---|---|---|
| 1 | start (18000, 3000, 1000, 3, 1) | waited for |
| 2 | exchange of addresses 140920 | word 0 = place for sound sets; waited for |
| 7 | make a slot, 13 times (decimal): four in SoundPort_Start (slots 1c to 1f), then nine in SoundSet_MakeSlots 12ebc0 | waited for |
| e | disc key | word 0 not 0, then four fixed words. Sent once; the game waits for this one answer. With word 0 = 0 it goes on with the four words not set, so the directory key is wrong |
| b, c | begin and end a set | slot number; 0 = not yet, or failed for ever (never below 0) |
| 9 | state of a disc stream (music), each update | the state block, see below |
| a | state of a plain stream (film) | one word, by message 2: where the next 2000 (hex) bytes go, 0 = nowhere yet |
| 10 | play: sound, voice, music, film stream | number of the voice |
| 12, 13, 14 | end, ask one, ask up to fifteen | alive or not |
| 3, 6, 15, 16, 17 | volumes, output kind, places in the room | none |
| 18, 19 | keep a place in the music; how long it has sounded | 19: vertical blanks since the music began to sound |
| 1b, 1c | set the echo, is the change still running | 1 = still running, 0 = done |

**Data** goes by sceSifSendCmd with 10 bytes and a DMA block; 0 = no room, sent again later.

| Message to the sound program | Bytes | Message back (port 1a1ec0) | Effect |
|---|---|---|---|
| 0 music block, decoded | 40 + 1000 | 4 | send the next one |
| 1 piece of a set | 1000 | 1 | send the next one |
| 2 film sound, plain | 2000 | 2 | state of the plain stream is there |
| 3 stream data, packed | varies | 0 | state block is there (two blocks in turn) |

State block, words read by the game: 4 seconds loaded (-1 = no read wanted); 8 and c where in the second processor's memory the next packed data go, and how many bytes fit there; 10 not 0 while the disc is read (a countdown from 1800), 0 = the disc is no longer needed; 14 = 1 all frames are unpacked, though the piece still sounds for a moment (the game then ends it with command 12); 18, 1c next target; 20 = 0 finished; 24 = 0 wants data. 28 = flag of the decoder (sum and difference), -1 = off; 2c = how often the loop was passed; 30 = 1 disc error 31 (hex), the read is tried again.

**Music needs all sides:** the second processor reads the disc, the main one decodes the block on VU1 (Music_StartVu 13ac50, programs 146b00 and 1490e0) and sends back finished sound. While it does, Renderer_BuildPackets 1f48e0 waits for VU1.

| Way | What |
|---|---|
| original driver | run the original programs on an emulated second processor. The recompilation does this for the driver. Everything above must then be exact |
| own sound | replace the base layer's functions that act on 37f208, below; no thread, no SIF, no VU1 music program |

Functions above which nothing knows about the second processor:
Sound_PlayAt 130950, Sound_PlayFlat 130ba0, SoundDriver_PlayFromDiscAt 130480, SoundDriver_PlayFromDisc 130710, Sound_End 130240, Sound_EndAll 1300c0, Sound_IsAlive 130430, Sound_MouthAt 12e270, Sound_Mute/Unmute 12dd50/12dc90, Sound_SetListener 12e9a0, Sound_SetSpeaker 12e9c0, Sound_ResetSpeakers 12de10, Sound_SetOutput 12de40, Sound_ChangeId 12dc50, Sound_ForgetObject 12ed60, Sound_RefreshSources 12dbd0, Sound_SetMasterVolume 13d770, Echo_Order 12de70, SoundSet_Send 12eb50, Sound_DriverUpdate 12f240; music: MusicStream_Start 131000, StartLoaded 130e90, Stop 12f140, Resume 12df80, Remember 12e110, IsPlaying 130dd0, SetVolume 12dee0; film: 13b1c0, 13b380, 13b5b0, 13b6d0, 13c510, 12f110, 13f140, 12e170.
Sound_Update 2dd580 and Sound_Play 2de350 above them stay. Code above the base layer uses fields of 37f208 directly, so keep the object: +0 port, +c renderer (Engine_Init), +38 and +3bc (is music on, blanks sounded), +110 order that runs, +344 volume of the music sent last, +350 and +370 (music locked, off), +139c to +13a8 angles of the loudspeakers.

Timing:
- A state answer (9) that comes at once overwrites a block that still waits: the voice then never ends. One that comes only with the next blank starves the music. See the lost music blocks in [recomp-engine.md](recomp-engine.md).
- Sound_IsAlive must stay true until the voice ends. The mouth follows it (Face_StepMouth 2af6b0); talk and script wait for it (likely).
- MusicStream_Start is not over when it returns; IsPlaying decides.

## 9. Pads and vibration

| Call | Expected |
|---|---|
| sceDbcInit, scePad2Init(0) | not 0, else asked for ever |
| scePad2CreateSocket(block, buffer), two times | number of the pad |
| scePad2GetState | 1 = there |
| scePad2GetButtonProfile | >= 3 bytes; low four bits of byte 2 all set = sticks; high bits and byte 3 = pressure |
| scePad2Read | length: 2 buttons, 6 sticks, 12 (18 decimal) pressure; below 0 = nothing. Buttons are low when pressed |
| sceVibGetProfile, sceVibSetActParam | above 0; 1 = done |

All in Pads_Read 12ccf0, Pad_SendMotors 12c860 and Pads_Start 12d290. The first two reads after plugging in are thrown away.

**Smallest set:** Pad_Buttons 12c7d0, Pad_ReadSticks 12ca90, 12c7e0 (title; returns the state of pad n, 1 = there), Pad_SetMotors 12ca10, Pad_AllowVibration 12c830. Pad_ReadSticks itself must give values from the centre, with the dead zone (+2a6, 20 hex) taken off and cut at +29e: 5a (hex, 90 decimal) on each axis in the game, 50 (hex) until Game_Reset has run. Pad_Read 2bde20 above does the rest (repeat, sticks as arrows).
A film asks Pad_Buttons from inside the decoder (1af1a0: START, value 8, would break it off, but Film_Start switches that off for every film). Repeat of held buttons: first when the time held has reached 12, asked before the step is added: with step 1 in the 13th round after the press. Then every 4th round, not every 3rd: the wait is set to + 3, falls by the step in the rounds between, and the repeat comes one round after it is 0 or less (with step 2 after 3 and 2 rounds in turn). The wait left over from the last holding is not cleared. 12 and 3 are set by Pad_ClearState 2be350 for both pads. The delay begins anew as soon as any other button goes down or up.

## 10. Memory card

What is in the file: [save-data.md](save-data.md). All library calls are in 304fc0-305ff0. Card_Update 305790 does one small step per picture. It changes to the other slot only while this one has nothing to do or is being watched; an order is carried to its end first. The title has its own copy of the save code (1038e990, 1038edc0, 1038f280), but uses the same Card_ functions.

| Function (first arguments: card object, slot) | Does | Result by Card_State 305d00 |
|---|---|---|
| Card_Open 305e00, Close 305da0 | begin and end watching a slot | |
| Card_Ready 305ff0 | the slot's record if it is open, a PS2 card is there and no order runs, else 0 | |
| Card_List 305a50(pattern, mode, number, buffer) | names in the folder | count; 0 or less ends |
| Card_Exists 3059d0(name) | the same with one entry | 1 = there |
| Card_Read 305be0(folder, file, target, bytes, from) | | below 0 = error |
| Card_WriteFiles 305b70(list) | folder with three files | 0 = written |
| Card_Delete 305b00(name), Card_Format 305ca0 | | |

Every order returns 0 = taken, -1 = the slot takes no order: not open, no PS2 card in it, or another order already runs. An order that is taken but has not begun (+47 not 0) is not looked at: a second one replaces it without a word, so ask Card_State first. Card_Open: -2 = already open.
Card_State returns 1 when the order is over (slot +46 back at 10..17, nothing waiting at +47; also when +46 is 0, a closed slot) and gives +54; 0 = still running; -1 = no such slot.
- Fields per slot (100 bytes each): +48 card type, 2 = PS2 card; +4c free room in blocks of 1024 bytes (a save takes dd); +50 formatted. The save page reads +48, +4c and +50 directly (3ad310, 3ad810).
- Save_List 3b4790 asks Card_List first with place for -1 entries: only the count is wanted. Then again with the right place.
- Reading a head: -9 to -1 = this save is damaged, below -9 = the card failed and the list ends. Save_Read 3b3ea0 treats 0 and -4 as damaged.
- Low height: sceMcSync(1) returns 0 while it works. sceMcGetInfo result 0 = same card, below 0 = changed or new; then the free room and the format are asked again. Chdir -4 = no folder, then Mkdir.
- An order may be done at once if Card_State tells it only at the next question.

**Smallest set:** the functions above plus Card_Setup 305f20, Card_Shutdown and Card_Update. Not used: Flush, Rename, SetFileInfo, GetEntSpace, Unformat.

## 11. Films

One way in: script command 7c (2d89a0) -> Film_Start 2bd780, file = n + 7, ten files in table 34f940. Film_Update 2bdac0 sees the end when player +15e794 is 0; it breaks off when no picture came for 900 (decimal) sixtieths of a second = 15 seconds. START, cross and circle end only film 6 (+20 of its row is 1). Film_Stop ends early.

| Height | Replace |
|---|---|
| highest | Film_Start, Film_Update, Film_Stop. Then parts of 6, 8, 12 and the scratchpad rings fall away. Keep the freed state: +4c and +50 = 0, +5c = 7fffffff, and bit 5 of 37f9c6 back to what it was before the film (kept at +68) |
| middle | the decoder: Mpeg_GetPicture 1a8578(decoder, target, 460 macroblocks), Mpeg_IsEnd 1a8698, Mpeg_NothingKept 1a86a8. The recompilation does this for 1a8578 |
| low | picture unit and channels 3, 4, 8, 9 |

- The target of 1a8578 is a picture of 32-bit points in columns of 16, column after column, through the uncached address (20000000). It returns 0 when good, below 0 when stopped.
- While it decodes, the decoder calls back (Mpeg_Register 1a86f0): case 1 needs data (1af1a0), 2 stop DMA (1af170), 3 start again (1af150), 4 nothing to do, answers 1 (1af190), 5 time (1af110). Case 1 waits for a lock, so another thread may run there; do not call it from a place that cannot wait.
- Outside the library the picture unit is touched only by 1b0ac0, 1b11c0, 1b14a0, 1b1d20, 1b1f40 and 1b04b0: 10002000, 10002010, 10002020, channels 1000b000 and 1000b400, DMA switch 1000f520 / 1000f590.
- The sound begins late (Movie_FeedSound 1acfc0). Films 1-5 (plain sound): after the first change of picture and with more than 14000 (hex) bytes collected. While it waits it cuts the time each picture is held (+80b8 of the pictures, 2 = 30 a second) by 8, once, not below 0: for these films it is 0 from then on, a picture changes in the first round in which the next is ready. What keeps the pace then is only the decoder: at most one picture is decoded a round, and each decoding is held for at least 262 lines (524 with the progressive picture) = 1/60 s. A port with a fast decoder and more rounds a second must keep 30 pictures a second itself. The other films: after the first decoded picture, with 4800 (hex) bytes, and when the music has stopped. Nothing compares the picture with the sound; a port should lead the picture by the clock of the sound. Film pictures go to the screen by Movie_SendPicture 1ae7f0.
- The film needs an empty disc queue and takes the drive (queue +2c = 1).
- Clock of the pictures (MoviePictures_BuildList 1b2240): the time left goes down by the step in 1/60 s. At 0 or below, and only if the other picture is ready, it changes; the time left is then *set* to +80b8 (2), or to one less when it was below 0. So a late picture is made up by one sixtieth at most. The first 8 rounds with a picture ready show nothing, but this clock runs already.
- Size: 640 x 448 is drawn 576 wide (x 0.9) and 448 high around the place given; the drawing is 416 high, so with the middle in the middle 16 lines are cut above and 16 below (decimal). With the setting "wide screen" the width is multiplied by 0.89091 and the height by 1.1462, 8 lines further down, and each of the 40 upright strips gets 16 x (number - 1) points ADDED to its width (16 x 0.9 x 0.89091 = 12.83 points; so the outermost is 12.83 + 5.76 = 18.59 wide, not 12.83 x 1.36), the whole stays centred (about 582 points wide). Numbers from the side to the middle: 1.36, 1.315, 1.27, 1.23, 1.2, 1.17, 1.14, 1.12, 1.1, 1.08, 1.06, 1.04, 1.03, 1.02, 1.01, 1.01, then 1; the right half mirrored.

## 12. Graphics registers and DMA

The game draws with packets. The cut is either below them (read the packets) or far above (scene, windows, own renderer). The registers themselves are few.

**Picture chip, direct:** output and display registers 12000000-120000a0 in 126e80, 126ea0, 1271a0; CSR 12001000 and BUSDIR 12001040 in 12cbd0 and 268bf0. All else is sceGs*: Screen_Present 1271a0, Screen_WaitPicture 126a80, 126ea0, StartUp, Video_SetProgressive 124150, palette and picture loads 26b340 / 26b450. sceGsSyncPath(1) must return 0 when idle; bits 4 VIF1, 8 VU1, 10 GIF. Gs_WaitIdle 12c5b0 asks it.

**Channels:**

| Channel | Who starts it | "Done" goes to |
|---|---|---|
| 2 (GIF) | only DmaQueue_StartNext 125b00, fed by DmaQueue_Add 125df0 | interrupt 125ab0 |
| 0 (VIF0) | JobQueue 37f230: 26c860; direct: StartUp, Skin_BoneMatricesFast 2091c0 | interrupt 140fc0 |
| 1 (VIF1) | JobQueue 37f238, filled from 22 places (JobQueue_Add 141160) | interrupt 140fc0 |
| 8, 9 (scratchpad) | JobQueues 37f220, 37f228 and direct, part 14 | interrupt or 1000e010 bits |

A job has method 0 = start and method 1 = done. Nineteen functions write VIF1's CHCR 10009000, always as: 1000e010 = 2, address and count, then 101 (one block), 105 (chain) or 145 (chain with tags). They are the start methods of: mesh 20b1d0, particles 2019e0, shadow and clip windows 22cd60, sub-pictures 1f05f0 / 1f0810, screen effects 1c2fe0, 1c4100, 1cd6a0, 1dbb50, 1e0170, 1e26e0, 1e3d90, 207380, cover 3133b0, view 1b5740, film 1ae7f0, VU1 programs 26c9e0, music 13ac50, depth reader 268bf0. Fog 1b4a00 uses sceDmaSend.

**Smallest set at packet height:** DmaQueue_StartNext and JobQueue's start: hand the packet to your interpreter, then call the done method. DmaQueue also carries work that is no GIF packet: kind 1 loads a picture (sceGsExecLoadImage), 2 to 4 send, **5 fetches the music samples from VU1 (Music_FetchSamples 13a870) and starts the next entry, 6 begins the reading of depth (DepthProbe_StartQueued 269560)**. A replacement must do 5 and 6, too.
- The done calls must come. Object_Sent 1f0170 clears +40c8 and +40c9 of the renderer, on which Renderer_Wait 1f46b0 spins, and lets the GIF queue go on (DmaQueue_Allow 125d20).
- They may come at once in most cases. Also inside `JobQueue_Add` 141160: it notes the job first and only then starts it. What it costs is depth, each start calls the next one, up to 1023 deep; the safe way is to run all jobs in order and call done after each.
- GIF packets and VIF1 packets exclude each other by DmaQueue_Allow (off in 1f4740 and 269560, on in 1f0170 and 268bf0). Keep that order.

**Order of one round** (MainLoop 2b5320): timer = 0, Screen_Present, packets, Renderer_Frame, Module_Update, UpdateAll, Packet_Send, wait for half time, Release_Drain, Pad_Read, Game_Reset (only while bits 5-7 of 37f9c4 are not 0; the lists of the renderer are emptied after it), picture number 37f9b8 + 1, Screen_WaitPicture. Drawing and thinking overlap: what is shown was built one round earlier (likely).

**Reading back:** StoreImageFromGS 268bf0 turns the bus (12001040 = 1, 10003c00 = 800000) and reads depth from VIF1. Users are the focus meter 1b3270, the flare test 1d93f0 and the pictures for fades 303c50 (DepthProbe_Set 269620). A port can answer from its own depth picture. What happens when the answer never comes was not checked (likely only focus and flares stand still, but a fade waits).

**Addresses with 20000000 or 30000000** are the same memory without cache: 51 functions of the game make such an address and read or write through it, five or so more only hand it on, and Sony's libraries do it too. Mask them. But not in the marks of DMA chains: there 2 and 3 in the highest digit are the kind of the mark (next, ref). Packet_PhysicalStart 141710 makes the one for DMA.

## 13. Vector unit programs

Formats, programs and their inputs: [vu.md](vu.md).
VU0: two sets, table 329278 -> 327300 (always) and 328180 (only for Mesh_RunModifiers 1ec910), loaded by VectorPrograms0_Load 26c8f0 / Need 26c920. The main processor starts them with `vcallms` in 107 places of 61 functions (decimal; seven of the functions belong to battle, one is StartUp) and reads the result from the registers (some with cfc2: 1f38b0, 1f3da0).
- They are small matrix, light and clip helpers. In C++ each becomes one function with registers in and out. StartUp's own VU0 program is only the disc key.
- The R register gets a start number in 26c970.

VU1: fixed chain 364200, table 329280 with further programs, asked for by VectorPrograms1_Need 26ca70 from particles 200750, meshes 20bb90 and shadow bodies 22d770. The microcode does the last part of drawing; an own renderer replaces it, a packet interpreter must run it. Music also uses VU1 (part 8).

## 14. Scratchpad (70000000, 16 KB)

| User | Use |
|---|---|
| UpdateAll 139f60 | stack at 70003ff0 while it calls objects that ask for it (byte +f, bit value 4) |
| World_Update 2c4be0 | stack at 70003ff0, every round, field and fight alike |
| Renderer_BuildPackets 1f48e0 | table of picture memory (2910 bytes), copied in and out by 26bf50 / 26bed0; 37f290 points there meanwhile |
| Renderer_Construct 1f5310 | the 13 lists of what is drawn, one behind the other from 70000000 on, 4 bytes an entry |
| ribbons 1be590, 1beb50 | pieces of the band at 70000000 and 70000c00 in turn, the list of their pictures at 70001800 |
| Mesh_RunModifiers 1ec910 | three areas of 14d0 bytes in turn, from 70000180, by channels 8 and 9 |
| Skin_BoneMatricesFast 2091c0, Particles_Update 200f70 | short work area |
| film decoder | macroblocks |

It is faster memory and nothing more. In a port give it 4000 bytes at a fixed place, or turn the stack change off. Channels 8 and 9 (1000d000, 1000d400) are plain copies and may be done at once; set the bits 100 / 200 of 1000e010 or drop the loops.

## 15. Leave out entirely

- Start and patches of the kernel library (code copied into the kernel): 11ba20-11ca38 and 145130, called from 11c558.
- FlushCache, scePrintf (125b00, 268bf0), printf (17 places), debug registers in 139f60, power switch 134cc0 / 134dd0.
- Hard disk and install 132860-134f60, in the title 10381890 / 10381ce0.
- Restart of the second processor and its programs, if the sound is your own.
- The chip call of progressive scan in 124150. Keep the byte at 11484 of the program object: the game asks it. For the mode advised in the last part it must be 1.

## 16. Exchange of the programs

The only code that is loaded: Image_Unpack 124290, Image_UnpackAndFree 124330 (StartUp) and Module_Update 2b4d40. Each does SLZ_Unpack, FlushCache, Image_Activate 1418e0(base, size). Image_Activate clears the image's own zero area (size at +14) and runs its constructors (+18, +1c); Statics_Destroy undoes them.
In a port that links everything into one program:
- Replace the unpacking by nothing, but **still set the image's data back to its start values and clear its zero area** at each load. Modules are loaded again and again (title, field, fight, menu) and count on fresh data.
- Run the constructors each time, and the destructors when the module ends. Module_Update waits until the old module of the same place is gone (state 3).
- In state 3 every other module with the same memory place is ended, also one that is only ordered or read and held there. It goes on in the first round in which `Module_EndAt` answers -1 (free or stopped) for every one of them. One that this very call has dropped or stopped answers 0, so it costs one round more; a running one answers 0, then -2 until its object is taken down. Held by bit 0 in state 3, a module ends nobody: so the fight can be read ahead while the field runs.
- An ended module is not thrown away. It stays in memory in state 8 (stopped, object deleted). Module_Start then puts it to state 5: nothing is read or unpacked, and its data keep the values of last time. The menu comes back like this every time it is opened in the same field. Fresh data come only after another module has taken the memory, or after Game_Reset, which empties all eight places. Do the resetting in state 4, not in Module_Start.
- Images overlap (381180 and 3f5800 areas): the same address means other things in other images. [systems.md](systems.md) lists them.
- The code need not be there at once: Module_Update asks every round. The fight's start routine is described in [recomp-engine.md](recomp-engine.md).

## Not known

- The exact set of error numbers of the memory card. Proven are 0, 1, -4 and the border at -9.
- (Without a hard disk every way through the title rests: see part 6.)

## Picture without shaking: the progressive mode

The game has two video modes and always starts in the first:

| | interlaced (usual) | progressive |
|---|---|---|
| flag 19e9c4 (+11484 of the program object) | 0 | 1 |
| sceGsResetGraph | 0, 1, 2, 1 | 0, 0, 50, 1 |
| the finished picture, 576 x 416, is copied | into two buffers of 224 lines, the second taken almost a line lower, shown in turn | once, into 448 lines |
| lines in 1/60 second | 262.5 | 525 |

On a monitor the first one hops up and down by up to 0.8 of a line; the second one stands still. A port should always use the second.

* **From the start:** StartUp (124630) reads the flag once, just before it sets the video mode. Set it there and everything follows, logos and films too. The title clears it only when cross and triangle are held.
* **While the game runs:** GameValue_ScanMode (276d20) with (.., 0, 1), as script command 14 does it. It makes the screen again and waits for the graphics hardware. The end of a round of the main loop (2b5320) is a safe place.
* **The trap:** timer 0 counts lines, and in this mode the game waits for twice as many: Movie_NextPicture (1af330) 20c instead of 106, the main loop 221 instead of 110. When the timer keeps its old speed, films run at two thirds of theirs. It has to count 31,469 lines a second instead of 15,734.
* Screen_WaitPicture (126a80), Screen_Present (1271a0) and Screen_VBlank (126ea0) leave out all work with fields.

Tried in the recompilation (`player_progressive.cpp`): logos, title, opening film, rooms, a shop, fights.
