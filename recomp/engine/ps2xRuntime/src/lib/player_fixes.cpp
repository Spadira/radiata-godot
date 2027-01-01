// Slips of the original that the player wanted put right (radiata-decomp/docs/original-bugs.md). A third one, the voices of opponents, is in player_voice.cpp.
//
//   DiscQueue_MusicFirst 1383d0   while a film plays, a waiting order for music goes to the front of the row for the disc. The original links it wrongly when it was not the first
//                                 already: the first order falls out of the row, or the music points to itself, and the game waits for ever.
//   GotWindow_AddThing 397f70     (field) the same thing found twice: the number is added to its line, and then the thing gets a second line all the same, and is given for both.
//
// PS2X_TESTFIXES=1: once, in the field, both are tried on made-up lists in spare memory, the original beside ours, and the result is written to the log.
#include "runtime/player_guest.h"
#include <cstdlib>
#include <string>

namespace
{
constexpr uint32_t kMusicFirst = 0x1383D0u, kAddThing = 0x397F70u, kFiles = 0x37FE40u, kGetTable = 0x2AA320u;

// The row: 44 bytes a place, +14 the next, +18 the one before, +2a the kind (4 music). Place 0 is the head, and the last one points to it.
constexpr uint32_t kPlace = 44u, kNext = 0x14u, kBefore = 0x18u, kKind = 0x2Au;
bool musicFirst(const Guest &g, uint32_t queue)                 // true: done here
{
    const uint32_t row = g.word(queue + 0x14u); const auto at = [&](uint32_t i, uint32_t o) { return row + i * kPlace + o; };
    const uint32_t first = g.word(at(0u, kNext)); uint32_t i = first; int steps = 0;
    while (i != 0u && g.get<uint8_t>(at(i, kKind)) != 4u) { i = g.word(at(i, kNext)); if (++steps > 256) return false; }
    if (i == 0u || i == first) return false;                    // none, or first already: the original does that right
    const uint32_t before = g.word(at(i, kBefore)), next = g.word(at(i, kNext));
    g.put<uint32_t>(at(before, kNext), next); g.put<uint32_t>(at(next, kBefore), before);
    g.put<uint32_t>(at(i, kNext), first); g.put<uint32_t>(at(first, kBefore), i); g.put<uint32_t>(at(0u, kNext), i); g.put<uint32_t>(at(i, kBefore), 0u);
    std::fprintf(stderr, "[fixes] music passes %d orders for the disc\n", steps); return true;
}

// The window: +38 five lines of 12 bytes (kind, +4 thing, +6 number), +74 how many. The block handed over has the same shape.
bool addThing(const Guest &g, uint32_t window, uint32_t block)
{
    if (block == 0u || g.word(block) != 0x17u) return false;
    const uint32_t table = g.call(kGetTable, g.word(kFiles), 5u), thing = g.get<uint16_t>(block + 4u);
    if (table == 0u || (g.get<uint8_t>(table + thing * 28u + 0x16u) & 0x10u) != 0u) return false;       // weapons and armour have a line for each piece
    for (uint32_t l = window + 0x38u; l < window + 0x74u; l += 12u)
        if (g.word(l) != 0u && g.get<uint16_t>(l + 4u) == thing)
        {
            const int sum = g.get<uint8_t>(l + 6u) + g.get<uint8_t>(block + 6u); g.put<uint8_t>(l + 6u, (uint8_t)(sum > 99 ? 99 : sum)); return true;
        }
    return false;
}

void test(const Guest &g)
{
    static bool done = std::getenv("PS2X_TESTFIXES") == nullptr; if (done || g.word(0x381184u) != 3u) return;
    const uint32_t table = g.call(kGetTable, g.word(kFiles), 5u); if (table == 0u) return; done = true;
    constexpr uint32_t kSpare = kStack + 0x800u, kRow = kSpare + 0x40u; std::vector<uint8_t> was(0x400u); std::memcpy(was.data(), g.ram + kSpare, was.size());
    const auto row = [&](bool back) { std::string s; uint32_t i = 0u; for (int k = 0; k < 7; ++k) { i = g.word(kRow + i * kPlace + (back ? kBefore : kNext)); s += " " + std::to_string(i); if (i == 0u) break; } return s; };
    for (uint32_t music = 1u; music <= 4u; ++music) for (int ours = 0; ours < 2; ++ours)
    {
        std::memset(g.ram + kSpare, 0, 0x200u); g.put<uint32_t>(kSpare + 0x14u, kRow);
        for (uint32_t i = 0u; i < 5u; ++i) { g.put<uint32_t>(kRow + i * kPlace + kNext, (i + 1u) % 5u); g.put<uint32_t>(kRow + i * kPlace + kBefore, (i + 4u) % 5u); g.put<uint8_t>(kRow + i * kPlace + kKind, i == music ? 4u : 3u); }
        if (!(ours && musicFirst(g, kSpare))) g.call(kMusicFirst, kSpare);
        std::fprintf(stderr, "[fixes] test: music is order %u of 4, %s: row%s, backwards%s\n", music, ours ? "ours" : "original", row(false).c_str(), row(true).c_str());
    }
    uint32_t pile = 0u, piece = 0u; for (uint32_t t = 1u; t < 1000u && (pile == 0u || piece == 0u); ++t) { const uint8_t kind = g.get<uint8_t>(table + t * 28u + 0x14u) >> 4, f = g.get<uint8_t>(table + t * 28u + 0x16u); if (kind == 0u) continue; if (f & 0x10u) { if (!piece) piece = t; } else if (!pile) pile = t; }
    const int kNumbers[3][2] = {{1, 1}, {3, 5}, {60, 60}};
    for (int k = 0; k < 4; ++k) for (int ours = 0; ours < 2; ++ours)
    {
        std::memset(g.ram + kSpare, 0, 0x200u); const uint32_t block = kSpare + 0x100u; const uint32_t thing = k == 3 ? piece : pile;
        for (int n = 0; n < 2; ++n) { g.put<uint32_t>(block, 0x17u); g.put<uint16_t>(block + 4u, (uint16_t)thing); g.put<uint8_t>(block + 6u, (uint8_t)(k == 3 ? 1 : kNumbers[k][n])); if (!(ours && addThing(g, kSpare, block))) g.call(kAddThing, kSpare, block); }
        std::fprintf(stderr, "[fixes] test: thing %u, %d and %d, %s: %u lines:", thing, k == 3 ? 1 : kNumbers[k][0], k == 3 ? 1 : kNumbers[k][1], ours ? "ours" : "original", g.word(kSpare + 0x74u));
        for (uint32_t l = 0u; l < g.word(kSpare + 0x74u) && l < 5u; ++l) std::fprintf(stderr, " %u", g.get<uint8_t>(kSpare + 0x38u + l * 12u + 6u)); std::fprintf(stderr, "\n");
    }
    std::memcpy(g.ram + kSpare, was.data(), was.size());
}
}

bool playerFixesHook(uint8_t *ram, R5900Context *ctx, PS2Runtime *rt, uint32_t function)
{
    const Guest g{ram, ctx, rt};
    if (function == kMusicFirst) { if (!musicFirst(g, GPR_U32(ctx, 4))) return false; SET_GPR_U32(ctx, 2, 1u); return true; }
    if (function == kAddThing) return g.word(0x381184u) == 3u && addThing(g, GPR_U32(ctx, 4), GPR_U32(ctx, 5));
    test(g); return false;
}
