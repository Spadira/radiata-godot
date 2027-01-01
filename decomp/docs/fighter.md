# The two objects of a fighter

Every fighter has two objects that do the work in a fight. The source calls their methods by number, so this page says which number is what.

| in the source | object | class table | what it is for |
|---|---|---|---|
| `fighter->m70->vNN(...)` | body | `15f680` | HP, gauge, ailment, values, attacks, orders, target |
| `fighter->m58->vNN(...)` | mind | `15e960` | what it is doing: attack, combo, guard, spell, item, walking, flinching, flying |

- In the source `vNN` counts from the entry at +8 of the class table: method NN is at table + 8 + 4 * NN.
- The numbers are those of ordinary fighters. Other classes in the same places (a fighter without values, for example) have the same numbers with functions of their own.
- Addresses are those of the battle code as it lies in the files (`203xxxxx`); the game calls them as `003xxxxx`.
- Methods without a name do nothing, only store or return one field, or are not understood yet. "(likely)" = read from the code, not proven.
- The formula behind the values is in [damage.md](damage.md).
- What a hit makes him do: [damage.md](damage.md), "What else a hit does". The flight after it: [walking.md](walking.md), "Falling and being thrown". The fields of both objects: [fields.md](fields.md), section 8.

**Ailments** (`body v19`, `v21`): 1 paralyze, 2 confuse, 3 freeze, 4 blaze, 5 petrify, 6 poison, 7 bind, 8 blind, 9 curse, 10 defeated.

| still possible with | none | paralyze | confuse | freeze | blaze | petrify | poison | bind | blind | curse |
|---|---|---|---|---|---|---|---|---|---|---|
| attacks and spells (`3f2380`) | yes | yes | yes | - | yes | - | yes | - | yes | - |
| guarding (`3f2390`) | yes | yes | yes | - | - | - | yes | - | yes | yes |
| remarks (`3f23a0`) | yes | yes | - | - | yes | - | yes | yes | yes | yes |

## Body (`m70`)

