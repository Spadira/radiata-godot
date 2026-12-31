"""unread.py --decomp FOLDER [--out FILE] [VERDICTS ..]
Which functions of the original has nobody read against this port yet? Takes docs/functions.txt of radiata-decomp (address | name | sure | what it does) and puts each one a player could notice into one of three:
  with a verdict   laid beside the port by hand, function by function: docs/read.txt (address | function | verdict | where), and READ below
  only named       its name or address stands in our programs, tools or docs, so something was taken from it; that says nothing of the rest of it
  in neither       nobody wrote it down; the rule may be there all the same
The verdict is asked for first. The last two are listed in docs/unread.md, what a player would notice first at the top (GROUPS); inside a group the longest functions first, for they hold the most rules.
VERDICTS: more files in the shape of read.txt, for instance those of other branches that are not joined yet. Then nothing is written unless --out names a file; only the counts are said. Needs nothing of the disc."""
import argparse, collections, glob, os, re

HERE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
WHERE = 'godot/**/*.gd', 'godot/**/*.gdshader*', 'tools/**/*.py', 'docs/*.md'      # places a function may be named in

# what a player notices, the first most: (heading, beginnings of names, each up to the first "_")
GROUPS = [
    ('What is said, chosen and shown while somebody talks', 'Message MessageCmd MessageMarks TextWindow Question TalkPortrait TalkPortraits NamePlate BlackBars Text GetNote GotThing GotSwap FriendNote'),
    ('Choosing and controlling', 'Pad Pads PadBrain Player Jack Kick PlayerBrain Combo TargetMark Target BattleCamera ViewCamera Vibration'),
    ('How a fight goes', 'Fight Fighter Fighters FightEnd Hit Ailment EffectOf Effect Effects Reward Reel Reels Brain Mind BattleScript Movement Way CounterTurns Harm Guard Throw Body Flight'),
    ('Links, volty attacks, calls', 'Link LinkMember LinkSquare LinkWide LinkWave LinkStep LinkRing LinkPage LinkSign Volty VoltyFilm Shout FighterMark Blind BlindEnd BlindMosaic Poison'),
    ('People, their day, doors and rooms', 'Person People Plan Actor Door Rooms Room Field Party Sleep Night Days Calendar Program Turner Mover Follow SightWatch Steps Food FlagGroups Quest Job'),
    ('Scenes and films', 'Cmd Cond Wait Script ScreenState Film Rail Rails Shake Sprite ZoomFade ZoomFadeDraw CrossFade Glow Dof'),
    ('Faces, hair, clothes', 'Face Eyes Head Hair HairCapsule Cloth Worn Morph Motion'),
    ('Light, water, smoke', 'Flare FlareElement Waves WaveGrid Warp Light Lights Shadow FloorShadow Sky Dawn Fog Particles Emitter Trail Trails Reflection ScreenFeedback WallPlane'),
    ('Sound', 'Sound Music Voice Voices Noise'),
    ('Bars and pages in a fight', 'PlayerBar PlayerPage PartyBar EnemyPage BattleMenu HitNumbers DamageTotalPage DamageTotalWindow ActionName Result ResultPage ResultPeople ResultRow ResultWindow ResultNotices ResultNotice '
     'AbilityNotice WeaponNotice LevelNotice DiscardList DiscardNote DiscardQuestion MoneyWindow'),
    ('Menus, maps, shops', 'Menu MenuFree MenuMap MenuFloorMap MenuWorldMap MenuItems MenuItemList MenuItemHeal MenuItemRaise MenuItemTarget MenuItemWhom MenuLinks MenuLinkCross MenuLinkHelp MenuLinkList MenuLinkShape MenuVolty MenuStatus '
     'MenuStatusCommands MenuStatusFigure MenuStatusMoves MenuStatusValues MenuStatusWorn MenuWornList MenuAbilityList MenuPartyStrip MenuPartyFirst PauseMenu Settings SettingSound SettingVoices SettingScreen SettingVibration '
     'FieldMap MapWindow TravelMap Shop ShopList ShopWindow ShopPutOn ShopHowMany FriendBook WeaponBook PartyAsk PartyCard PartyList PartyNote PartyPlaces Title SavePage SaveList'),
]
LIBRARY_ENDS = '0011c400'                                         # what lies before this address was not written for this game: compiler, C, system calls, library of the pads and the disc
# beginnings of names in no group: (what they are, why nobody needs to lay them beside the port one by one or who else judges them, pattern of the beginning)
OUTSIDE = [
    ('Packing and archives', 'the exporters in tools/ unpack the files; the game here reads the finished ones', r'SLZ|SLE|Unpack|Pack|PackFile|PackText|Fio.*'),
    ('Films', 'they are converted once and Godot plays them', r'Mpeg|Movie.*|Ipu|Cfa|Cd|StreamIpu'),
    ('Library of the compiler and of C', 'the machine\'s own arithmetic, texts and lists; Godot has all of it', r'Kernel|kernel|vfprintf|Printf|Snprintf|Libc|Exception|BadException|eh|Dtoa|Double|Dbc|Std.*|[a-z][A-Za-z0-9]*|Tty|Deci2|Sif.*|'
     r'Loadfile|Rpc|Serial|Init|Vec3|SinCos|RandomLibrary|Vu0|Mult.*|Heap|Memory|Time|Timer|Matrix|Quat|Stack|Bind|List|ListRef|Ref.*|RingList|Ring|Factory|Module|MenuModule|Request|RFU.*|Tlb|Alarm|.*Alarm|Interrupts.*|.*Syscall|KSeg0|'
     r'SetCurrentHeap|SetNewHandler|MemberPointer|A?(Cos|Sin|Tan|Exp)[A-Za-z0-9]*|Vec4|Vector|Entry|Chunks|Files|Archive|Bundle|Image[A-Za-z]*|VSync2?|Get(Cop0|MemorySize|Program)|MachineType|ResetEE|PSMode|IsSet3|StoreImageFromGS|Library|Locale|Exit|CpuConfig|Engine|Game|MainLoop'),
    ('Disc, loading and the sound driver', 'files lie on the hard disk and are read at once (stock.gd); Godot mixes the sound, whose rules are in the group Sound', r'Disc|DiscQueue|DiscVoice.*|HardDisk.*|ReleaseQueue|RebootList|Reboot|StartUp|Port|'
     r'Pad2|PadThread|VBlank.*|WaitForVBlank|PowerOff.*|Queue32|Video|SetWidescreen|Devices|Gs|Packet|Dma.*|GsMemory|VectorPrograms\d|Thread|ThreadShare|SoundThread|VoiceThread|MusicStream|SoundDriver|Stream|Nothing|FieldModule|Load.*'),
    ('Memory card', 'a saved game is a file; what the player sees of saving is in the group of the menus', r'Save|SaveSlots|SaveAsk|SaveText|SaveFinished|TitleSave.*|Card.*'),
    ('Particles, glow, wind and water', 'what they show was compared as pictures and packets of the drawing (_eyes.md, bridge.md), not function by function', r'Particle.*|Emitter.*|Push.*|Wind.*|WallBall|Warp.*|Wave.*|Bright.*|SoftGlow|Glow.*|Flare.*|Fire.*|'
     r'Ribbon|Ripple.*'),
    ('Drawing', 'Godot draws; meshes, colours, shadows and light were compared as packets (_eyes.md, bridge.md), not function by function', r'Scene|Screen.*|Renderer.*|Mesh.*|Model.*|Skin.*|ObjectFade|SpriteFlat|SpriteMove|Projector|Projection|Camera|'
     r'Texture.*|ClearAlpha|Draw|Layer|DepthProbe|Reflection.*|Soft.*|Shadow.*|Occluder|Light.*|Palette|Picture.*|SubPicture.*|EdgeInfo|DetailGroup|View|ScrollTexture|Fog.*|Tint|Figure|FigureSign|CommonPicture|Part|Patch|Segment|Object|Node|'
     r'TrackedNode|Lens.*|Hair.*|HandTrail|Swing|Frustum|DrawList|Occluders|Projectors|SceneNode|FloorShadow.*'),
    ('Curves', 'one class for each form a key can have; the values were compared on every track of the disc (_ground.md)', r'Curve.*'),
    ('Parts of windows and pages', 'the moving pictures of the menus are exported whole and played by flat.gd; what the pages do is in the groups of the pages', r'Widget.*|Window.*|Page.*|Part[A-Z].*|Animation.*|BoxPage|BoxList|BoxAsk|BoxFigure|MenuSett.*|'
     r'MapM.*|MapH.*|MapP.*|MapF.*|Menu.*|Setting.*|Highlight|TextBox|Text.*|Title.*|Friend.*|Status.*|Shop.*|Result.*|Job[A-Z].*|Reels.*|GotSwap.*|GetNote.*|Discard.*|HelpText|SureAsk|HowMany|Money.*|Command.*|Target.*|People.*|New.*|Skill.*|'
     r'Answer|Battle(Window|Note|Notes|Page|Menu.*|Sound)|Field(Window|Page|Clock)|FloorMap|ClipWindow|Fade|Fades|Won.*|Left.*|LastHit|ScrollBar|ItemPicture|ItemSheet|FadeNew|BattleIcon|EnemyPageMark|(Battle|Field)Window\d+|FieldMoney|Party.*|Number|.*Sound|.*Notice|.*Window|.*Note'),
]
# work of the machine, or parts every such object has: nobody can see whether they were read
DULL_NAME = re.compile(r'_(Destruct|Construct|Destroy|Delete|New|PacketSize|UpdateGroup|SetLayer|Clone|Matrix|Offset\w*|LeaveChain|Adapter\w*|Order\w*|Load\w*|Unload|Free\w*|Allocate\w*|Send\w*|Sent\w*|Is[A-Z]\w*|Has[A-Z]\w*|Count\w*'
                       r'|Find\w*|Get[A-Z]\w*|Bind|Attach|Detach|CopyFrom|Clear\w*|Reset|Drop\w*|Remove\w*|AnswerState)\d*$')
