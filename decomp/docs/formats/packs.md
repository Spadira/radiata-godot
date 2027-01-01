# Packs, packed blocks and the index

Numbers, sizes and words: [README](README.md). Unpacking: `tools/py/disc.py`. The index is read by `tools/formats/common.py`.

## Pack: `Kods`

Holds several things. A pack can hold packs.

| offset | type | name | meaning |
|---|---|---|---|
| 0 | 4 letters | mark | `Kods` |
| 4 | bits | head | 0-15 number of entries, 16-19 shift, 20-21 size of an entry (0 = u32, 1 = u16), 29 = as many keys follow, 31 = the places are addresses already (only in memory) |
| 8 | u32 or u16 each | entries | place = end of the tables (keys too) + (entry << shift). All bits on = missing |
| then | the same type | keys | a number for each entry, only with bit 29 |

`Pack_MakeAddresses` (003049c0) writes addresses over the entries. It does so only for entries of 4 bytes and refuses the others. Bit 30 is set in the lists of file 5 that speak of another file, and nowhere else; the functions named here do not ask for it. The places need not grow from entry to entry (60 packs): the end of a thing is the next larger place. The last entry has three uses. In most packs (16,523 of 23,354, decimal) it is missing. In every fourth (5,711) a thing of its own begins there. In only 1,120 it is no more than the end of the one before: the outer packs of the 825 bundles, 288 in file 185, 7 in file 206. **So do not leave it out as a mere end mark** (the sound set of 711 rooms, many scripts, the last portrait of file 205): look whether anything but zeros follows. `Pack_Entry` (00304dd0) hands it out like any other, `Pack_Find` (00304aa0) says there is none.

**Equal places.** In file 185 most packs have entries with the same place at the beginning (0 and 1) and at the end (a row up to the last entry). `Pack_Find` takes the next entry as the end, so an entry with the same place as the one behind it is empty for it (answer -2), and the size is wrong when the next one is missing. `Pack_Entry` gives the address all the same. In 85 cases, in packs of persons and bundles, two entries that are not neighbours share one place: there both mean the same thing.

**Trap:** the last entry can be missing, and then nothing in the pack says how long it is. In the files of persons the next pack follows at the start of a sector. In a bundle the outer pack names every inner pack; they stand on multiples of 800 (hex) counted from the end of its tables, not from the start of the file. The game knows the places from file 5. Who has no index has to look for `Kods` at each start of a sector. How the pieces of a person are found without searching: see "Persons" below; which key means what in a bundle: [disc.md](../disc.md), "Bundles".

**Trap:** a thing may begin with zeros. The growth table in file 206 begins with a whole sector of them. Take places from the index, not from "the first byte that is not 0".

## Packed block: `SLZ`

Most things in packs are packed. `SLZ_Unpack` 0012b480.

| at | type | name | meaning |
|---|---|---|---|
| 0 | char[3] | pack_mark | `SLZ` |
| 3 | u8 | pack_kind | 0 copied, 1 bytes, 2 bytes with long runs, 3 units of 2 bytes |
| 4 | u32 | packed_length | bytes from 10 on, with the end mark |
| 8 | u32 | unpacked_length | |
| c | u32 | next_block | way to the next block, counted from the head of this one, 0 = last. Always 0 in the packs of the disc. Not 0 only in files 1 (12 blocks), 6 and 7 (3 each, decimal): these are no packs but chains of blocks, piece n = block n |
| 10 | | packed_data | |

Kind 3: read a u16 of 16 flags, lowest bit first. Flag 1: copy one u16. Flag 0: read a u16 `v`; go back (v & fff) * 2 bytes and copy ((v >> 12) + 2) * 2 bytes. Going back 0 bytes is the **end mark**.
Kind 1: 8 flags in a byte. Flag 0: bytes a, b; go back a + (b & f) * 100 (hex), copy (b >> 4) + 3 bytes. The same end mark. Kind 2: as kind 1, but b >> 4 = f (hex) is a run of one byte. If b & f is not 0: the byte a, (b & f) + 3 times. If it is 0: read one byte c more; c, a + 19 (decimal) times. Copies are therefore at most 17 (decimal) bytes long. There is no end mark: stop when `unpacked_length` is reached.