| method | address | name | what it does |
|---|---|---|---|
| v00 | 203b0a70 | Body_Destruct | (body, flag) Method 0 of the body: frees the orders (+88), gives values (+8c, after Stats_RestorePerson), gauge (+90) and set of attacks (+9c) back, ends the ailment without a show (+98) and frees the attack notes (+64). |
| v01 | 203b04a0 | Fighter_BodySetUp | (body) Second step of making a fighter: finds the person's record, makes the values block (+8c) from it and what is worn, and the list of orders (+88; not for side f). In a fight without consequences (bit 2 of +13) a person's HP, gauge and ailment are put aside and he begins with full HP, gauge 50 and no ailment. 0 = done, -1 = no record or no memory. |
| v02 | 203b0320 | Fighter_ShareGauge | (body) Third step: whose gauge it fills and spends (+90). On Jack's side that of the fighter the player leads, elsewhere that of the leader of its group; its own if there is none. |
| v03 | 203b00b0 | Fighter_BodyStart | (body) Fourth step: the ailment it begins with. Jack's side keeps the one in the record, others none; one set for the fighter (+11, low half) replaces it if it can take hold; in a surprise attack Jack's side gets confused if possible. +13 bit 3 = HP full. From then on the body is updated. |
| v04 | 203affb0 | Fighter_BodyUpdate | (body) Each picture: the ailment and the orders go on. One saved from defeat by luck (+c9) gets its sign and the number 1 rises from it as HP gained. Nothing before the body is ready (+84 below 4). |
| v05 | 203afee0 | Fighter_BodyForget | (body, fighter, -, -) One leaves the fight: every pointer to it in the target, the orders and the notes of the last hit given and taken (+1c, +20, +34, +38) is cleared. |
| v06 | 203afea0 | Fighter_PauseAilment | (body) Method 6 of the body: calls method 13 of the ailment (+98), Ailment_Pause, when there is one: its figure goes away for a scene. |
| v07 | 2038adf0 | Figure_PutIn | Empty here. Method 7 of Figure (table 15e480, shared by 10 classes): The part takes over its place in the fighter, also when a kept one comes back; method 1 only runs for a new one. Called by Fighter_SetPart. Empty = nothing to do. |
| v08 | 203ad960 | Body_TakenOut | Returns 0. Method 8 of Body (table 15e480): Another part takes this one's place: tidy up. 1 = it can be freed, 0 = the fighter keeps it for later (script brain, bodies). Asked by Fighter_SetPart; the base says 1. |
| v09 | 2038ae10 | Touch_SetNumber | (touch, number) Sets +14 to the argument. Method 9 of Touch (table 15edc0, shared by 17 classes): (number) Keeps the number given with the kind of the part, +14. Fighter_SetPart calls it when the number is another one than before. A touch makes no use of it. |
| v10 | 203ad950 | Body_ReadyStep | (body) Returns +84 (byte). Method 10 of Body (table 15e480): How far the set-up of the part is, 4 = ready. Fighter_ReadyStep takes the smallest of the six parts. Parts without a set-up of their own always answer 4. |
| v11 | 203aca40 | Fighter_BodyMessage | (body, message number, message) Method 11 of the body: message 5 = method 62 with a number, returns 0; 6 = Fighter_OrderDone, but returns -1 all the same, as for messages it does not know. |
| v12 | 203afe10 | Fighter_JoinGauge | (body, other fighter) From now on uses the gauge of the other one; the counters of users at +6c are kept right. |
| v13 | 203afbc0 | Fighter_SetTarget | (body, target) The target may be 0. Whom it is fighting. When the new target is on Jack's side, the fight has lasted 30 s or more and exactly two people aim at that target already, it calls d2 (many aim at him). Nothing when the target stays the same. |
| v14 | 203ad970 | Fighter_Target | (body) Whom it is fighting, or 0. |
| v15 | 203afb70 | Fighter_CanBeTarget | (body) Whether one can aim at it: not with effect 93 and not hidden (Fighter_SetHidden). |
| v16 | 203afa50 | Fighter_SetHidden | (body, hidden) 1 = from now on nobody can aim at it, and all fighters with a person number below 2000 who did lose the target; missiles and helpers keep it. 0 = one can aim at it again. |
| v17 | 203aefd0 | Fighter_LoseHp | (body, points, to kill) Takes HP and shows the number; at most 9999 when "to kill" is 0. Who cannot be hurt (bit 7 of +12) loses nothing. At 0 HP: effect 96 (decimal) leaves 1 HP, when "to kill" is 1 all the HP it had; "Nine Lives" may leave 1 HP, only when "to kill" is 0. Otherwise ailment 10 = defeated. Returns 1 when defeated. The number is shown even when nothing is lost. A defeat also costs 25 (decimal) friendship; with 15 % or less left he calls out (call cd hex), but not when "to kill" is 1. |
| v18 | 203aee40 | Fighter_GainHp | (body, points, defeated too) Gives HP and shows the number; one who was defeated stands up again. Returns what was really gained. At most 9999; one with 0 HP gets nothing without "defeated too". |
| v19 | 203af880 | Fighter_SetAilment | (body, ailment, strength) Strength is that of Ailment_Works; below 0 it takes hold always, -2 = and never ends. Gives an ailment, 0 = heals it. 1 paralyze, 2 confuse, 3 freeze, 4 blaze, 5 petrify, 6 poison, 7 bind, 8 blind, 9 curse, 10 defeated. Goes through the effects, which then call the methods below. 0 = it has that ailment now, -1 = it did not take hold. |
| v20 | 203ad980 | Fighter_StoreAilment | (body, ailment) Only writes the number down, for a person also in the record. |
| v21 | 203ad9b0 | Fighter_Ailment | (body) Number of the ailment, 0 = none (numbers at Fighter_SetAilment). |
| v22 | 203af480 | Fighter_ActiveAilment | (body) The ailment, but 0 while its object says that it is not at work. |
| v23 | 203af440 | Fighter_HideAilment | (body, hidden) Hides what shows the ailment, or shows it again, without ending it: calls SetHidden of the ailment (+98). |
| v24 | 203af560 | Fighter_StartAilment | (body, ailment, quietly) Ends the old one and makes the object which does the work of the new one (+98); each ailment has a class of its own. 0 = only ends the old one. Not quietly, he may also call something (not for 10, defeated). |
| v25 | 203af520 | Fighter_EndAilment | (body) Removes the object of the ailment. |
| v26 | 203af4f0 | Fighter_AilmentTime | (body) How long the ailment has lasted already (+20 counts up); the largest number there is without one. After 180 a hit may end it. |
| v27 | 203ad9c0 | Fighter_IsAlive | (body) 1 while the HP in the record (+0; record at +60 of the block +8c) are not 0. |
| v28 | 203ad9e0 | Fighter_Hp | (body) Present HP, +0 of the record (at +60 of the block +8c). |
| v29 | 203ad9f0 | Fighter_MaxHp | (body) Most HP: own + bonus, between 0 and the record's limit. |
| v30 | 203ada40 | Fighter_HpShare | (body) HP / most HP, 0 to 1. |
| v31 | 203adb00 | Fighter_SetHp | (body, points) Sets the HP of one who is alive; with 0 nothing happens. More than his most HP becomes the most, below 0 becomes 0. |
| v32 | 203adc10 | Fighter_Level | (body) Level, byte +25 of the record (at +60 of the block +8c). |
| v33 | 203adc20 | Fighter_Strength | (body) ATK with bonus, 0 to 999, without the weapon. |
| v34 | 203adc70 | Fighter_Toughness | (body) DEF with bonus, 0 to 999, without the armour. |
| v35 | 203adcc0 | Fighter_Evasion | (body) EVA with bonus, 0 to 999: +1c and +1e of the record. |
| v36 | 203add10 | Fighter_Luck | (body) LUK with bonus, 0 to 999: +20 and +22 of the record. |
| v37 | 203add60 | Fighter_Attack | (body) The attack value worked out from ATK and weapon, +78 of the block +8c. |
| v38 | 203add70 | Fighter_Defence | (body) The defence value worked out from DEF and armour, +7a of the block +8c. |
| v39 | 203add80 | Fighter_Resistance | (body) Resistance against ailments, byte +7c of the block +8c. |
| v40 | 203add90 | Fighter_ExtraDamage | (body) Extra damage: added to hits of damage kinds 1 and 5, before chain, power of the hit and element are multiplied in. |
| v41 | 203adda0 | Fighter_AilmentLuck | (body) Helps ailments of one's own to take hold. |
| v42 | 203addb0 | Fighter_Values | (body) The values block (+8c): record at +60, computed values from +78. |
| v43 | 203addc0 | Fighter_ComputeValues | (body) Works the values out again (Stats_Compute). |
| v44 | 203adde0 | Fighter_ReadEquipment | (body) Reads weapon, armour and both accessories again, then the values. |
| v45 | 203ade80 | Fighter_AttackElement | (body) Element of the weapon. |
| v46 | 203ade90 | Fighter_DefenceElement | (body) Element of the armour, without one that of the person. |
| v47 | 203adea0 | Fighter_WeaponExtra | (body) Method 47 of the body: +8c of the values, set by Stats_FromEquipment: -20 for weapon class 0, 20 for class 2, else 0. Added to the size of the striking parts when an attack begins and to the reach a member of a link counts with. |
| v48 | 203adeb0 | Fighter_AilmentResistance | (body, ailment) Resistance in percent (0, 25, 50 or 100), byte +7f + ailment of the values: the best of armour and both accessories; only for those with a short record (creatures) also their own. |
| v49 | 203aded0 | Fighter_AddGauge | (body, points) Gauge for volty blows up or down. It stays between 0 and 100. When it goes up, parts of a point are kept (+70) until they make a whole one; when it goes down they are cut off. |
| v50 | 203adfa0 | Fighter_SetGauge | (body, value) Value: 0 to 100. Sets the gauge. |
| v51 | 203adfe0 | Fighter_GaugeShare | (body) Gauge, 0 to 1. |
| v52 | 203ae050 | Fighter_Gauge | (body) Gauge, 0 to 100. |
| v53 | 203ae060 | Fighter_Ability | (body) Method 53 of the body: number of the person's ability (record +58), 0 for those without a full record. |
| v54 | 203ae080 | Body_AbilityLevel | (body) Method 54: level of the person's ability, 0 = none, byte +59 of the record (+60 of the values block +8c), 0 for those without a full record (+69 set). Built like Fighter_Ability, which gives +58. |
| v55 | 203ac8a0 | FighterBody_V55 | Returns 0. Method 55 of FighterBody (table 15f2d0), shared by 3 classes. |
| v56 | 203ae0a0 | Body_NameLength | (body) How many letters the name in its record has: short words at +2c (hex) before the first 0, 10 (hex) at most. Method 56 of the body; nobody calls it. |
| v57 | 203afcd0 | Fighter_AddFriendship | (body, points) Adds to the person's affection (002895f0, -1000 to 1000). Only for people with a place in the party (+ac), not for the leader's own fighter. +1 for each without ailment after a fight, +10 when somebody comes in by effect 124 (decimal), -25 when he is defeated. |
| v58 | 203ae0f0 | Body_SetHitsGiven | (body, number) Sets +a8 to the argument. Method 58 of Body (table 15f2d0): (number) Sets the count of method 59. Fighter_TakeHit counts it up for the attacker, Fighter_MotionChanged sets it to 0 when the attack ends. Empty in the empty body. |
| v59 | 203ae100 | Body_HitsGiven | (body) Returns +a8. Method 59 of Body (table 15f2d0): How many hits of its present attack landed without being guarded. The empty body says 0. With method 61: LinkWave_Update and LinkArrow_Update ask whether an attack met anybody. |
| v60 | 203ae110 | Body_SetGuardedHitsGiven | (body, number) Sets +ac to the argument. Method 60 of Body (table 15f2d0): (number) Sets the count of method 61. Fighter_TakeHit counts it up for the attacker, Fighter_MotionChanged sets it to 0 when the attack ends. Empty in the empty body. |
| v61 | 203ae120 | Body_GuardedHitsGiven | (body) Returns +ac. Method 61 of Body (table 15f2d0): How many hits of its present attack were guarded. The empty body says 0. KamikazeLink_Update adds it to method 59 and explodes when the sum grows. |
| v62 | 203ae130 | Body_SetHitRule | (body, rule) Sets +b0 (byte) to the argument. Method 62 of Body (table 15f2d0): (rule) Which hits it takes are counted by method 64; for the values see method 63. Empty for missiles and empty bodies. Called by Fighter_BodyMessage for message 5. |
| v63 | 203ae140 | Body_HitRule | (body) Returns +b0 (byte). Method 63 of Body (table 15f2d0): Which hits taken count: 2 = only when the attacker struck right after a just guard, 3 = only volty blows, else all. Bodies without the count say 0. Asked by Fighter_TakeHit. |
| v64 | 203ae150 | Body_SetHitsTaken | (body, number) Sets +b4 to the argument. Method 64 of Body (table 15f2d0): (number) Sets the count of method 65. Fighter_TakeHit counts it up for the one hit, scripts set it with ActorValue_Body64. Empty for missiles and empty bodies. |
| v65 | 203ae160 | Body_HitsTaken | (body) Returns +b4. Method 65 of Body (table 15f2d0): How many unguarded hits it has taken that the rule of method 63 counts. Missiles and empty bodies say 0. Read by Fighter_TakeHit and for scripts by ActorValue_Body64. |
| v66 | 203ae170 | Body_SetGuardedHitsTaken | (body, number) Sets +b8 to the argument. Method 66 of Body (table 15f2d0): (number) Sets the count of method 67. Fighter_TakeHit counts it up when it guarded a hit, scripts set it with ActorValue_Body66. Empty for missiles and empty bodies. |
| v67 | 203ae180 | Body_GuardedHitsTaken | (body) Returns +b8. Method 67 of Body (table 15f2d0): How many hits it has guarded. Missiles and empty bodies say 0. Read by Fighter_TakeHit and for scripts by ActorValue_Body66. |
| v68 | 203ae190 | Body_LastHitGiven | (body) Returns the address of +1c. Method 68 of Body (table 15f2d0): Address of the note on the last hit it gave (whom, damage, kind, time the attack began, how many attacks so far), 0 = keeps none, as missiles do. Used by Fighter_TakeHit, Fighter_MotionChanged, BattleScript_LastHitDone. |
| v69 | 203ae1a0 | Body_LastHitTaken | (body) Returns the address of +34. Method 69 of Body (table 15f2d0): Address of the note on the last hit it took (by whom, damage, kind, time, how many), 0 = keeps none, as missiles do. Used by Fighter_TakeHit, LinkGuard_Update, BattleScript_LastHitTaken. |
| v70 | 203ae1b0 | Body_SetLastDamage | Empty here. Method 70 of Body (table 15f2d0): (damage, -1 = none) A missile keeps the damage of its last hit; empty for others, a fighter has it in its note of method 68. Set by Fighter_TakeHit, taken back by KamikazeLink_Update. |
| v71 | 203ae1c0 | Body_LastDamage | (body) Returns +24. Method 71 of Body (table 15f2d0): Damage of the last hit it gave, -1 = none; the empty body says -1. KamikazeLink_Update takes 40 percent of what its explosions did from the HP of the link's member who made them; effect 90 (decimal) in Effect_Start gives as many HP to its target. |
| v72 | 2039daf0 | FighterBody_SetHitPlace | Empty here. Method 72 of FighterBody (table 15f2d0, shared by 2 classes): (place) A missile keeps where its blow met somebody; empty for fighters and empty bodies. Called by Fighter_TakeHit for the attacker. |
| v73 | 203ac8e0 | FighterBody_HitPlace | Returns 0. Method 73 of FighterBody (table 15f2d0, shared by 2 classes): Address of the place where its last blow met somebody; 0 = keeps none, as fighters and empty bodies do. KamikazeLink_Update puts the explosion there. |
| v74 | 203aec70 | Fighter_LoadAttacks | (body) Gets a fighter's set of attacks (203846c0) by person, kind of figure (an even one less 1) and kind of the weapon worn (0 = none), so it has to run again after a change of weapon. The old set is let go only after the new one is there; then the list of moves for the computer (+64) is made anew. |
| v75 | 203aec30 | Fighter_AttackSet | (body) The combo part (+c, ComboLinks) of its set of attacks (+9c), not the set itself; without a set the empty one all share. |
| v76 | 203aeb60 | Fighter_FindAttack | (body, attack, blow, -) Attack -1 = the one of the motion now, blow -1 = the one in use. One blow of an attack from the fighter's set. If the attack is the one at +a4, the one at +a5 is taken instead. Without a set, a motion player or a blow in use the shared empty blow. |
| v77 | 203ae1d0 | Fighter_SetBlowInUse | (body, blow number) Number of the blow in use, -1 = none: which entry of the attack counts (HitDisc.index). |
| v78 | 203ae1e0 | Fighter_BlowInUse | (body) Which blow of the attack is in use, -1 = none; set by Fighter_SetBlowInUse. Not the number of the attack. |
| v79 | 203aeb30 | Fighter_CountOrNthAttack | (body, -1 or n) Method 79 of the body: AttackSet_CountOrNth for its set of attacks (+9c), 0 without one. |
| v80 | 20395fe0 | FighterBody_SetAttackNumber | Empty here. Method 80 of FighterBody (table 15f2d0, shared by 2 classes): (number) Gives a missile or helper the attack it makes, which method 110 reads. Empty for fighters: theirs is the motion that plays. Called by Fighter_CreateHelper. |
| v81 | 203ac900 | FighterBody_SetItem | Empty here. Method 81 of FighterBody (table 15f2d0, shared by 2 classes): (thing, on whom) Makes a missile a thrown thing: a copy of that thing's attack, aimed at the side of the one it is for. Empty for all others. Called by Cmdd0_FighterAct. |
| v82 | 203aeb00 | Fighter_ReadJackCombo | (body) Method 82 of the body: AttackSet_JackComboFromFlags for its set of attacks (+9c), when there is one. |
| v83 | 203ae1f0 | Body_AiMoves | (body) Returns the address of +64. Method 83 of Body (table 15f2d0): Address of the list of its moves for the computer (heals, cures, ailments), 0 = has none. Asked by Script_PickMove, BattleScript_Search, LinkWide_Update and EnemyInfo_Fill. |
| v84 | 203ae200 | Fighter_FileHasWord4c | (body) Method 84 of the body: 1 when the fighter has lists of orders (+88) and the word at +4c was taken from its file of attacks (+50 is 1, see AttackRequest_Take). |
| v85 | 203ae8c0 | Fighter_Order | (body, command, giver, about whom) A companion gets a command. -1 cannot take any, -2 does not know it, -3 not able: command 2 without a move that heals, or a volty blow while what he does cannot be broken off, -4 not now: volty blow without a full gauge, "Last Resort" with 30 % HP or less, an ailment that forbids it. |
| v86 | 203ae810 | Fighter_OrderDone | (body, order) Takes this order (-1 = all) out of both lists. If the current order becomes another one by that, the brain is told the new one, or 0, 0 when none is left. |
| v87 | 203ae230 | Fighter_LastingOrder | (body) Method 87 of the body: the first of the orders without an end, or 0. |
| v88 | 203ae260 | Fighter_TimedOrder | (body) Method 88 of the body: the first of the orders with a time, or 0. |
| v89 | 203ae290 | Fighter_CurrentOrder | (body) The order at hand, or 0: number at +14, target at +18. |
| v90 | 203ae2b0 | Fighter_GuardedPercent | (body, n) Method 90 of the body: percent n (0 to 4, more = 4) of the first row, +54. BattleScript_Answer 24 (decimal) asks it with the hits guarded in a row - 1; in a link those of all its members are added up. |
| v91 | 203ae300 | Fighter_HitPercent | (body, n) Method 91 of the body: percent n (0 to 3, more = 3) of the second row, +59. BattleScript_Answer 23 (decimal) asks it with the hits taken in a row - 1; in a link those of all its members are added up. |
| v92 | 203ae350 | Fighter_HitPercentCanGuard | (body, n) Method 92 of the body: percent n (0 to 3, more = 3) of the third row, +5d. BattleScript_Answer 22 (decimal) asks it with the hits taken in a row - 1, in a link the hits of all its members added up, and only when the fighter can guard, else the answer is 0. |
| v93 | 203ae3a0 | Fighter_ExchangeAttack | (body, played attack, counted attack) Method 93 of the body: while the motion of the played attack runs, it counts as the counted attack (+a4, +a5; see Fighter_PlayedAttack). Counted attack 0 or both the same = no exchange. Called by Fighter_Miracle with motion 14. |
| v94 | 203ae3e0 | Fighter_Dagols | (body) The dagols one gets for it. |
| v95 | 203ae3f0 | Fighter_Experience | (body) The experience one gets for it. |
| v96 | 203ae400 | Fighter_LeftItem | (body) The thing it has with it that may be left behind or stolen (+76 of the values, picked by Stats_Init), 0 = none. For creatures it only counts for the theft: what they leave is rolled for each of their things. |
| v97 | 203ae410 | Fighter_ItemChance | (body) How often it leaves a thing, percent: +68 of the creature's record, always 100 for one with the long record of a person. |
| v98 | 203ae440 | Fighter_VisitLeftItems | (body, visitor) Method 98 of the body: LeftItems_Visit for its values (+8c). |
| v99 | 203ae460 | Body_SetRobbed | (body, robbed) Sets +c7 (byte) to the argument. Method 99 of Body (table 15f2d0): (1 or 0) Notes that its thing was stolen. Empty for missiles and empty bodies. Called by Effect_Start when a theft succeeds. |
| v100 | 203ae470 | Body_WasRobbed | (body) Returns +c7 (byte). Method 100 of Body (table 15f2d0): 1 when its thing was stolen already: it cannot be stolen again and is not left behind. Missiles and empty bodies say 0. Asked by Effect_Start and Reward_MaybeOneItem. |
| v101 | 203ae480 | Fighter_AddItem | (body, thing) Method 101 of the body: puts a thing behind those it is holding (list at +bc, how many at +c6). -1 when it already has five. |
| v102 | 203ae4c0 | Fighter_FirstItem | (body) The first of the up to five stolen things noted at +bc (what it robbed, or what was robbed from it), for the call about the theft. How many there are (+c6) is not looked at: after the last one was taken off its number still stands here. |
| v103 | 203ae4d0 | Fighter_TakeFirstItem | (body) Removes the first of the items it is holding (list at +bc, how many at +c6). |
| v104 | 203ae520 | Fighter_NoteLinked | (body) Method 104 of the body, called only by Link_TakeIn (203c5440) when it joins a link: sets byte +c8, "was in a link during this fight". Has nothing to do with stealing; that is byte +c7 (methods 99 and 100, 203ae460 and 203ae470). |
| v105 | 203ae530 | Fighter_WasLinked | (body) Method 105 of the body: byte +c8, whether it was in a link during this fight. Read only by Fight_CountUp (20381680), which counts +67 of the person's record (+5b behind the head of c bytes) up for it; at 15 the leader may learn that person's ability. |
| v106 | 203ae540 | Body_Values | (body) Returns +8c. Method 106 of Body (table 15f2d0): Its block of values; a missile gives that of the one who shot, 0 = has none. Taken by MissileBody_SetUp, Fighter_ShareGauge and Fighter_JoinGauge. |
| v107 | 203ae550 | Fighter_GaugeValues | (body) The values block whose gauge it uses (+90), perhaps that of another fighter. |
| v108 | 203ae560 | Body_AttackSet | (body) Returns +9c. Method 108 of Body (table 15f2d0): Its set of attacks as it is, 0 = has none. A missile takes over that of the one who shot in MissileBody_SetUp. |
| v109 | 203aca10 | FighterBody_ItemAttack | Returns 0. Method 109 of FighterBody (table 15f2d0, shared by 2 classes): Own copy of the attack of a thrown thing. Only a missile can have one; fighters and empty bodies say 0. MissileBody_SetUp copies it when a missile sends another one. |
| v110 | 203ae570 | Fighter_PlayedAttack | (body) Method 110 of the body: number of the motion that plays (motion player +c0, 24 bits), 0 without a player. When it is the exchanged one (+a4) the answer is +a5. A missile takes it as its attack. |
| v111 | 203ae5c0 | Fighter_Record | (body) The record of the person: HP at +0, level at +25. |