DULL_TEXT = re.compile(r'(?i)^(Returns? [\w()\' ]+\.? ?(\(hex\)|Method|$)|Empty|Nothing|Adapter)|destructor|constructor|deleting|packet|not used|never used|nobody calls|developer|debug|memory card')
# functions with such a name or text that decide something a player sees or hears all the same, found by reading the line of each: beginning_end,end,.. ; they are never sieved out
KEEP = {a + '_' + b for word in '''
AbilityNotice_IsDone Actor_LoadModelKind,Remove,GetTurn,HasRoomAt ActorEnd_Remove ActorValue_Order,IsWoman,IsFriend AiMoves_Clear Ailment_RemoveFigure,FindBone Attack_OrderFiles,EffectKind
AttackLinkAttack_NextStep AttackSet_CountOrNth,GetHit,GetHitOrDefault BackAwayOrder_CountAnew BackupOrder_CountAnew BagDiscard_LineCount,HasEndEntry BattleMenu_HasCommands BattleNotes_Order
BattlePersonText_Reset BattleScript_IsValid,Reset,IsAt,Counter,OrderDone,OrderOf,IsGuarding,GetRemembered,GetTarget,GetUp,IsPlaceFree,IsSameSide,IsSame BattleStatus_Order Bind_IsAtWork
Blind_RemoveFigure,IsAtWork BodyRule_IsPushedOut Box_HasRoom
BoxPage_ShowsZero,ShowsThing,AsksBeforeLeaving,EndsAfterChoice,AsksBeforeLeaving2,EndsAfterChoice2,AsksBeforeLeaving3,EndsAfterChoice3,ShowsZero2,AsksBeforeLeaving4,EndsAfterChoice4
BrightGlow_Send,Sent Camera_FindTargetPart,FindPart,Reset ClearAlpha_Send,Sent Command_EffectKind Commands_LoadTable Confuse_IsAtWork CrossFadePicture_Sent,Queue,BuildPacket,Setup Curse_IsAtWork
DamageTotal_Count Dof_SpreadDepth,DepthToOpacity,CopyDepth,MoveChannel,Blur,ShrinkPicture,DrawLayer,DrawLayers,Send,Sent Effect_IsOverWarning,IsOver EffectOf_Ailment_IsOver Effects_ClearFight
Face_FindShapes,Clear Fight_CountUp,IsHeld,LoadMotions,LoadEnemies,IsNotRunning FightActor_Load,Order FightEnd_CountUp
Fighter_HasWorn,DropOrderNotes,OrderNotes,HasEffectFrom,HasEffect,HasMotion,DropAction,IsFree,FindFreePlace,IsNextAttack,IsJustGuard,IsAlive,OrderDone,Order,FindAttack,LoadAttacks,HasRoomAt,IsFair
Fighters_Remove,RemoveOwn,FindActor,FindPerson,RemoveOwnFilter,FindActorFilter,FindPersonFilter FigureEffects_Load FlagGroup_Count Flare_Send,Sent FlareDisc_Draw FlarePolygon_Draw,PacketSize
FlareRays_Draw,PacketSize FlareRing_Draw Flight_Clear,Reset,IsMoving Floor_FindWall Follow_FindMatrix Freeze_IsAtWork FriendBook_IsLoading Game_OrderReset,Reset GiveCancelAsk_AnswerCount
Glow_IsRunning GotSwap_OrderFiles HairBodies_Remove HairPoint_Reset HairWalls_Remove Head_FindAngles HitNumbers_Order ItemAttack_EffectKind ItemAttacks_Load ItemSort_Run Items_Find,Count,RemoveEntry
Jack_LoadFigure,CountRun JobPage_IsLoading JobWindow_Count KamikazeLink_RemoveHelper KamikazeStep_GetReady Level_IsWaiting Light_GetCone Link_Remove LinkBox_IsInside LinkBrain_OrderChanged
LinkMember_RemoveSign,IsBlocked,IsNear LinkStep_FollowBits2,FollowBits3 LinkStepAttack_NextStep LinkStepStand_FollowBits LinkStepWalk_FollowBits MenuItemHeal_IsBusy MenuItemList_LineCount
MenuItemTabAll_WhichThings MenuItemTabOther_WhichThings MenuItemTabUsedUp_WhichThings MenuItemTabWorn_WhichThings MenuLinkShape_Load MenuPauseEntry_Removed MenuSetting_AnswerCount
MenuSettingCamera_AnswerCount MenuSettingScreen_AnswerCount MenuSettingSound_AnswerCount MenuSettingVibration_AnswerCount MenuSettingVoices_AnswerCount MenuStatusMoves_HasMove,Load
MenuStatusWorn_Load,HasThing Message_ClearState,GetName MessageMarks_Clear Missile_GetHit ModifierList_HasActive Motion_Order,NoteWish,IsFree,Reset MotionRules_FindRecord,FindRecordKind1
Movement_Clear,Reset,IsMoving Mover_ClearFollow,Clear Music_Clear NamePlate_Order Object_GetOpacity Orders_RemoveOne,Remove,Drop Pad_ClearState PadBrain_OrderChanged Paralyze_IsAtWork
Party_Clear,Remove PartyList_IsIn,HasChanged,IsLoading Pause_IsAllowed Percents_Take Person_CountItems,CountStoryItems,RemoveCompanions,DropPlan,LoadPlan Petrify_IsAtWork PlaceName_IsLeft,Order
PlayTime_Clear Player_DropPlaces Poison_IsAtWork Program_IsRunning Question_Order Rails_Find,ClearAll ResultNotice_IsDone ResultPage_RemoveWidgets,Load Reward_CountPractice,CountWeapon
Room_GetPlace,GetPoint,Load,IsPartInTrack,DropTrack,HasSpace Save_Clear SaveBusy_Leave,Build SavePage_LoadFile,LoadPictures,IsNewer,BackToSlots,IsLoading,OrderFiles SaveSlots_FillEntries
SceneCast_IsMissing,Remove Screen_MakeWipePacket ScreenCover_Send,Sent,BuildPacket ScreenFeedback_Send,Sent,BuildPacket Script_FindSlot,Reset,GetVar,OrderTexts ScriptBrain_OrderIsNew,OrderChanged,Load
Shapes_Find SharedTables_Find,Clear Shop_CountOwned,HasRoom Shout_IsOver,Find SoftGlow_Send,Sent Sound_FindFree,Reset SoundSet_FindPerson StatusPage_Load Talk_Find TalkPortrait_DropParts
TalkPortraits_Remove,Order Target_Matrix,IsAlive,IsHolding,GetTurn,GetPlace,HasRoomAt TargetMark_Load TargetOrder_CountAnew Throw_CountPictures,Clear Time_Reset Title_ShowLogo,End,WatchCards,LoadPage
Touch_Reset Trail_WritePoints,Reset Turner_FacePerson Vibration_SetList Voice_FindLips Warp_Send,Sent,Queue,EndPacket,BeginPacket WarpWave_SetGrid WaveGrid_FindCell,Clear Waves_FindCell
WeaponBook_FindKind Widget_FindFocus Window_Order WonDiscard_LineCount,HasEndEntry Worn_FindFigure,RemoveFigure
ZoomFadeDraw_SendPictures,ClearUploads,TintArea,BeginTint,LastShown,MakeShownPacket,NewScene,KeepScene,OldPicture,MakeStripPackets,MakeMaskPacket,Sent,Send,Setup
'''.split() for a, ends in [word.split('_', 1)] for b in ends.split(',')}

