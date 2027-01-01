# Shops: who sells what, for how much, and how it changes

    python tools/py/shops.py ISO                  # all shops at the start of the game
    python tools/py/shops.py ISO 112              # one shopkeeper through the story
    python tools/py/shops.py ISO -item "steel"    # who sells it, and from when
    python tools/py/shops.py ISO -items           # the table of all things as CSV

**A shop has no list of goods. It sells what the shopkeeper carries.** Every person of the game has a record with 10 + 100 places for things ([save-data.md](save-data.md)).
The window shows those of the seller that are neither worn nor marked as "not for sale". So stock is story data: scripts put things into shopkeepers' pockets. That is the rule for buying; a thing he carries in several places is one line there, and the number behind it is how many the leader has. **When the player sells**, the list shows everything of his with bit 0 of +16 (can be sold), marked things as well; worn things are in it, but dark, and cannot be chosen. Each place of the bag is a line of its own then, and the number is how many lie there. Both lists go through the 10 places for story things (bit 0 of +15) first, then the 100 for all other things.

## Where the goods come from

| when | scene, script | what |
|---|---|---|
| New Game (`NewGame_Start`, 10382de0) | 800, script 2 | hands out **everything 246 people own**, worn things as well; Jack's money = 100. The start records (file 18) hold values and names only |
| never in the finished game | 800, script 8 | would give 9 of the 28 shops new goods (112, 115, 116, 124, 130, 165, 195, 212, 214). Nothing starts it: 508, script 7 goes on as script 8 of 508, not of 800 |
| the night Ridley comes to Jack's door and the player picks a side | 516, script 4 | **the one great change of stock**, on both sides: 112, 115, 116, 124, 130, 165, 195, 212 and 214 lose and get the goods meant for 800, script 8 (that step never ran, so this is the first time they appear), 131, 165, 195 and 304 get more. Warc, Camuse, Lunbar and Vladimir lose all they sold before |
| never | 807, script 9 | new goods for 17 shops, among them weapons whose names are still Japanese. No script on the disc starts it. Left over |

The commands ([story-scripts.md](story-scripts.md)): `own /1 112` = what follows is for person 112; `self items V` gives, low half of V = the thing, high half = how many;
`/2` takes away; `/20 V 1` gives it marked "not for sale"; `self wear /2 V` puts it on.
A thing in a pocket is 4 bytes: number (2), how many (1), bits (1): bit 0 worn, bits 1-2 a mark (the scripts set 1). A marked thing is not for sale, **and marked things are the only ones a person can leave behind when beaten** ([rewards.md](rewards.md)).

Bit 7 of the bits: the place of a worn ornament, 0 = first, 1 = second.
One pile holds at most 99, a bag has 100 places (each weapon, armour or ornament takes one of its own, also when it is the same thing), and 10 more for things of the story.

**Putting on** (page Status): one weapon, one armour, two ornaments. Only the equipment of the leader can be changed; companions keep what they wear. The list shows everything of that kind in the bag, nothing asks whether it suits him. First the effect of the old thing ends, then the new one is marked as worn and its effect begins. More HP at most does not fill the health; when it goes away again, HP above the new limit are cut. Jack's armour also changes his whole figure. Each ornament has a line of its own on the page, and the new one replaces the one on the line that was opened, also when the other line is the older one. X on a thing that is worn already only gives the sound for "no" and the list stays open; any other X closes the list. X does nothing while a file of any figure is still loading. In the shop only weapon and armour can be put on, and of several unworn pieces of the same thing the last in the bag is taken.

Nothing else restocks a shop, with one exception: when Gabe (212) gets the fifty Panic Powder he keeps one that is not marked, and sells it from then on. **After the choice of sides only the shops of Jack's own side stay:** 112 to 136, 295, 299 and 304 on the human side, 165 to 224 on the nonhuman side; the others get no plan for the day any more. **Buying takes nothing away from the seller** (`Shop_Trade`, 2fa510), what one sells is gone, and the shopkeeper gets no money.

### What can be missed for good

Read from the scripts, the door records and the floors, not played. Left out: what is also found, given, sold, left by creatures or carried by people later on the same side. "Lost" means: also after the end of the game.

**Before scene 502.10 (the knights reach the guard of the Forest Metropolis), if you will side with the humans**

- Glory Axe, chest in the Anteroom of Fort Helencia (130). It has no other source. Humans never get in again; the nonhumans live there later.

