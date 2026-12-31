"""rooms.py -- room number <-> folder of the unpacked disc (kods/NNNN_...).
In the game it is simple: disc file = room + 206 (f_002a9000). The unpacker left out the empty files and counted on, so its folder numbers fall behind.
EMPTY are the empty files up to the last room (from the game's own table of sizes, driver [37f208]+4, +497c); an empty file above 206 is a room that does not exist."""
EMPTY = ((17, 17), (193, 194), (196, 198), (200, 202), (217, 217), (575, 575), (645, 645), (755, 755), (917, 917), (973, 975), (977, 977), (996, 1005), (1027, 1035), (1039, 1045), (1047, 1065), (1067, 1067), (1073, 1074), (1078, 1085), (1087, 1087), (1089, 1105), (1107, 1107), (1112, 1125), (1127, 1127), (1132, 1143), (1195, 1195), (1198, 1199))
SKIP = {n for a, b in EMPTY for n in range(a, b + 1)}
FILES = {}                                                  # room -> folder
for _n in range(206, 1206):
    if _n not in SKIP: FILES[_n - 206] = _n - sum(k < _n for k in SKIP)
ROOMS = {n: r for r, n in FILES.items()}
# room of a folder of the disc
def room_of(n): return ROOMS.get(n, -1)                     # -1 = this folder is no room
# folder of the disc of a room
def file_of(room): return FILES.get(room, 0)                # 0 = no such room on the disc