TELL = 'DIFFERENT', 'MISSING', 'OPEN'                               # verdicts of docs/read.txt that are told, the rest is only counted

# read by hand, without a name in our files: name -> what came of it
READ = {
    'Shout_PlayerInWay': 'the same: calls.gd leaves a call out while somebody stands where its text would be',
    'Reward_SortItems': 'no difference: the two marks it sorts by are always 0',
    'PlayerBar_ShowLowHp': 'the same: fight_show.gd, DANGER', 'PlayerBar_EndLowHp': 'the same', 'PartyBar_ShowDanger': 'the same',
    'MessageMarks_StepHands': 'the same: clouds.gd', 'MessageMarks_Choose': 'the same: clouds.gd', 'MessageMarks_Place': 'the same: clouds.gd', 'Message_ChoiceColour': 'the same: clouds.gd',
    'WaveGrid_Step': 'not built: water that is stirred; no node of its kind is on the disc (_water.md)', 'WaveGrid_WriteMesh': 'the same', 'WaveGrid_Push': 'the same', 'Waves_Step': 'not built: water whose light moves; no node of its kind either',
    'SettingSound_Store': 'left out: mono, stereo or headphones; Windows has that choice', 'Sound_SetSpeakers': 'left out with it',
}


def functions(folder):
    """[address, name, sure, what it does] of every function of the original."""
    for line in open(folder + '/docs/functions.txt', encoding='utf8'):
        p = line.rstrip('\n').split(' | ', 3)
        if len(p) == 4 and re.match('^[0-9a-f]{8}$', p[0]):
            yield p