**Before scene 506.17 (the third examiner of the guild), if you will side with the nonhumans.** From then on the castle is shut to them for good.

- Ridley's Theme (ab), Ganz's Theme (b5), Strength Berry (1b1, reached through the Big Tower 86), Mystery Berry (c3). Knight Edge (d1) also lies in 13a.

**Before scene 512.1 (the invitation), both sides**

- Nocturne's letter (432): guild job 10 must be done and the story begun between 561.8 and 512.1. Gerald, Nocturne and Elwen can be won in no other way; Joaquel and Elmo can also be won after 512.1 without it.
- The Vault Room (30c) opens only while Jack stands guard for Joaquel (30b), before Joaquel is a friend: Evasion Berry, Luck Berry, Analysis Ball (likely, not tried).

**Before the Stone of Miracles is handed over (408.4), both sides**

- Guild jobs 14 and then 12. Both are withdrawn for good. Humans then also lose the closed half of the Dwarf Tunnel (1be to 1c8: Cleansing Stone, Sage).
- Shopping at Vladimir and Yevgeni: Earth Valley is shut from 514.3 until after the choice. Vladimir is the only one to sell the Aqua Blade.
- Guild job 15 goes earlier still, with 513.3.

**Before you choose a side (516), whichever you take**

- Sold only until then: Aqua Blade, Air Blade, Iron Sword, Heat Saber, Venom Sword, Iron Axe, Earth Chopper, Iron Spear, Water Pike, Leather Armor, Sharkskin, Iron Breastplate.
- Guild job 2 (without it job 3 is never offered, and Dwight, Grant, Elena, Adina, Tony, Kain and Nyx can never be won) and guild job 17 (from 515.7 on).

**Before you choose the humans**

- Forest Metropolis: the record Elf Region (10b), two Life Berries (106, 107), Evasion Berry (10f). Elf Region: Luck Berry and Aqua Spear (fa).
- Magic Mirror, won from Gruel (122). Toadstool Lance, from Goo (7a) for an Empty Bottle, or won from Doppio, Bosso or Polpo.
- Sold only until then: Phantom Edge, Aqua Chopper, Knight Spear, Wind Garb (Goo sells them to a friend, but is gone on this side), the records of Donkey (79), five books of Marco (128: Mimicry, Remedy, Schisms, Earth, Freedom).

**Before you choose the nonhumans.** The whole city is shut for good, sewer and theater included.

- Leprechaun (1a5) and Feather Earring (19a, only if you own none) in the Path of the Spider: no other source.
- Jack's Theme (2f2); Martinez wants a human record, and there is none to be had later. Strength Berry (205), Life Berry (215), Luck Berry (1f8), 1000 dagols (2e8).
- Goblin Cemetery (gate in 14c): Umbrella, Recruitment Suit, 3000 dagols (15c), Life Berry (156), Herb Extract MAX (158). Do guild job 4, or later Marco's errand (below). On the human side job 4 stays open.
- Guild jobs 1, 3, 4, 10 and 18.
- Payapaya Dance, won or stolen from Pinky (302, 32d, 324). Solieu Village, the record of Adele (6, 138). Power Bangle, from Josef or won from Gareth or Jarvis.
- Steel Blade, Steel Axe, Protect Shell, Toughness Bangle, Lion, Elephant and Serpent Crest, the records of Sonia, Book of Infinity, Book of Danger.
- Abilities that only humans can teach: Defense Plus, Prevent Freeze, Prevent Blaze, Nine Lives, Fierce Defense. Jack learns one after 15 won fights in which the friend was in a link.

**Never on the human side**

- City of Flowers (f0 to f7), so Pitt with all his records and Keane, and the finds: Defense Berry (f2), Evasion Berry and 1200 dagols (f3), Life Berry (f4), 1000 dagols (f7).
- Storm Bringer, Blaze Saber, Grand Smasher, Alefstrain. Power Stone and Arbitrator.

**Only on the human side**

- Fayt Armor: room ab between 653.10, when the castle opens again, and 658.1, with a free place in the bag.
- Absolute Guard, chest of the Storeroom (295): there once guild jobs 10 and 11 are done. It cannot be missed there, and nonhumans never see it.
- Robot Suit and Hatred Edge, from guild jobs 8 and 6. Nonhumans meet the Archdemon of the Hatred Edge in 424 instead.
- Never for nonhumans: Flame Blade, Curse Lance, Bizenosafune, Fake Gram, Divine Coat, Ridley's Sorrow, and the abilities Stop Afflictions (Sonata), King of Day (Elwen), King of Night (Nyx).
- Nina, Walter, Astor, Patrick and Putt: on paper they can join before the choice, but the castle cannot be entered while Jack is in the guild. They wait until it opens again (653.10; 653.5 opens only the halls, since it sets 1262).

