# Mistakes of the original, and what the port does with them

A list to choose from, nothing more: nothing was changed for it. Each line says **what a player sees**, then what is wrong and where the port has it. All of it was found by reading the code of the original; hardly anything was tried in the running game, so how often it is met is mostly not known.
The full list, with what breaks only on a computer, what differs from what was meant without anybody seeing it, and what has no effect at all, is `docs/original-bugs.md` of radiata-decomp. Things of the port itself that are wrong stand in [known-faults.md](known-faults.md), points under way in differences.md (work notes, not in this repository).

## The port does the same

### In a fight

* **Enemies do not mind being surrounded.** 15 of the 109 fight scripts have a way of their own for "hit while three enemies stand close", and 19 ask for a hit from behind. Neither ever comes true (`BattleScript_UpdateWatches`; `brain.gd`, W_BEHIND and W_CLOSE).
* **A companion picks a helper who cannot cure the ailment, or passes over one who can.** The number of the ailment is taken for a set of bits (`BattleScript_Search`, search 20; `brain.gd`).
* **Companions never think of a link by themselves when their script asks whether any is possible.** On Jack's side the answer is always no (`Fighter_CanLink`; `links.gd`, `can`).
* **A command that has become cheaper by an ability or ornament still needs the full price in the gauge**; only the lower one is taken (`Fighter_StartCommand`; `orders.gd`, `start`). It may have been meant so.
* **"Bad Carrier" helps the one who is hit, not the attacker:** with it his own ailment goes over to who strikes him; the text says the opposite (effect 74; `fighter.gd`, `_take`).
* **In a Wide Link an attack now and then sends no wave.** The missiles of the wrong one are counted (`LinkWide_Update`; `links.gd`).
* **After somebody was defeated just before his volty attack began, nobody else can begin one in this fight, and no link gets its sign.** His wish is never taken back. The one difference: here the player himself does not have to wait for it (`fight.gd`, `_links.md`).
* **Eight friends do not walk off with certain ailments once they stand:** Rynka, Rocky, Felix, Claudia, Natalie, Grigory, Dyvad and JJ. Their movements lack the first step, and it is refused in every round (`Player_Queue`; `ill_walk.gd`). In the original one never leads them, here one can.
* **Fighters sink a little into the end of a wall and leap out again, stand in each other after a push, or flip between two places in a corner** (`Fight_SlideOnce`, `Body_StepFight`; `battle-plan.md`).
* **About 3 of 100 hits of one box on another that just touch are missed.** One of nine directions is worked out with the wrong row (`_boxes.md`).
* **An enemy who is hit while he has no defence at all gets a full volty gauge at once.** A number is divided by his defence, 0 (`volty.gd`, `earn`; `_volty.md`).
* **The camera that turns by itself hardly gets faster between 50 and 120 degrees, then jumps to one and a half times the speed** (`BattleCamera_Input`; `fight_camera.gd`, `_home`).
* **The card of the Analysis Ball writes "Petrity".**
* **Scripts of a fight go on while the fighter falls or lies** (`BattleScript_Update`; `brain.gd`, `think`). They stop only when he is defeated.

### Things and menus

* **SELECT always puts the things into the same order.** The page works out which order comes next, and the sorting does not look at it (`MenuItemList_Sort`; `more.gd`, `sort`).
* **A thing won that finds no room when it is exchanged is lost, and one's own then stands in both lists.** Only with a thing of the story whose ten places are full, or with a kind one already carries (`ResultPage_StepDiscard`; `exchange_page.gd`, `_exchange`).
* **What goes above 99 of a kind out of a chest is lost without a word** (`GotSwap_GiveLine`; `people.gd`, `_give_next`).
* **The window "received" shows the same thing on two lines** instead of adding it up (`GotWindow_AddThing`; `people.gd`, `_note_got`).
* **Taking single things away can fail for things that are worn:** each one that is passed over counts as taken (`Items_Add`; `bag.gd`).
* **With a discount and a full bag the shop can say "not enough money" where "no room" is meant.** Money is asked by the full price (`ShopList_Button`; [known-faults.md](known-faults.md)).
* **After a change of weapon on the Status page more attacks of the combo go than necessary.** One that is thrown out still counts for those behind it (`MenuStatus_CheckMoves`; `combo.gd`).
* **With an ornament on trial in the shop, attack and defence stand there without what one wears** (`Items_WornValue`; `look_shop.gd`).
* **The box "Volty Attacks" leaves like that of the equipment,** though it has a movement of its own (`MenuStatusVolty_Leave`; `_fmenu.md`).
* **"Joins your party!" stands 4 dots too far right** (`PartyPlate_Centre`; `plate.gd`).
* **After a change of floor on the map one of the four marks of a goal stays as it was,** the one of the place Jack should go back to (`MenuMap_ShowFloor`; `look_map.gd`, `_paint`).
* **The page "for whom" of a thrown thing begins at the enemy with his card a little to the wrong side, and all cards go too far when the hand leaves it for the first time** (`MenuItemWhom_Listen`, `MenuItemWhom_Moved`; `look_whom.gd`, `_make_room`).
* **The two texts of the notes about a new friend and a learned command stand 4 dots too far right** (`FriendNote_Centre`, `MenuLearned_Write`; `plate.gd`, `look_whom.gd`).