## Mind (`m58`)

| method | address | name | what it does |
|---|---|---|---|
| v00 | 2039dcc0 | Fighter_MindDestruct | (mind, flag) Destructor of the mind: the command earthquake at work (+274), its link (+278), the picture of the full gauge (+27c) and the hold (+74) go. |
| v01 | 2039dc90 | Fighter_MindJoin | (mind) Method 1 of the mind: hands the fighter (+c) to its built-in parts: motion part (+1c, its word 0), hold (+74, its word 0), glow (begins at +268, the fighter at its +8 = +270). Step of the set-up +280 = 2. Returns 0. |
| v02 | 2039dbb0 | Fighter_MindStart | (mind) Method 2 of the mind, third step of a new fighter: weight and drag by table 3f3410 into the actor's mover (+1dc, +1e0). Class 0 is neither thrown nor knocked down by a hit, it falls only when defeated (+2c1 = 1). Notes +10 of the figure values at +2bc. +280 = 4, ready. |
| v03 | 2038a6a0 | Touch_Start2 | Empty here. Method 3 of Touch (table 15edc0, shared by 16 classes): Last step of a new fighter, once all parts are ready: Fighter_StartParts calls it for all six. No touch has anything to do here (the body begins its ailment). |
| v04 | 20398590 | Fighter_MindUpdate | (mind) Each picture: what it is doing goes on - planned attacks, guard, spell, item, standing up. |
| v05 | 20399aa0 | Fighter_MindForget | (mind, fighter) Method 5: a fighter leaves the fight. Goes out of the lists +9c and +1a8, is let go if held, and actions, turning (+294), earthquake (+274) and command (+2ec, +2f0) that concern it end; the link (+278) is told by its method 2. |
| v06 | 2038a310 | Touch_OnNewFigure | Empty here. Method 6 of Touch (table 15edc0, shared by 17 classes): The model of the fighter changes: Touch_EndLater, the striking parts are switched off in the next picture. Fighter_PartsNewFigure calls it for all parts. Missiles and the empty touch: nothing. |
| v07 | 2038adf0 | Figure_PutIn | Empty here. Method 7 of Figure (table 15e480, shared by 10 classes): The part takes over its place in the fighter, also when a kept one comes back; method 1 only runs for a new one. Called by Fighter_SetPart. Empty = nothing to do. |
| v08 | 2038ae00 | Figure_TakenOut | Returns 1. Method 8 of Figure (table 15e480, shared by 8 classes): Another part takes this one's place: tidy up. 1 = it can be freed, 0 = the fighter keeps it for later (script brain, bodies). Asked by Fighter_SetPart; the base says 1. |
| v09 | 2038ae10 | Touch_SetNumber | (touch, number) Sets +14 to the argument. Method 9 of Touch (table 15edc0, shared by 17 classes): (number) Keeps the number given with the kind of the part, +14. Fighter_SetPart calls it when the number is another one than before. A touch makes no use of it. |
| v10 | 2039e960 | Mind_ReadyStep | (mind) Returns +280 (byte). Method 10 of Mind (table 15e480): How far the set-up of the part is, 4 = ready. Fighter_ReadyStep takes the smallest of the six parts. Parts without a set-up of their own always answer 4. |
| v11 | 2039e030 | Fighter_MindMessage | (mind, message number, message) Method 11 of the mind: message 2 = forbid shouts (method 27), 3 = slower changes of motion on or off (method 74), 4 = give a command (command, on whom, about whom), 7 = begin a link. 0 = done, -1 = not understood, or somebody named is not in the fight. |
| v12 | 20397b20 | Fighter_State | (mind) What it is doing: 1, 2 stands, walks; 3 about to attack; 5 guards; 6 dodges; 7 guard broken; 8 flies; 9 falls; 10 lies; 11 stands up; 12 defeated; 13 attacks; 18 uses an item; 19 flinches; 20 rest; 21 hurts from blaze. 4 walks up to use a big spell or miracle; big spell: 14 prepares, 15 goes off; miracle: 16 prepares, 17 goes off. By motion: table 3f1ec0. |
| v13 | 20397fd0 | Fighter_IsFree | (mind) Whether its motion lets it turn and be placed: standing, walking and the like, and not attacking (state 13), in a big spell (14, 15) or in a miracle (16); numbers decimal. |
| v14 | 2039a300 | Fighter_CanAttack | (mind) May begin an attack now: the motion allows it, it is not attacking and none is planned. |
| v15 | 20397a10 | Fighter_CanChain | (mind, ignore combo) In an attack: whether the next one of the combo may follow. Its first blow must have begun (+6e, docs/motion-scripts.md; it need not have met anybody), none asked for yet (+6d), +70 (no more blows) not 1, and no ailment that forbids attacks. Unless ignore combo is set also: fewer than five attacks and the combo has a next one. |
| v16 | 20397980 | Fighter_CanGuard | (mind) Has a motion for guarding, is allowed to, and the ailment lets it (table 3f2390). |
| v17 | 2039e970 | Fighter_CanBreakOff | (mind) Method 17 of the mind: may a volty blast begin? His set of motions holds one (motion b, bit 1 of +10 of the table) and the time at +2b0 is over, which only runs for side not 0. What he is doing at the moment is not asked. |
| v18 | 203978a0 | Fighter_IgnoresHit | (mind, attacker, hits untouchable) A hit does not count: this attack already hit it, it holds somebody (+78), or, only with 0, it cannot be touched just now (times +2a4, +2ac, mark +2c0). |
| v19 | 2039e9e0 | Fighter_ForgetHits | (mind, attacker) It can be hit again by an attack that already hit it. Called for everybody when a blow ends. |
| v20 | 2039ea00 | Fighter_SetUntouchable | (mind, untouchable) Kept at +2c0. Ordinary hits pass through. Order 0c of a motion's script: lying, standing up, a few attacks. |
| v21 | 2039ea20 | Fighter_SetFleeing | (mind, fleeing) Method 21: bit 1 of +2c0, hits pass through. Set by FleeBrain_Update when the fighter begins to flee. |
| v22 | 2039ea40 | Fighter_SetLeaping | (mind, leaping) Method 22: bit 3 of +2c0, hits pass through. Leap_Update sets it while the fighter leaps to its place in a link and clears it afterwards. |
| v23 | 2039ea60 | Mind_SetApproach | (mind, approach) Sets +2c8 (byte) to the argument. Method 23 of Mind (table 15eb40): (0 to 2, +2c8) How it goes to an attack: 0 walks up, 1 only turns to the target, 2 strikes where it stands. Links set it (LinkLine_TakeIn 2); used by Fighter_Act and Fighter_BigSpell. |
| v24 | 2039ea70 | Mind_SetAttacksOff | (mind, attacks off) Sets +2c9 (byte) to the argument. Method 24 of Mind (table 15eb40): (1 or 0, +2c9) A link forbids attacks and big spells; Fighter_Act and Fighter_BigSpell then only note the wish, see 34. Set by LinkCircle_TakeIn, LinkWide_TakeIn and others. |
| v25 | 2039ea80 | Mind_SetCombosOff | (mind, combos off) Sets +2ca (byte) to the argument. Method 25 of Mind (table 15eb40): (1 or 0, +2ca) No further blow may be asked for during an attack; Fighter_Act refuses and only notes the wish (+2ce). LinkLine_TakeIn sets it, LinkLine_Leave clears it. |
| v26 | 2039ea90 | Mind_SetGuardOff | (mind, guard off) Sets +2cb (byte) to the argument. Method 26 of Mind (table 15eb40): (1 or 0, +2cb) Guarding is forbidden: Fighter_CanGuard says no. LinkAttack_TakeIn sets it, LinkAttack_Leave clears it. |
| v27 | 2039eaa0 | Mind_SetSilence | (mind, silence) Sets +2cf (byte) to the argument. Method 27 of Mind (table 15eb40): (0 to 2, +2cf) 1 forbids all shouts, 2 all but a few. Set by message 2 of Fighter_MindMessage, which scripts send with brain_order (d6). Read by method 28. |
| v28 | 2039eab0 | Mind_Silence | (mind) Returns +2cf (byte). Method 28 of Mind (table 15eb40): 0 = may shout, 1 = no shouts at all, 2 = only lines 0-30, 300-330 and a few signs. Shout_Start asks. The empty mind answers 1, so it never shouts. |
| v29 | 2039eb20 | Mind_SetThrownDown | (mind, thrown down) Sets +2c2 (byte) to the argument. Method 29 of Mind (table 15eb40): (1 or 0, +2c2) Marks that it lies because a script threw it down. BattleScript_ThrowDown sets it; hits, defeat and standing up clear it. |
| v30 | 2039eb30 | Mind_IsThrownDown | (mind) Returns +2c2 (byte). Method 30 of Mind (table 15eb40): 1 = it lies because a script threw it down (+2c2). Shout_IsOver then leaves out cry e0 (hex); ActorValue_ThrownDown gives it to scripts. Base: 0. |
| v31 | 2039eb40 | Fighter_NoteCritical | (mind) Notes that the attack made a critical hit. |
| v32 | 2039eb50 | Fighter_HadCritical | (mind) Whether the attack already made a critical hit; a second one is not given. |
| v33 | 2039eac0 | Mind_OnlyFalls | (mind) Returns +2c1 (byte). Method 33 of Mind (table 15eb40): 1 = weight class 0: a hit neither throws it nor knocks it down, it falls only when defeated (+2c1, set by Fighter_MindStart). Fighter_TakeHit reads the byte itself; Touch_Update copies the answer into bit 4 of +68 of the body in every picture of a blow. Base: 0. |
| v34 | 2039ead0 | Fighter_TriedAttack | (mind) Method 34 of the mind: whether it was asked for an attack or big spell that a link has switched off (+2ce = 2, true for one round). Links take it as the sign to act. |
| v35 | 2039eae0 | Mind_IsInLink | (mind) Returns +2cc (byte). Method 35 of Mind (table 15eb40): 1 = taken into a link that has begun its work (+2cc). Fight_CanBlast says no then, Grab_Begin holds nobody, Fighter_SetSide ends the link. Base: 0. |
| v36 | 2039eaf0 | Mind_SetInLink | (mind, in link) Sets +2cc (byte) to the argument. Method 36 of Mind (table 15eb40): (1 or 0, +2cc) Marks it as in a link: Link_TakeIn sets 1, Link_LeaveMember 0. Read by method 35. Base: nothing. |
| v37 | 2039eb00 | Mind_IsLinked | (mind) Returns +2cd (byte). Method 37 of Mind (table 15eb40): 1 = belongs to a link, from Link_Begin on, before method 35 says so (+2cd). Effect_Start then does not start effects 26-29, 31, 32, 57, 61, 88, 89 (decimal) of source 0 or 11 (61: 9 or 11). Base: 0. |
| v38 | 2039eb10 | Mind_SetLinked | (mind, linked) Sets +2cd (byte) to the argument. Method 38 of Mind (table 15eb40): (1 or 0, +2cd) Marks a member of a link: Link_Begin sets 1, Link_End, Link_LetOut and Link_LeaveMember set 0. Read by method 37. Base: nothing. |
| v39 | 2039eb60 | Fighter_OpenCombo | (mind) The next attack may be asked for: +6e = 1. Called when a blow begins. |
| v40 | 2039eb70 | Fighter_IsNextAttack | (mind, attack) Whether attack n is the one that comes next, not the one going on: the attack at place +6c of its combo (+6c = attacks begun so far), or 10 (decimal) when a volty blow was asked for (+6f). Attack ff = any. |
| v41 | 203977d0 | Fighter_NextInCombo | (mind) Order 03 of a motion's script: begins the next attack if one was asked for (+6d); from then on none can be asked for. He turns to his target for the blend time of the combo (+28c), but only while it is still the planned one (+288), else not at all. When none was asked for, the combo is over: Fighter_DeathHits. |
| v42 | 2039ebc0 | Fighter_ForgetNextAttack | (mind) Method 42 of the mind: takes back the wish for a next attack (+6d) and for a volty blow (+6f). |
| v43 | 2039ebd0 | Fighter_StopCombo | (mind) No attack follows the one at hand. Happens when the target guards. |
| v44 | 2039ebf0 | Mind_HasAskedNext | (mind) Returns +6d (byte). Method 44 of Mind (table 15eb40): 1 = the next blow of the combo is asked for (+6d). AttackLink_MayAttackOn then counts one attack more for the leader. Base: 0. |
| v45 | 2039ec00 | Fighter_AttackCount | (mind) How many attacks of the combo it has made. |
| v46 | 2039ec10 | Fighter_SetHitPlace | (mind, place) Method 46: notes at +320 where the blow meets it. The sparks and figures of Fighter_TakeHit are made there. |
| v47 | 2039ec20 | Mind_SetLinkHitSign | (mind, hit sign) Sets +310 (byte) to the argument. Method 47 of Mind (table 15eb40): (0 to 2, +310) What its hits show besides the usual sparks while in a link: LinkBox_TakeIn sets 1, LinkAttack_TakeIn 2, leaving sets 0. Read by method 48. |
| v48 | 2039ec30 | Mind_LinkHitSign | (mind) Returns +310 (byte). Method 48 of Mind (table 15eb40): What Fighter_TakeHit shows besides when this attacker hits: 0 nothing, 1 figure fae (hex) at the one hit, 2 a second spark 100 beside the place of the hit. Base: 0. |
| v49 | 2039ec40 | Fighter_IsJustGuard | (mind) Method 49 of the mind: whether the time at +2a8 still runs, which Fighter_JustGuard sets to 60 (decimal). Fighter_TakeHit asks the attacker and counts such a hit for the rules of lessons. |
| v50 | 2039ec70 | Mind_EndJustGuard | (mind) Sets +2a8 to 0. Method 50 of Mind (table 15eb40): (+2a8 = 0) The hit after a guard is counted, so further hits of this attack are not. Fighter_TakeHit calls it right after method 49 said 1. Base: nothing. |
| v51 | 2039ec80 | Mind_LyingTime | (mind) Returns +2b4 (float). Method 51 of Mind (table 15eb40): How long it has been lying, in 1/60 s (+2b4, counted in state 10). BattleScript_Update gives it to the script block for lying, BattleScript_Answer to question 17. Base: 0.0. |
| v52 | 2039ec90 | Mind_FrozenBustMark | (mind) Returns +40 (float). Method 52 of Mind (table 15eb40): Value of the curve of node BustupBase, plus 0.01, when the motion was frozen (+40). From 1.0 on Shout_IsOver gives the talk portrait bit 20 (hex). Base: 0.0. |
| v53 | 2039eca0 | Fighter_ChainCount | (mind) How many hits it has just taken in a row; each adds 1 % to the next. |
| v54 | 2039ecb0 | Fighter_GuardCount | (mind) How many hits it has just guarded in a row. |
| v55 | 2039ecc0 | Mind_AirHitCount | (mind) Returns +1a0. Method 55 of Mind (table 15eb40): How many hits it took in a row while flying (+1a0); each makes the next throw weaker (0.9 0.7 0.6 0.5 0.4, then none). Fighter_TakeHit reads the field itself; nobody calls the method. Base: 0. |
| v56 | 20397560 | Fighter_Kill | (mind) Takes all HP without any number on the screen and stops its motion where it is (Motion_Freeze, reason 4); it does not fall. The steps of Defeat_Update begin at 2, with a rest of 1/60 second, so it fades away at once (the one the player leads stays). 0 = done, -1 = it did not die. |
| v57 | 2039ecd0 | Fighter_IsGone | (mind) Method 57 of the mind: 1 when the defeat has come to its last step (+94 is 4, see Defeat_Update). Asked by the rule that ends a fight. |
| v58 | 2039ece0 | Fighter_Grab | (mind, other fighter) Takes hold of the other one (Grab_Begin), for 30/60 s when that one is led by the pad, else 120/60 s. Nothing when it holds somebody already, is in a link, or the other one cannot be held. |
| v59 | 2039ed00 | Fighter_LetGo | (mind, push) Lets go of the one it holds (Grab_End); push 1 = it is itself thrown back away from him. |
| v60 | 2039ed20 | Fighter_IsHolding | (mind) Whether it holds somebody. |
| v61 | 2039ed30 | Fighter_MotionSet | (mind) Method 61 of the mind, byte +2d0: which of its two sets of motions (0 or 1) is in use. Fighter_MotionChanged turns it over each time wish 8 (motion 20, script order rest) begins. When it changes, block +24 of the fighter's script runs; BattleScript_Doing gives it as r1. |
| v62 | 2039ed40 | Fighter_SpellTime | (mind) Time the big spell must be prepared in all, +2dc. It does not count down; +2d8 counts up to it. |
| v63 | 2039ed50 | Fighter_StartSpellTime | (mind) +2d2 from 3 to 4: from now on the time of preparing a big spell counts (+2d8, see Fighter_MindUpdate). Order 0d of a motion's script, motion 13. The spell is let go later, with motion 14. |
| v64 | 2039ed70 | Fighter_SpellLevel | Level of the big spell being prepared, 0 = none. |
| v65 | 2039edb0 | Fighter_MiraclePauses | (mind) Method 65 of the mind: 1 while the time until the next miracle (+2e4) still runs. Only a miracle sets it, big spells do not wait for it. |
| v66 | 2039ede0 | Fighter_NoteDeathHit | (mind, fighter, attack value) Method 66: notes one it hit with effect 20, death at once, in the table at +1a8 (LargestByKey_Put). Fighter_DeathHits rolls for them when the combo is over. |
| v67 | 20398100 | Fighter_FaceFighter | (mind, other fighter, angle) Goes on turning towards another fighter, with the angle (radians) added to that direction; if it cannot now, then as soon as it can. 0 = noted, -1 = no other fighter given. |
| v68 | 20397ee0 | Fighter_FaceAngle | (mind, in any state, angle) Turns to an angle in radians about the upright axis, at the usual pace of its figure. 0 = done, -1 = it cannot now. The fighter it kept facing is given up (method 69) in both cases. |
| v69 | 20397eb0 | Fighter_StopFacing | (mind) Stops turning (Mind_StopTurning) and forgets whom or what it was to face (+294, +29c = 0). |
| v70 | 2039ee00 | Fighter_Freeze | (mind, reason bits) Stops its motion; it stays until every reason was taken away. If it was free before, it also drops what it was doing (Fighter_DropAction). |
| v71 | 2039ee40 | Fighter_Unfreeze | (mind, reason bits) Takes reasons for Fighter_Freeze away. |
| v72 | 2039ee60 | Fighter_ResetMotion | (mind) Drops attack, spell, item and motion and stands as at the start. |
| v73 | 2039eee0 | Fighter_SetMotionWay | (mind, moves actor) Method 73: 1 = the way its motion covers moves the actor (the usual state), 0 = the motion plays in place (Motion_SetWay). Links use it. |
| v74 | 2039ef00 | Mind_SetSlowStand | (mind, slow stand) Sets +44 (byte) to the argument. Method 74 of Mind (table 15eb40): (1 or 0, +44) With 1 Motion_BlendTime takes 8 pictures instead of 0 for changes without a time of their own. Only Fighter_MindMessage calls it (message 3). Base: nothing. |
| v75 | 2039ef10 | Mind_SetMotionSpeed | (mind, speed factor) Sets +3c (float) to the argument. Method 75 of Mind (table 15eb40): (factor, 1.0 = normal, +3c) Speed of its attack and spell motions (Motion_Attack, Motion_BigSpell). LinkWide_TakeIn sets 2.0, LinkWide_Leave 1.0. Base: nothing. |
| v76 | 203969a0 | Fighter_StartCommand | (mind, command, on whom, about whom) The leader gives a command to one companion or to all (on whom = 0; numbers in docs/effects.md), if the gauge has what it costs. It takes hold later, in Fighter_MindUpdate. 0 = given, -1 = he may not or the gauge is too low. |
| v77 | 2039ef20 | Fighter_IsCommanding | (mind) Whether it is giving a command just now (+2e8 is not -1). |
| v78 | 203968f0 | Fighter_CanCommand | (mind) Whether a command may be given now: nobody in the whole fight is giving one, +274 of its own is 0 and Fighter_CannotCommand says no (state, ailment, link). |
| v79 | 203967d0 | Fighter_EndCommand | (mind) The command is given or dropped: clears it (+2e8 = -1) with whom it is for and about and its time, and takes the call that goes with it (+2f4, below 0 = none) out of the row if it still waits. |
| v80 | 20395520 | Fighter_SetLink | (mind, link) Begins a link as its leader, 1 Wave to 10 Attack (docs/effects.md); each has a class of its own. 0 = ends the running one with burst and sound, below 0 = ends it quietly. A new link ends the running one first. Returns 0 = done, -1 = Fighter_CanLink says no (a running link stays), no memory, or no member could join. A trap on the sides of the enemies: with more than four members, places behind the end of a table of four are read. |
| v81 | 20395500 | Fighter_Link | (mind) Number of the link, 0 = none. |
| v82 | 203954d0 | Fighter_LinkTime | (mind) Time of the link, -1 = none. |
| v83 | 20395480 | Fighter_LinkPlace | (mind, member number) Where member n of the link has to stand (address of the place, link +40 + 10 hex * n); 0 = no link, or no place for him (its fourth number is below 0). |
| v84 | 20395030 | Fighter_CanLink | (mind, link, out members) Whether this leader may begin a link: no ailment, at least 10 in the gauge, standing or walking, at least three members (itself counted) without ailment, on Jack's side also with a place in this link by the flags. A running link may refuse. 1 = yes, 0 = no, also for one who is no leader. Link 0 (end it) or -1 needs only the leader, and for 0 the leave of the running link; ffff = any link, on Jack's side always 0. The list may be 0. Members who flee (brain 103) do not count either. The list is emptied first in any case. When the answer is no because fewer than three are left, those one or two stay in it. |
| v85 | 2039ef30 | Fighter_ItemInUse | (mind) Number of the item it is using, 0 = none. |
| v86 | 2039ef50 | Fighter_ItemWay | (mind) In which way it is using the item, 0 = uses none, 1 for his own side, 2 for all enemies, 3 for the fighter chosen, 4 for a person who is not in the fight. |
| v87 | 2039ef70 | Fighter_ItemTarget | (mind) On whom it is using the item. |
| v88 | 2039ef90 | Fighter_ItemNumbers | (mind) Method 88 of the mind: the two half words +304 (person or number of the thing it uses) and +306 as one word, 0 when it uses nothing (+302 = 0). |
| v89 | 20399d00 | Fighter_Glow | (mind, glow number) Glow: 0 fade out, 1 flash, 2 fade in. Method 89 of the mind: asks for a change of look (Glow_Start with +268). |
| v90 | 2039efc0 | Fighter_GlowByte | (mind, n) Method 90 of the mind: state of change n of the fighter's look, byte +268 + n: n = 0 fades out, 1 flashes, 2 fades in. 0 = none, 1 = asked for and waiting, 2 = runs. Defeat_Update waits until byte 0 is 0 (faded out) before the defeated one is gone. |
| v91 | 20394ff0 | Fighter_BeginReturn | (mind) Method 91 of the mind, coming back to life: step +2d1 = 1, hits pass through it (bit 2 of +2c0), and its figure fades in (Glow_Start 2). |
| v92 | 2039efd0 | Fighter_IsReviving | (mind) Method 92 of the mind: 1 while it comes back to life (step +2d1 is not 0). Fighter_BodyStart then gives it no ailment at all (neither that of the record nor one set for the fighter) and does not fill up its HP; Figure_FirstPicture asks too; FightEnd_CountUp waits as long as somebody is coming back. |
| v93 | 20394fb0 | Fighter_NoteTargetHit | (mind) Method 93 of the mind: notes the time of the fight (+4c) at +30c. Fighter_TakeHit calls it for the attacker when the one hit is the attacker's target. |
| v94 | 20394f60 | Fighter_HitTargetNow | (mind) Method 94 of the mind: 1 when the time noted by method 93 (+30c) is the present time of the fight (+4c), so it hit its target in this very picture. |
| v95 | 2039efe0 | Fighter_StopMotion | (mind, at once) Ends its motion and what it was doing. |
| v96 | 2039ad50 | Fighter_Walk | (mind, kind, drop action, speed) Kind may be -1. Walks. With -1 the ailment picks the kind: blaze, confuse and curse have a walk of their own. |
| v97 | 2039aaf0 | Fighter_Guard | (mind, only wish) Begins to guard or goes on with it. Has to be asked for again and again. Only wish = 1 just notes it when it would be possible (+2c5 = 2, +2c7 = 1), unless +2c6 is 1 (a guarded hit was noted): then it always begins, without glide time. Nothing while a thing is used or it dodges. |
| v98 | 2039f020 | Fighter_TakeHitNow | (mind, attacker) Fighter_TakeHit with the attack the attacker is making. |
| v99 | 2039f040 | Fighter_TakeHitOf | (mind, attacker, blow number) Fighter_TakeHit with blow n of the attacker's attack 12 (decimal); no numbers are shown. Used by script command a0. |
| v100 | 2039b110 | Fighter_Fly | (mind, side, in any case, speed, angle in radians, below 0 = up, direction) Is knocked through the air. Side: 0 falls on the back, 1 on the face, 2 or more = by the angle between his look and the direction. In any case = 1: flies also without a motion for it, and the throw starts at once. Speed 0 keeps a throw that is set or runs. Drops what he does. 0 = done, -1 = no motion, or speed 0 while he falls already. |
| v101 | 2039aec0 | Fighter_LoseHpAndFall | (mind, points) Loses HP outside of a hit, for instance by poison; when defeated by it, falls down (or plays its own motion for defeat) and drops its action. Returns 1 when that defeated it, else 0. |
| v102 | 2039f060 | Fighter_FlyAndDrop | (mind, side, glide in, hold, glide out; times in 1/60 s) Method 102 of the mind: is knocked through the air and drops what it was about to do. |
| v103 | 2039ae50 | Fighter_StandUp | (mind) Stands up again if it is lying and alive. |
| v104 | 2039f0a0 | Fighter_Flinch | (mind, motion, in any state) Flinches and drops what it was about to do. Without 1 not while it uses a thing (+302) or dodges (+308). -1 = not. |
| v105 | 2039f120 | Fighter_FlinchGuarding | (mind) Method 105 of the mind: is thrown out of its guard, motion 23 (Motion_GuardBroken). -1 = not now, while a thing (+302) or a dodge (+308) is at hand. Also script order attack with -5. |
| v106 | 2039adb0 | Fighter_HurtByBlaze | (mind) Method 106 of the mind: shows that the blaze hurts (Motion_HurtByBlaze), drops what it was about to do, and calls shout e0 if a call has been running for 60/60 second or more. -1 = not now, or while it uses a thing (+302). |
| v107 | 2039a370 | Fighter_SetSpellLevel | (mind, level) While a big spell is being prepared (+2d2 = 4): if the time so far (+2d8) is enough for this level, level +2d4 and time needed +2dc become those of this level, so that the spell goes off now. Otherwise nothing. Level 0 counts as 1. |
| v108 | 2039f190 | Fighter_Rest | (mind) Method 108 of the mind, called by the script order rest (BattleScript_Rest): begins motion 20 (decimal), wish 8, when Motion_MayBegin allows it. Returns nothing. Motion_Rest, which it calls, says 0 both when it began and when it was not allowed. |
| v109 | 2039abf0 | Fighter_WalkBy | (mind, vector) Turns to where the vector points and walks as fast as it is long, at least 0.7. With length 0 (height does not count) it does nothing. Turning needs a free fighter (method 13), the walk is asked for in any case. |
| v110 | 20399d20 | Fighter_Act | (mind, attack number, target) Lets a fighter use attack or help n; -1 = the next of the combo, -2 = the next motion of the attack while he holds somebody, -3 = volty blow (attack 10). Walks up to the target first, strikes at once without a target or for help, and during an attack only notes the wish for the next blow. 0 = begun or noted; -1 = refused, also when the combo has no further blow. Refused as well while a thing is used or a dodge runs. Slip: a plain number (not -1 or -3) while an attack runs is answered by chance, see docs/original-bugs.md. |
| v111 | 2039a620 | Fighter_BigSpell | (mind, level, on whom) Begins the big spell, attack 14 (decimal). The highest level depends on LUK (from 71: 2, from 161: 3; table 3f3468); level 0 = one by chance up to it, a higher one is lowered. Walks up first (+2d2 = 1) when there is a target, the spell is not for himself only and no link forbids it, else prepares at once (2). 0 = begun, -1 = busy, or a link or an ailment forbids it. |
| v112 | 2039a3f0 | Fighter_Miracle | (mind, attack number) Method 112 of the mind, script order attack with -3: puts attack n of its set in the place of the big spell (14 decimal) and prepares it like one (+2d2 = 2, +2d3 = 1), 120 less its value +e long. -1 = already busy, the pause after the last miracle (+2e4) still runs, or an ailment lets it attack no more and n is an attack. |
| v113 | 2039a8b0 | Fighter_UseItem | (mind, item, way, target) Begins to use an item. Way 4 = "target" is person and copy of somebody who is not in the fight, otherwise it is a fighter. Only while it stands or walks. Reports nothing when it refuses. With way 3 and a thing whose kind of use (bits 3 to 5 of +15 in the item table) is 3 or 5 and whose effect (+6, lower 12 bits) is not 7b (hex), used on somebody else, it first turns to him (step 1), otherwise it begins with step 2. |
| v114 | 2039aa70 | Fighter_BeginDodge | (mind) Method 114 of the mind: begins to dodge. Only when no attack or thing is at hand and wish 6 is allowed: drops the action, turns to the target, then motion 10 (decimal) plays, during which hits pass through. By cross twice, script order 2009 and links. |
| v115 | 20396c90 | Fighter_MotionChanged | (mind, old wish, next wish) Called when its motion changes: for a first attack after walking up or turning (begun in step 2 of Fighter_MindUpdate, behind Motion_UpdateFight) in the mind of the next round, when the motion has already begun; for a first attack that begins at once (Fighter_Act without target, on himself, no blow or shot, or +2c8 = 2) in the mind of the same round, BEFORE the motion begins (motions come in the next round); in a combo in the same round, when the motion has begun. Counts the attacks of a combo and clears everything about them when the combo ends, then Fighter_DeathHits. A volty blow (+29d) costs its gauge here: 10, lowered by effect 112 in percent and rounded up. The wishes are the numbers of Motion_MayBegin, 4 = attack. |