def read_by_hand(more=()):
    """address -> (name, verdict, where or what) out of docs/read.txt and the files `more`; a line that begins with # is a remark. Of two verdicts the later file's counts, and it is said."""
    out = {}
    for path in [HERE + '/docs/read.txt', *more]:
        new = 0                                                       # functions this file adds
        for line in open(path, encoding='utf8'):
            p = [x.strip() for x in line.split(' | ', 3)]
            if line.startswith('#') or len(p) != 4 or not re.fullmatch('[0-9a-f]{8}', p[0]):
                if not line.startswith('#') and line.strip():
                    print('%s: not understood: %s' % (os.path.basename(path), line.strip()[:100]))
                continue
            if p[0] in out and out[p[0]][1] != p[2]:
                print('%s %s: %s, in %s %s' % (p[0], p[1], out[p[0]][1], os.path.basename(path), p[2]))
            new += p[0] not in out
            out[p[0]] = tuple(p[1:])
        if more:
            print('%5d functions from %s' % (new, path))
    return out


def lengths(folder):
    """address -> how many letters its code has, where it was brought back to C."""
    out = {}
    for path in glob.glob(folder + '/src/**/f_*.c*', recursive=True) + glob.glob(folder + '/equivalent/f_*.c*'):
        m = re.match('f_([0-9a-f]{8})', os.path.basename(path))
        if m:
            text = open(path, encoding='utf8', errors='replace').read()
            out[m[1]] = len(text) - max(text.rfind('\n/*'), 0)
    return out