**Only on the nonhuman side: three stories that a night in bed ends.** Saying no ends them too.

- Marco's errand (420), before the first night after 424.7: opens the Goblin Cemetery if job 4 was not done, and pays 6000 dagols.
- The Earth Cell fight (429), before 754.1: Behemoth, no other source.
- JJ's story (430), before the first night after 417.2: JJ and Galvados, Drew, Doppio and so Gruel, and the only way to Desneuf Region and Borgandiazo (71 to 77): Rock Axe, Life Berry, Revival Stone (72), Luck Berry, Moon Stone (71), Strength Berry (77). Humans get there from 652.6 on anyway.

**At any time**

- Strength Berry of room 77: lost when the 350 dagols of room 73 are taken first (flag a08).

## Price

Basic table 5 (file 23), 1,024 things of 28 bytes; the names are table 6 (file 24), 42 bytes each.

| at | what |
|---|---|
| 6 | effect |
| 8 | value of the effect |
| c | price |
| 10 | what one gets for it; exactly half the price for 392 of the 429 things that have both |
| 14 | bits 0-3 sort, 4-7 kind: 1 weapon, 2 armour, 3 ornament, 4 book to read, 5 record, 6 book, 7 used up, 8 found things, 9 for the story |
| 15 | bit 0 = does not count for the 100 places (only things for the story); bits 1-2 where it can be used: 2 outside a fight, 4 in a fight; bits 3-5 on whom: 0 cannot be used, 1 raises a value, 2 one of the party, 3 one enemy, 4 the whole party, 5 all enemies; bit 6 set for kinds 6 and 7; bit 7 may be given up |
| 16 | bit 0 can be sold, bit 1 can be stolen (`Thief_PickItem` 2e01a0), bit 2 can be handed over (window 7, kind 7), bit 3 can be put on (`Person_SetInUse` 296900 answers -2 without it), bit 4 every piece takes a place of its own (weapons, armour, ornaments) |
| 18 | records: number of the music; books: its flag; weapons: bits 0-2 element, 3-6 the points (CP) for the moves of the combo, 7-10 the kind of weapon (`MenuStatusMoves_Load` 3fcc20), 11-18 attack value, 19-20 reach (0 = -20, 1 = 0, 2 = +20); armour and ornaments: bits 0-19 resistance to ailments 1 to 10, two bits each (25, 50, 100 %), armour also 20-22 element, 23-30 defence (bit numbers decimal) |