## The ailments

Each ailment is an object at body + 98 with a class of its own. They share their methods (4 begin, 3 end, 12 update, 13 pause, 14 hide, 15 resume); what one does stands in its update.

| ailment | figure | update | what it does |
|---|---|---|---|
| 1 paralyze | fa3 | 203b4c20 | Paralyze_Update: (ailment) Figure fa3 and sound; when the figure's opening motion is over, the fighter's meshes get the alpha setting of script command 2c (28abb0). The motion is not touched here. |
| 2 confuse | fa4 | 203b4690 | Confuse_Update: (ailment) Figure fa4. One led by a script gets a random target out of everybody, friends too. This happens once, when the opening motion is over; with nobody else there it has no target. |
| 3 freeze | fa5 | 203b3a10 | Freeze_Update: (ailment) Figure fa5 (hex), whose face turns once towards the camera; when its first motion is over the fighter stands still (Ailment_HoldStill). |
| 4 blaze | fa6 | 203b3440 | Blaze_Update: (ailment) Figure fa6. Every second 1 % of the most HP, rounded up, is lost; every 3 seconds the fighter shows that it hurts, but only while it stands, walks, is about to attack or walks up to use a big spell or miracle. Not while the battle is halted. |
| 5 petrify | fa7 | 203b2ef0 | Petrify_Update: (ailment) Figure fa7; the fighter turns to stone and stands still. Those following it stop. The followers stop at once, the fighter itself when the first motion of the figure is over. |
| 6 poison | fa8 | 203b26d0 | Poison_Update: (poison) Figure fa8. Every 3 seconds (180/60) HP are lost (Poison_Damage), not while the battle is halted. |
| 7 bind | fa9 | 203b2420 | Bind_Update: (ailment) Figure fa9; when its first motion is over the fighter stands still (Ailment_HoldStill). |
| 8 blind | faa | 203b1d00 | Blind_Update: (ailment) Figure faa (hex), each picture put 100 before the face towards the camera. For the fighter the player leads the picture also turns into a mosaic of blocks of 8 points (BlindMosaic). |
| 9 curse | fab | 203b10c0 | Curse_Update: (ailment) Figure fab above the fighter; nothing else happens here, what a curse forbids stands in the tables by ailment. |