def named():
    """All words with an underline and all addresses that stand in our files."""
    words, places = set(), set()
    for pattern in WHERE:
        for path in glob.glob(HERE + '/' + pattern, recursive=True):
            if os.path.basename(path) in ('unread.py', 'unread.md') or '/.godot/' in path.replace('\\', '/'):
                continue
            text = open(path, encoding='utf8', errors='replace').read()
            words.update(re.findall(r'\b[A-Za-z][A-Za-z0-9]*(?:_[A-Za-z0-9]+)+\b', text))
            for first, rest in re.findall(r'\b([A-Z][A-Za-z0-9]*)_[A-Za-z0-9]+((?:, _[A-Za-z0-9]+)+)', text):      # "Shout_Start, _Insert": the rest belongs to the same
                words.update(first + r for r in re.findall('_[A-Za-z0-9]+', rest))
            places.update(w.zfill(8) for w in re.findall(r'\b(?:f_)?([0-9a-f]{6,8})\b', text))
    return words, places


def main():
    """Writes the list, and says how much of each group is named."""
    ask = argparse.ArgumentParser(description=__doc__)
    ask.add_argument('--decomp', required=True)
    ask.add_argument('--out')
    ask.add_argument('verdicts', nargs='*')
    a = ask.parse_args()
    words, places = named()
    long = lengths(a.decomp)
    read = read_by_hand(a.verdicts)
    group_of = {p: i for i, (_, all) in enumerate(GROUPS) for p in all.split()}
    rest, only, count = collections.defaultdict(list), collections.defaultdict(list), collections.Counter()      # in neither, only named: group -> functions
    outside = collections.Counter()                               # beginnings of names no group takes in -> how many of them are in neither
    beside = 0                                                    # and how many of all those are only named
    dull = collections.Counter()                                  # sieved out for their name or text -> how many, in a group or not
    for at, name, _, what in functions(a.decomp):
        first = name.split('_')[0]
        g = group_of.get(re.sub(r'^Cmd\w\w$', 'Cmd', first))
        if name not in KEEP and (DULL_NAME.search(name) or DULL_TEXT.search(what)):
            if at not in read and name not in READ:
                dull[g is not None] += 1
            continue
        if g is None:
            known = at in read or name in READ
            beside += not known and (name in words or at in places)
            outside[first if at > LIBRARY_ENDS else 'library'] += not known and name not in words and at not in places
            continue
        count[g, 'all'] += 1
        one = long.get(at, 0), at, name, what
        if at in read or name in READ:
            count[g, 'read'] += 1
        elif name in words or at in places or re.match(r'^Cmd[0-9a-f]{2}_', name) or first == 'Cond':      # commands and conditions of scripts are named by their number: docs/coverage.md
            only[g].append(one)
        else:
            rest[g].append(one)
    def table(of):
        """The lines of a table of functions, the longest first."""
        return ['', '| address | function | what it does |', '| --- | --- | --- |'] + [
            '| %s | %s | %s |' % (at, name, re.sub(r'\s+', ' ', what[:180]).replace('|', '/') + ('..' if len(what) > 180 else '')) for _, at, name, what in sorted(of, key=lambda x: (-x[0], x[1]))]

    out = ['# Functions of the original nobody has read whole against the port', '',
           'Made by `tools/unread.py` out of the list of radiata-decomp, without the functions that only move data about. Three kinds: **with a verdict**, laid beside the port function by function; **only named**, its name or address stands in our '
           'programs, tools or docs, so something of it was used, but nobody says that all of it was read; **in neither**. The last two are listed, what a player would notice first at the top, in each group the longest functions first. '
           'That a function is listed does not say that its rule is missing.', '',
           'Commands and conditions of scripts count as named: [coverage.md](coverage.md) has them by their numbers. The verdicts stand in [read.txt](read.txt): '
           + ', '.join('%d %s' % (n, v) for v, n in collections.Counter(v for _, v, _ in read.values()).most_common()) + '.', '',
           'Left out for their name or their line in the list, as making, freeing, handing on or packets of the drawing: %d without a verdict, %d of them in the groups. They were gone through line by line, the shortest by their kind; '
           'those that may decide something are kept (`KEEP`).' % (sum(dull.values()), dull[True]), '',
           '## Read, and not the same or not settled', '', 'So when it was read. What has become of it stands in [differences.md](differences.md).', '', '| address | function | verdict | what |', '| --- | --- | --- | --- |']
    out += ['| %s | %s | %s | %s |' % (at, name, v, what) for at, (name, v, what) in sorted(read.items()) if v in TELL]
    out += ['', '## Looked up by hand besides', '']
    out += ['* `%s`: %s.' % x for x in READ.items() if x[1]]
    for g, (title, _) in enumerate(GROUPS):
        n = count[g, 'all'], count[g, 'read'], len(only[g]), len(rest[g])
        out += ['', '## %s' % title, '', 'Of %d functions %d have a verdict, %d are only named, %d are in neither.' % n]
        out += ['', 'Only named:'] + table(only[g]) if only[g] else []
        out += ['', 'In neither:'] + table(rest[g]) if rest[g] else []
        print('%4d functions: %4d with a verdict, %4d only named, %4d in neither  %s' % (*n, title))
    print('%4d functions: %4d with a verdict, %4d only named, %4d in neither  all groups' % (sum(count[g, 'all'] for g in range(len(GROUPS))), sum(count[g, 'read'] for g in range(len(GROUPS))), sum(map(len, only.values())), sum(map(len, rest.values()))))
    print('%4d functions without a verdict are left out as work of the machine: %d in the groups, %d outside' % (sum(dull.values()), dull[True], dull[False]))
    kinds = collections.Counter()
    for f, n in outside.items():
        kinds[next((k for k, (_, _, r) in enumerate(OUTSIDE) if re.fullmatch(r, f)), -1)] += n
    out += ['', '## In no group', '', 'Functions other parts rest on: %d are only named, %d in neither.' % (beside, sum(outside.values())), '', '| what | functions | why they are not read one by one |', '| --- | --- | --- |']
    out += ['| %s | %d | %s |' % (what, kinds[k], why) for k, (what, why, _) in enumerate(OUTSIDE)]
    left = [(f, n) for f, n in outside.most_common() if n and not any(re.fullmatch(r, f) for _, _, r in OUTSIDE)]
    out += ['', 'Neither read nor in one of these: %d%s.' % (kinds[-1], ': ' + ', '.join('%s %d' % (f or 'without a name', n) for f, n in left[:40]) if left else '')]
    if a.out or not a.verdicts:
        open(a.out or HERE + '/docs/unread.md', 'w', encoding='utf8', newline='\n').write('\n'.join(out) + '\n')


if __name__ == '__main__':
    main()