Trap: source and target may overlap. Copy unit by unit. Trap: kind 3 writes whole units of 2 bytes and stops only at the end mark. When `unpacked_length` is odd (7 blocks, in files 26, 204, 351, 710, 711, 1197) it writes one byte more than that. Make the target one byte longer, or cut the last byte off.
Trap: behind the end mark 2 or 4 bytes fill the block to a multiple of 4 (4 when it was one already; kinds 1 and 2 also 1 or 3). In 288 blocks that were a multiple already nothing follows: 178 in the 56 rooms whose pack has shift 0, 105 in file 205, 3 in 26, 1 each in 206 and 2594. Go by the places of the pack, not by the filler. They do not count in `packed_length`. In half of the blocks they are 0, else they hold leftovers (`cd cd` in 69). Do not read them as data.

## The index: file 5

`Files_LoadIndex` 2aa260 loads it at the start, it stays. It is a pack of 32 parts (decimal); each part is a pack, too, that says where things begin in **another** file.

| part | speaks of file | entries |
|---|---|---|
| 0 | 186 | u32 |
| 1 | 204 | u16 |
| 2 to 6 | persons, see below | packed |
| 7 | 185 | u16 |
| 8 | missing | |
| 9 | 187 | u32 |
| 10 | 203, flat animations | u16 |
| 11 to 23 | 189 to 201, pictures of kind 0 to 12 | u32 |
| 24 | 202 | u32, empty |
| 25 | 206, tables and the moves of the persons | u16, keys |
| 26 to 31 | 179, 178, 177, 176, 180, 188, sound sets and voices | u32, keys |

(All decimal.) Two equal places in a row: the first of the two is empty. In parts 0, 1, 7 and 9 to 31 the pack stands here without its contents: entry << 11 is a place in the other file, counted from its start and **not** from the end of the tables. The last entry is the size of that file, for all of them.

**Persons** (`PersonFile_Find` 2a9b90): parts 2 to 6 are SLZ blocks, for persons 1-304, 1001-1176, 2001-2250, 3001-3186, 4001-4299 (decimal). Unpacked: a pack with ten entries for each person, counted from 1 (entries 0 to 9 are missing). Entry 10 x n: a pack without contents, where parts 0 to 8 begin in the file of the person. Entries 10 x n + 1 to + 9: the same for the pieces of each part. Entry 10 x n + 1 + i belongs to part i, and its places count from the start of that part, in sectors. These lists are complete: the end of the last piece is the end of the part. With them no search for `Kods` is needed in files of persons. File of a person = base + n; bases 4b6, 5e7, 698, 793, 84e.

**Traps:** `Pack_MakeAddresses` 3049c0 writes addresses of 32 bits into the loaded file; a port with longer pointers has to keep the places. Do not walk into these packs as if they had contents. The numbers 1c to 21 (hex) in `Sound_FindFile` (002a9080) are two higher than the parts here, because they count from the head of the pack.

**Not in the lists:** persons 156, 245, 246, 248-252, 255-261 and 1171-1176 (decimal) have a file on the disc, but no entry here, so `PersonFile_Find` answers -1 for them and the game cannot load them. The lists of the ranges from 1001, 2001 and 4001 end early, at persons 1170, 2248 and 4297: ask for the number of entries first.

## File 206

Part 25 of the index: 226 places with keys. Parts 0 to 8 have key 0, from 9 on the key is a person. Part 0 is empty. Entry 0 of some packs is as good as entry 1: the code asks for 1.

| part | sector (decimal) | what |
|---|---|---|
| 1 | 0 | pack of the pause menu: 0-2 `0DTH`, 3-8 and 10 texts (`RMF1`), 9 ranks of things |
| 2 | 207 | pack for fights: 1 `0TPA`, 3 `0IPA`, 4 `0DTH`, 2 and 5-7 texts |
| 3 | 210 | pack for shops: 0, 1 `0DEP`, 2 and 3 texts |
| 4 | 444 | pack with three texts |
| 5 | 445 | pack: 1 experience, 2 abilities |
| 6 | 447 | growth. **No pack** |
| 7 | 532 | pack: 1 order of people, 2 text |
| 8 | 534 | pack of the maps: 1, 3, 5 places of town, world, floors ([rooms.md](rooms.md)); 2, 4, 6 texts |
| 9-224 | from 544 on | `0FDC`, one for each of 216 people |

The tables: [people.md](people.md).