60 pictures are a second. The losses by blaze and poison are read from the code and were not watched in a fight yet. How likely an ailment is to take hold: `Ailment_Works` (20387d00).

## Lists of fighters

The game picks fighters with a list on the stack: up to 196 of them, the one who asks at +310, how many at +314, "turn the next filters round" at +318. It is filled once and then goes through filters.

| address | name | what it does |
|---|---|---|
| 20390da0 | Fighters_Remove | (list, place, actor stays) Takes a fighter out of the fight: nobody aims at it any more, its calls end, its reward is counted, the number of fallen of its side (+330) goes up unless it is -1 or the side is f, and it is freed. Nothing when the place is empty. |
| 20390f10 | Fighters_RemoveFighter | (fighters, fighter, actor stays) Finds the place of the fighter's actor among the 196 and takes him out of the fight (Fighters_Remove). Nothing without an actor. |
| 20390f60 | Fighters_Add | (fighters, entry, optional actor) Makes a fighter and sets it up (Fighter_Init). Takes out who stood at the place of its actor and puts it there (+20 + 4 * index). Returns the fighter, 0 = failed. |
| 203b6360 | Fighters_All | (list) Fills a list with everybody who has a part of kind 12; the number goes to +314. The filters call it by themselves. |
| 203b63e0 | Fighters_RemoveOwn | (list) Takes out the one who asks, or who shot when a missile asks, and all missiles and helpers that belong to it. |
| 203b6470 | Fighters_RandomCompanion | (list) A fighter by chance out of Jack's side, only people (number below 2000) and not the one the player leads; 0 if there is none. Leaves +318 of the list on 1. Used by Fighter_MotionChanged. |
| 203b64e0 | Fighters_ForConfused | (list) Whom a confused fighter may aim at: everybody ready, alive, that can be aimed at (Fighter_CanBeTarget), not holding somebody, not itself. Friends too. |
| 203b6570 | Fighters_KeepAimable | (list) Who asks: +310 of the list. Whom the player and the Guard Link can take as target: those who take part (step 4), of other sides, alive, not holding somebody, and one can aim at them. |
| 203b65f0 | Fighters_KeepNear | (list, height counts, distance) Keeps those nearer than that to the one who asks (+310); 0 when nobody asks. |
| 203b6640 | Fighters_KeepOrder | (list, order) Keeps those with this order at hand or waiting; 0 = those without any. Returns the first one left, 0 = none. |
| 203b6660 | Fighters_KeepBit12 | (list) Keeps those with bit 5 of the byte +12 of the fighter. Fight_SetUpEnemies and Fight_SetUpParty call it turned round (+318 = 1): those without the bit. Returns the first one left, 0 = none. |
| 203b6680 | Fighters_KeepStep | (list, from, to) Keeps those whose Fighter_ReadyStep lies in between. to = ff means exactly the step "from": 4, ff = only those who take part (step 4). |
| 203b66c0 | Fighters_KeepBrain | (list, kind) Keeps those led in this way: 101 the pad, 102 a script, 103 fleeing, 104 member of a link. Returns the first one left, 0 = none. |
| 203b66e0 | Fighters_KeepTouchedBySwing | (list, own shapes, their shapes, who) Keeps those whose body touches a striking part of the asker's figure. The bits choose the shapes. Used by Touch_HitAll. |
| 203b6800 | Fighters_KeepTouchedByMissile | (list, own shapes, their shapes, who) Keeps those whose body the asker's missile touches; the bits choose the shapes. No striking shapes = the list is emptied. Returns the first one left. Who may be 0 (the asker). |
| 203b6930 | Fighters_KeepState | (list, state) Keeps those who are doing this (Fighter_State). Returns the first one left, 0 = none. |
| 203b6950 | Fighters_KeepTargets | (list) Keeps those one can aim at (Fighter_CanBeTarget). Returns the first one left, 0 = none. |
| 203b6970 | Fighters_KeepLinked | (list) Keeps those who are in a link (method 35 of the mind, byte +2cc). Scripts use it for "the others of my link". Returns the first one left, 0 = none. |
| 203b6990 | Fighters_KeepCommanding | (list) Keeps those who are giving a command. Returns the first one left, 0 = none. |
| 203b69b0 | Fighters_KeepOnGround | (list) Keeps those whose body is held by the ground (value 2 of +4 of the body of the actor). Touch_HitAll and MissileTouch_HitAll use it for attacks with bit 5 in their data. Returns the first one left, 0 = none. |
| 203b69d0 | Fighters_KeepTimeMarked | (list) Keeps those whose script has noted a time with mark_time (method 19 of the brain is not below 0). Returns the first one left, 0 = none. |
| 203b69f0 | Fighters_KeepHolding | (list) Keeps those who hold somebody. Returns the first one left, 0 = none. |
| 203b6a10 | Fighters_KeepPersonCaToE7 | (list) Keeps the persons with numbers ca to e7 (hex). Fighter_CommandWorks uses it for command 1b (hex). Returns the first one left, 0 = none. |
| 203b6a30 | Fighters_KeepPlayer | (list) Keeps in a list only the fighter the player leads. Returns the first one left, 0 = none. |
| 203b6a50 | Fighters_KeepPeople | (list) Keeps in a list only those with a person number below 2000, the opposite of Fighters_KeepNonPeople. |
| 203b6a90 | Fighters_KeepNonPeople | (list) Keeps in a list only those with a person number of 2000 and more. Returns the first one left, 0 = none. |
| 203b6ab0 | Fighters_KeepHpBelow | (list, share, equal counts too) Keeps those with less health than this share, 0 to 1. |
| 203b6ae0 | Fighters_KeepAliveOrPlayer | (list) Keeps those who are alive, and the leader's own fighter even when it is not. Used by Fight_CountUp. Returns the first one left, 0 = none. |
| 203b6b00 | Fighters_KeepAlive | (list) Keeps only those whose HP are not 0 (method 27 of the body). With +318 of the list on 1 it keeps the fallen ones instead. Returns the first one left, 0 = none. |
| 203b6b20 | Fighters_KeepParty | (list) Keeps those with a place in the party (+ac is not -1). Returns the first one left, 0 = none. |
| 203b6b40 | Fighters_KeepFromList | (list) Keeps those who came with the list of the fight (bit 0 of +ae); helpers and missiles do not have it. Returns the first one left, 0 = none. |
| 203b6b60 | Fighters_KeepLeaders | (list) Keeps in a list only the leaders of groups (upper half of byte +10). With +318 = 1 everybody else, as in all these filters. Returns the first one left, 0 = none. |
| 203b6b80 | Fighters_KeepAiling | (list, bits) Keeps those with one of these ailments: bit 0 = ailment 1; 200 = the defeated, 3ff = any. Returns the first one left, 0 = none. |
| 203b6ba0 | Fighters_KeepAimingAt | (list) Keeps those whose target is the one who asks (+310 of the list). Returns the first one left, 0 = none. |
| 203b6bd0 | Fighters_KeepOtherSides | (list, side; -1 = that of the one who asks) Keeps those of all other sides: the enemies. With -1: one of side f gets everybody but itself, nobody asking (+310 = 0) = an empty list. Returns the first one left or 0. |
| 203b6c60 | Fighters_OfSide | (list, side) All fighters of a side, 0 = Jack's. -1 = the side of the one who asks (+310) without itself, -2 = the same with itself; one of side f gets only itself, nobody asking = an empty list. |
| 203b6cf0 | Fighters_KeepModelKind | (list, n) Keeps those whose actor has this kind of model (byte +8 of the actor). Asked only by the search of the battle scripts, condition 24 (decimal). Returns the first one left, 0 = none. |
| 203b6d10 | Fighters_FindActor | (list, actor) The fighter of that actor; with +318 = 1 takes it out instead. |
| 203b6dc0 | Fighters_FindPerson | (list, person, copy) The first fighter with that person number and copy, below 0 = any; 0 = none. Placeholders (26ac and so on) are turned into persons first. |
| 203b6e20 | Fighters_KeepPersonCopy | (list, person + copy * 10000 hex) Keeps that person in exactly that copy. Used by Brain_ReadFighter. Returns the first one left, 0 = none. |
| 203b6e40 | Fighters_KeepOne | (list, fighter) Keeps only that one, with +318 = 1 everybody else. Returns the first one left, 0 = none. |
| 203b6e60 | Fighters_SortPerson | (list) Sorts by person number. Lowest number first, with +318 of the list on 1 highest first. Returns the first of the list, 0 = empty. |
| 203b6e90 | Fighters_SortTimeMarked | (list) Sorts by the time noted with mark_time, latest first; with +318 of the list on 1 the other way round. Returns the first of the list, 0 = empty. |
| 203b6ec0 | Fighters_SortAilment | (list) Sorts by how bad the ailment is (table 3f3618). Worst first, with +318 of the list on 1 the other way round. Returns the first of the list, 0 = empty. |
| 203b6ef0 | Fighters_SortDefence | (list) Sorts by the defence value, highest first; lowest first when +318 is 1. Returns the first of the list, 0 = empty. |
| 203b6f20 | Fighters_SortHp | (list) Sorts by HP, lowest first; most first when +318 is 1. Returns the first of the list, 0 = empty. |
| 203b6f50 | Fighters_SortHpShare | (list) Sorts by HP in percent, lowest first. With +318 of the list on 1 highest first. Returns the first of the list, 0 = empty. |
| 203b6f80 | Fighters_SortNear | (list) Sorts by distance to the one who asks, nearest first (+318 = 1: the other way round, as in all these). |
| 203b6fd0 | Fighters_Shuffle | (list) Brings the fighters of the list (count +314) into a random order; returns the first, 0 if it is empty. |
| 203b7060 | Fighters_RemoveOwnFilter | (list, owner) Pass over the list for Fighters_RemoveOwn: takes out the owner and whatever belongs to it. +318 = 1 turns the question round. |
| 203b7170 | Fighters_KeepNearFilter | (list, limits) Limits: fighter, distance squared, 1 = height counts. Keeps those nearer than that, with +318 = 1 all others. Returns the first one left, 0 = none. |
| 203b7310 | Fighters_KeepOrderFilter | (list, order) Pass for Fighters_KeepOrder: compares the number (+14) of the lasting or timed order in the fighter's body; 0 = neither is there. |
| 203b7490 | Fighters_KeepBit12Filter | (list, test) Pass for Fighters_KeepBit12: keeps those with bit 5 of the byte at +12 set. +318 = 1 turns the question round. |
| 203b7540 | Fighters_KeepStepFilter | (list, range) Range: from, to. Pass for Fighters_KeepStep, its only caller: keeps those whose Fighter_ReadyStep is from "from" to "to", with +318 = 1 the others; fills the list with all first (+314 = -1). The other filters are built the same way. |
| 203b7650 | Fighters_KeepBrainFilter | (list, kind) Pass for Fighters_KeepBrain: the first digit of the kind picks one of the parts (1 = brain, +28), whose kind (+10) must be this one. |
| 203b7740 | Fighters_KeepTouchedBySwingFilter | (list, settings) Pass for Fighters_KeepTouchedBySwing: tests the striking parts against each body, with the shapes chosen by the bits; who is touched must also lie within half the angle of the touch (Touch_Angle) to either side of where the striker looks. |
| 203b7b40 | Fighters_KeepTouchedByMissileFilter | (list, settings) Pass for Fighters_KeepTouchedByMissile: tests the missile's shapes against each body. |
| 203b7d00 | Fighters_KeepStateFilter | (list, state) Pass for Fighters_KeepState: compares method 12 of the fighter's mind. +318 = 1 keeps all others. |
| 203b7df0 | Fighters_KeepTargetsFilter | (list, test) Pass for Fighters_KeepTargets: asks method 15 of the fighter's body. |
| 203b7ed0 | Fighters_KeepLinkedFilter | (list, test) Pass for Fighters_KeepLinked: keeps those who are in a link (method 35 of the mind, its byte +2cc). |
| 203b7fb0 | Fighters_KeepCommandingFilter | (list, test) Pass for Fighters_KeepCommanding: asks method 77 of the mind. |
| 203b8090 | Fighters_KeepOnGroundFilter | (list, test) Pass for Fighters_KeepOnGround: keeps those whose body is held by the ground (value 2 in +4 of the actor's part 44); without that part not. |
| 203b8190 | Fighters_KeepTimeMarkedFilter | (list, test) Pass for Fighters_KeepTimeMarked: keeps those whose brain gives a number of 0 or more in method 19: the time their script noted with mark_time (2028). All other brains give -1. |
| 203b8290 | Fighters_KeepHoldingFilter | (list, test) Pass for Fighters_KeepHolding: asks method 60 of the mind. |
| 203b8370 | Fighters_KeepPersonCaToE7Filter | (list, test) Pass for Fighters_KeepPersonCaToE7: keeps the person numbers ca to e7 (hex). |
| 203b8440 | Fighters_KeepPlayerFilter | (list, test) Pass for Fighters_KeepPlayer: the leader's person number from the save data (+830), copy 0. |
| 203b8520 | Fighters_KeepNonPeopleFilter | (list, test) Pass for Fighters_KeepNonPeople: person numbers of 2000 (decimal) and more. |
| 203b85d0 | Fighters_KeepHpBelowFilter | (list, settings) Pass for Fighters_KeepHpBelow: keeps those with less health than the given share, with +4 of the settings = 1 also those with exactly that share. |
| 203b8720 | Fighters_KeepAliveOrFilter | (list, test) Pass for Fighters_KeepAliveOrPlayer. The second condition: it is the person the player leads (save data +830). |
| 203b8870 | Fighters_KeepAliveFilter | (list, test) Pass for Fighters_KeepAlive. +318 = 1 keeps the fallen. |
| 203b8950 | Fighters_KeepPartyFilter | (list, test) Pass for Fighters_KeepParty: +ac of the fighter is not -1. |
| 203b8a00 | Fighters_KeepFromListFilter | (list, test) Pass for Fighters_KeepFromList: keeps those who came with the list of the fight (bit 0 of the byte at +ae). |
| 203b8ab0 | Fighters_KeepLeadersFilter | (list, test) Pass for Fighters_KeepLeaders: tests the upper half of the byte at +10. |
| 203b8b60 | Fighters_KeepAilingFilter | (list, bits) Pass for Fighters_KeepAiling: tests each fighter's ailment against the bits. |
| 203b8c90 | Fighters_KeepAimingAtFilter | (list, fighter) Pass for Fighters_KeepAimingAt: compares the fighter's target. |
| 203b8d90 | Fighters_KeepOtherSidesFilter | (list, side) Pass for Fighters_KeepOtherSides: keeps those whose side is another one. |
| 203b8e50 | Fighters_OfSideFilter | (list, test) Pass for Fighters_OfSide: keeps those of the side, but not the given fighter. |
| 203b8f40 | Fighters_KeepModelKindFilter | (list, n) Pass for Fighters_KeepModelKind: compares byte +8 of the actor. |
| 203b8ff0 | Fighters_FindActorFilter | (list, actor) Pass for Fighters_FindActor. Like all these passes it returns the first entry that is left, or 0. |
| 203b90b0 | Fighters_FindPersonFilter | (list, test) Pass for Fighters_FindPerson: a negative number fits everybody. |
| 203b91d0 | Fighters_KeepPersonCopyFilter | (list, code) Pass for Fighters_KeepPersonCopy: person and copy in one word, the copy in the upper half. |
| 203b92b0 | Fighters_KeepOneFilter | (list, fighter) Pass for Fighters_KeepOne. |
| 203b9370 | Fighters_SortNearStart | (list, place, usual order) Starts the sort by distance to the place given (203baaf0). Returns the first of the list, 0 = empty. Only a list that is already filled is sorted. |
| 203b93f0 | Fighters_SortHpShareStart | (list, -, usual order) Starts the sort by HP in percent (203ba7a0). Only a list that is already filled is sorted. Returns the first of the list, 0 = empty. |
| 203b9480 | Fighters_SortHpStart | (list, -, usual order) Starts the sort by HP (203ba4b0). Only a list that is already filled is sorted. Returns the first of the list, 0 = empty. |
| 203b9510 | Fighters_SortDefenceStart | (list, -, usual order) Starts the sort by defence (203ba1c0). Only a list that is already filled is sorted. Returns the first of the list, 0 = empty. |
| 203b95a0 | Fighters_SortAilmentStart | (list, -, usual order) Starts the sort by ailment (203b9e10). Only a list that is already filled is sorted. Returns the first of the list, 0 = empty. |
| 203b9630 | Fighters_SortBrainTimeStart | (list, -, usual order) Starts the sort by the time the brain gives in method 19, noted with mark_time (203b9950). Only a list that is already filled is sorted. Returns the first of the list, 0 = empty. |
| 203b96c0 | Fighters_SortPersonStart | (list, -, usual order) Starts the sort by person number (203b9750). Only a list that is already filled is sorted. Returns the first of the list, 0 = empty. |
| 203b9750 | Fighters_SortPersonRange | (list, from, to, comparison) Quicksort that calls itself: lowest person number first; +318 = 1 turns the order round. |
| 203b9950 | Fighters_SortBrainTimeRange | (list, from, to, ..) Quicksort over method 19 of the brain, the time noted by the script order mark_time: the largest (latest) first, a negative number counts as endless. With +318 of the list on 1 the other way round. |
| 203b9e10 | Fighters_SortAilmentRange | (list, from, to, ..) Quicksort that calls itself: the ailment with the highest value in the table 3f3618 comes first. |
| 203ba1c0 | Fighters_SortDefenceRange | (list, from, to, comparison) Quicksort that calls itself over the defence value: the highest comes first; +318 = 1 turns the order round. |
| 203ba4b0 | Fighters_SortHpRange | (list, from, to, comparison) Quicksort that calls itself over HP: the lowest comes first; +318 = 1 turns the order round. |
| 203ba7a0 | Fighters_SortHpShareRange | (list, from, to, order: +4 = 1 lowest first) Quicksort that calls itself: lowest share of health first; +4 of the order = 0 turns it round (Fighters_SortHpShare sets that from +318 of the list). |
| 203baaf0 | Fighters_SortNearRange | (list, from, to, comparison) Quicksort that calls itself: nearest to the one who asks first; +318 = 1 turns the order round. |
| 203d58e0 | Fighters_KeepAble | (list, 1 = and not lying or holding somebody) Keeps those one can fight: ready, may be aimed at, not defeated. |