Price to pay = price x (100 - sum of the effects 72h on the party's leader) / 100, rounded down. Selling is never changed by that.
One can take as many as money allows (counted with the lowered price), and the line can be chosen with money for one at the lowered price. The full price only decides which notice comes when it cannot be bought: "not enough money" goes before "no room"; at most 99 of a thing, and 100 places for things that do not stack. Money stops at 99,999,999. A thing that stacks and that one does not have yet needs a free place as well: with 100 things in the bag its line is dark and X gives "no room", although `Shop_FillList` notes 99 for it (+8 of the line). Both counts of the 100 places give the same number. The number of pieces offered (and the box "n / 100") leaves out things with bit 0 of +15 (only for the story). The test behind X (`Shop_HasRoom`) counts only the list of 100 at +ac; story things are not in it, they have the 10 places at +84. The number offered is therefore never more than the empty places (at most 99), and nothing that is paid is lost. `Shop_Trade` does not look at the answer of `Items_Add`, but it need not.
The mark "already owned" is for records (does person 260, the phonograph, have it?) and books (flag 3b6 + number).

## The window (7)

The script opens it: `window 7 order 7 F [seller] [buyer]`. F: bit 0 the first person is given, bit 1 the second, bits 2-5 kind, from bit 8 on only this kind of thing. Without a number the person is "self".

| F seen (decimal, and the person) | kind | what |
|---|---|---|
| 34 1 | 8 | buy: seller = self, buyer = person 1 |
| 37 1 | 9 | sell |
| 1 261, 6 261 | 0, 1 | bookcase: take a book, return a book. It is person 261. Never opened: the only script with it (room 2f2, 2.102) begins with "end". Only things of kind 4, the books to read, are listed (3985f0) |
|  | 2, 3 | "Check which out?", "Return which book?": the same, only books whose bit 0 of +18 is set (398290) |
| 17 260, 22 260, 25 260 | 4, 5, 6 | phonograph: take a record out, put one in, play one. It is person 260 |
| 1309 1 | 7 | hand over one record (persons 48 and 198) |

Page for 8 and 9: `ShopTrade_Construct` (2fbdc0) with the list `Shop_FillList` (2fa840). The others: `BoxPage_Construct` (39be60). `Shop_Make` (39bf00) picks and makes the page for all of them.

### How one buys or sells

1. The list: eight lines, the hand on the first. X on a thing opens the box with the sum and "how many"; on an empty line or a worn thing there is only the sound for "no". Circle ends the shop. Buttons are tested in the fresh word.
2. "How many" begins at 1. Highest number: buying what money and room allow (99 less what one has of a thing that stacks, else the free places), selling what one has. Two entries: ones, and tens to the left of it (left goes to tens, right back; no way round). Up and down change the number by 1 or 10 and repeat while held. A step beyond the end stops at the highest number or at 1; only from exactly there a fresh press goes round to the other end. Nothing changes while the animation of the last change runs. The sum is written anew each time.
3. X asks "Continue?" with the hand on Yes. No or circle goes back to the number, circle at the number back to the list.
4. Yes: money and things change at once and the list is filled anew. Then the shop waits until the money box has counted to the new sum; X there jumps to the end.
5. Armour, or a weapon when person 1 buys, brings the question whether to put it on; after yes it waits for the new model.
6. Back in the list with the hand on the same entry. If the list got shorter, entry and first line are cut to its new end.

After circle in the list +14 of the window is 1 when something was traded, 2 when not; before that 0.

The money box counts in every other picture: difference / 10, rounded down, then the smallest power of ten that is not below it (at least 1) is one step. 333 less goes 100, 100, 100, 10, 10 and then 13 times 1: from a difference below 20 on, a tenth is 1 at most and the step is 1. That is 18 steps, 36 pictures (all numbers decimal).

29 people have a script that opens it for buying, 28 shops and the developers' one: their file is 1206 + number, piece 4 (195 also 5). Person 264 ("Blackjack", room 994 "Event Checking Room") is the developers' shop:
one asks for a category and he gets all things of it; his first answer sets the money to 9,999,999.

**Hours in which the 28 shops sell.** A keeper sells only while his part of the day has the right number of "what he is doing now"; before and after it he may well stand in the shop, but he only chats, sleeps or packs up. In the last 5 to 10 minutes most of them clear away and do not answer at all; these minutes are left out here. Rooms are hexadecimal, in brackets.

Ordinary days, before the choice of sides and on the keeper's own side after it:

* Yellow Town, Vancoor and around: Warc 112 7:10-20:00 (214); Robin 113 6:40-12:00, 14:00-19:00 and 20:00-21:00 (2aa); Jasmine 115 10:00-20:50 (215); Camuse 116 8:00-19:50 (2ac); Lantana 117 5:35-17:50 (2e6); Theresa 299 day and night (aa).
* Other shops of the humans: Rose 119 1:50-12:00 and 14:00-22:00 (3ae); Josef 120 8:00-20:00 (3b0); Freija 124 8:35-19:00 (235); Nask 125 6:10-22:50 (239); Cherie 126 3:55-21:00 (237); Lunbar 130 5:15-19:55 (367); Sonia 131 5:00-21:50 (370); Brood 133 7:40-18:50 (304); Garbella 134 2:10-10:00 (365); Thyme 136 7:05-16:55 (320).
* On the road: Mint 295 at two places, 4:15-9:30 in the Septem Region (50) and 10:20-20:00 in Tria Village (40); Louis 304 2:20-22:00 (4f).
* Nonhumans: Vladimir 165 7:00-19:00 (19); Yevgeni 166 2:00-22:00 (18); Pitt 183 11:05-15:50, 17:00-21:55 and 23:05-2:50 (f4); Keane 186 8:00-22:00 (f3); Marsha 195 3:10-20:50 (106); Gabe 212 7:50-12:00, 15:50-20:00 and 0:00-4:00 (7a); Donkey 215 9:00-16:00 (79); Marco 222 6:00-22:00 (128).
* Only for a friend: Goo 214 day and night (7a), the first talk is only a greeting, talk to him again; Danny 224 7:00-21:00 (129), one day in three, on the other two he boxes or is worn out.

Goo, Louis and Mint only introduce themselves at the very first talk; the second one opens the shop.

What changes with the story:

* **Warc** sells day and night while guild job 14 is taken (V19 = 14).
* **Louis** sells day and night at two other places early in the story: in room 8 from scene 501.1 to 502.1 (flag 3ea), then at the entrance of Fort Helencia (13a) until 502.17 (flag 3ed).
* **Marsha** is away between 502.9 and 502.10 (flag 1184). While the brigade waits in the Forest Metropolis (502.11 to 502.13, flag 11b1) she sells day and night (106); her first talk may be only a greeting.
* **Marco** sells day and night while he waits for the book from the Goblin Cemetery (420.1 to 420.2, flag 1149).
* **Thyme**, after the choice of sides, first wants to buy Bridge Blueprints, King's Toadstool or Deathclover Larva when Jack carries one, and the shop stays shut as long as he has it. It stays shut too while Thyme offers the Key to Repository (Anastasia's story).
* **After the choice of sides** the keepers of the other side are gone for good (see above). Vladimir and Yevgeni are gone from the war with the dwarves on (flag 7c5).
* **Fort Helencia**, second half of the nonhuman side (flag 29e, from 752.6): Vladimir 3:05-23:00 (133), at night he sits there and only chats. He sells day and night only while Grigory's story of the beer runs (421.2 to 421.5) and for a short while in the story of the two shops (426.3 to 426.6). Keane 4:20-22:00 (134) and Marsha day and night (135), but **not before their quarrel over the shop is over**: from 752.6 on (flag 11a1) both stand in 134 day and night and sell nothing, until scene 426.6, or until the first night after Jack has left with Coco (752.8).
* **Pitt** is away from 751.8 to 751.9 (flag 11b2). From 752.6 on the first talk makes him a friend instead of opening the shop.
* A keeper who is in Jack's party has no day and no shop (Pitt, Keane, Marsha, Gabe, Goo, Donkey, Marco, Danny). While scenes of the story keep days of their own (V03 from 1 to 999) nobody is given his everyday plan; only Theresa (chapter 1) and Louis (chapter 3, flag 1180) are given one and sell day and night.