### Seen and heard

* **A head stops a little short of what it looks at, and holds still while that keeps moving** (`Head_Update`; `face.gd`).
* **When two mages prepare a spell and one stops, the hum of the other ends too** (`_faces.md`).
* **A long voice after four short ones ends them all and is not heard itself** (`DiscVoice_SendStep`; `sound.gd`, `_make_place`).
* **Beyond 50 m a sound comes by its echo only** (a number with the wrong sign; `sound.gd`).
* **Particles, small things:** the chance of a colour takes the opacity for its number, sparks never come from the last piece of a figure, and what is born of a particle does not get its colour (`mark_sparks.gd`, `particles.gd`).
* **Movements that go on behind their last key do so with the slope of the first** (`track.gd`).
* **When music changes, the old piece falls to half its volume at once and fades from there** (`Sound_Update`; `sound.gd`).
* **At the end of a glide the walking speed can jump:** what it should reach is asked at the wrong moment of the new movement (`Player_Next`; `moves.gd`, `begin`).
* **Eyes reach their goal sideways in half the time they need up and down** (`Eyes_MoveTo`; `face.gd`, `_move_eyes`).
* **People who are late never run.** The scripts ask 793 times whether somebody is in a hurry, and the answer is always no (`ActorValue_InHurry`; `people.gd`, `value`).
* **Glass, hair and water of ONE mesh that overlap are not drawn from far to near** (`Mesh_SortPieces`). Here nobody sorts the pieces of a mesh either; whether they come in the same order was not looked at. Whole parts of a room are sorted, there and here (`room_order.gd`).
* **A name shown as "???" would keep the strip of the real name's width** (`TextWindow_TextMade`). The strip only grows for names wider than 196 columns ("Heavy Guardsman" at 223 is one); here it never grows, so nothing of it is to be seen (`speech.gd`, `_look_of`).

## Here it is otherwise

* **After a practice fight the partner may like Jack much more or much less than before.** His liking is put aside in one byte: 300 comes back as 44, -10 as 246 (`Stats_KeepPerson`). Here it stays what it was.
* **The camera begins to turn half round when a held enemy stands very close before a combo's last blows** (`BattleCamera_TowardsEnemy`). Here the angle counts from the fighter (`_fights.md`, 808).
* **After a combo the camera may look 15 to 120 cm before whoever is led next** (`PadBrain_EndLead`; `_fights.md`, 818).
* **A thing moved in the box is lost when it finds no room there** (`Box_MoveOne`; its page asks before, so it should not come to that). Here nothing changes hands (`goods.gd`).
* **On the page of results "NEXT" goes down for a defeated companion as well, who gets nothing** (`ResultPeople_GiveExperience`).
* **A companion brought back by Celestial Nectar counts his extra dagols and experience twice** (`Fighter_Setup`). Here once.
* **A combo too dear for a weapon put on in the shop stays until the Status page is opened.** Here it is cut at once (`days.gd`; differences.md, 275).
* **Choosing a place in a link does not go round at the ends,** the only list that does not (`MenuLinkShape_FillMenu`). Here it does.
* **Kicking somebody now and then shows no flash and makes no sound,** when a person whose number ends in the same hexadecimal digit was kicked just before (`Kick_Show`). Here there is one flash for everybody: none and no sound within 10 rounds of the last, which is before the next kick can meet anything (`people.gd`, `strike`).
* **A creature speaks with the voice of another, or not at all** (`Fight_LoadEnemies`, places 4 and 5 of the sound sets). Here every person's voices have a place of their own (`fight_show.gd`, `_take_voices`).
* **The hand can be moved while a command, or a thing that is worn, is shown large** (`MenuStatusCommands_Pressed`, `MenuWornList_Pressed`). Here the large view closes with any button (`big_page.gd`).
* **With exactly eight skills L2 and R2 may work twice** (`MenuAbilityList_FillMenu`). Here once (`page.gd`, `turn`).
* **The card of the fifth in the party counts what he wears twice** (`PartyList_ShowPerson`). Here once, as for all others (`party_page.gd`, `_moved`).
* **In a fight, those behind somebody who does not take part get no card when a thing is used** (`MenuItemWhom_Build`). Here everybody who takes part has one (`whom_page.gd`, `open`).
