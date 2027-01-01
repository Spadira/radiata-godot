// A slip of the original, put right: opponents who are people have voices of their own, for at most two kinds (places 4 and 5 of the seven sound sets).
// When a fight loads them (Fight_LoadEnemies, 3d1650), one whose voice is still there from an earlier fight is not marked as having a place, so the
// voice of the next one is read over it, and the first speaks with the wrong voice or not at all. Here the next one gets the other place, or
// none when both are taken. radiata-decomp docs/original-bugs.md.
//
// PS2X_TESTVOICE=PERSON (hex): place 4 says it already holds that person's voice. Only for the log: what one hears is then wrong.
#include "runtime/player_guest.h"
#include <cstdio>
#include <cstdlib>

namespace
{
constexpr uint32_t kFighters = 0x37FB50u, kFirst = 0x30u, kEach = 0x14u;        // the order of the fight: number, then for each: person, +10 side (4 bits), +13 bit 0 a voice of its own
constexpr uint32_t kSets = 0xBCu, kNumber = 0x1Cu, kVoices = 10000u;            // manager: the seven sets; a set: its number, 10000 + person for a voice

// Is this set the voice of an opponent who stands before `person` in the order?
bool wanted(const Guest &g, uint32_t set, uint32_t person)
{
    const uint32_t n = g.word(kFighters);
    for (uint32_t i = 0; i < n && i < 64u; ++i)
    {
        const uint32_t e = kFighters + kFirst + i * kEach; if ((g.get<uint8_t>(e + 0x10u) & 15u) == 0u || (g.get<uint8_t>(e + 0x13u) & 1u) == 0u) continue;
        if (g.word(e) == person) return false;
        if (g.word(e) + kVoices == set) return true;
    }
    return false;
}
}

// Before SoundSet_Load (2de740: manager, place, number) called for an opponent. True = nothing to load. Also before the search that comes
// first (2de590), only for the test.
bool playerVoiceHook(uint8_t *ram, R5900Context *ctx, PS2Runtime *rt, uint32_t function)
{
    static const char *test = std::getenv("PS2X_TESTVOICE"); static bool tested = false; if (function != 0x2DE740u && (test == nullptr || tested)) return false;
    const Guest g{ram, ctx, rt}; const uint32_t me = GPR_U32(ctx, 4), place = GPR_U32(ctx, 5), number = GPR_U32(ctx, 6);
    if (function != 0x2DE740u) { tested = true; g.put<uint32_t>(g.word(me + kSets + 16u) + kNumber, (uint32_t)std::strtoul(test, nullptr, 16) + kVoices); return false; }
    if (place != 4u && place != 5u) return false;
    const auto there = [&](uint32_t p) { return g.word(g.word(me + kSets + 4u * p) + kNumber); };
    const uint32_t other = 9u - place; const bool full = wanted(g, there(place), number - kVoices), both = full && wanted(g, there(other), number - kVoices);
    if (test != nullptr) std::fprintf(stderr, "[voice] %u wants place %u (holds %u; the other %u): %s\n", number, place, there(place), there(other), both ? "none free" : full ? "the other" : "as it is");
    if (both) { SET_GPR_U32(ctx, 2, 0u); return true; }
    if (full) SET_GPR_U32(ctx, 5, other);
    return false;
}