When a talk belongs to an errand (Nask's medicines, Jasmine's debt, the letter for Mint, the church bulletins for Lunbar and Sonia, Gabe's fifty Panic Powder), that comes first and the next talk opens the shop. The phonographs (148, 2f2) have no hours. The front door of the Swords and Silver Coins Inn is shut from 23:50 to 5:00 (flag 106).

**When there is no smith.** From the war with the dwarves on (flag 7c5, scenes 515) Vladimir (165) and Yevgeni (166) have no day plan any more and are nowhere. Vladimir comes back only on the nonhuman side, with flag 29e (scene 752), in room 133. Warc (112) has no day plan on the nonhuman side. So between the choice of sides (516) and 752 the nonhuman side has no smith at all: have weapons and armour made before. The conditions are in the plan choosers, file 184 pieces 112, 165 and 166.

## Changing something

* **Price:** four bytes in file 23.
* **Goods:** the numbers in scene 800, script 2 (new games), and scene 516, script 4. A saved game keeps what the people carry in it, so a change there shows only in a new game.
* A new shop needs only a person with things in the pockets and the two lines `window 7 order 7 34 1` and `37 1` as in the script of person 112.

## How sure

* The goods worked out from scene 800, script 2 were compared with memory images of the running game: 238 of 246 people had exactly these things, among them all 28 shopkeepers. The others were Jack, Ridley and person 20, whose
  things had changed in play, and five numbers above 304. In images taken after a jump to scene 516 all 28 were right again.
* The price rule is read from the code; the discount was not tried.
* Not known: what the sorts mean in detail.

## Where each thing can be had

[things.csv](things.csv) (`python tools/py/things.py ISO WORDS` for a few) brings shops, finds, gifts of the scripts, creatures and the pockets of people together: 761 things have a name, for 286 of them a way to Jack was found.
Most of the others are clothes and weapons that companions wear and keep (`worn_by`), copies of the same weapon for another figure, and left-overs with Japanese names. Books to read are flags, not things in the bag.
Traps: several things share a name, so a creature that leaves one is listed at all of them; the Robot Suit in room 20b and a second Paradigm in room 1b5 are in chests that never appear ([original-bugs.md](original-bugs.md)); pockets are those of the start of the game; what a scene gives is listed without the condition it asks. Read, not tried in play.
