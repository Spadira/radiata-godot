// What our battle parts (player_battle.cpp, player_spells.cpp) need to read the game's memory and to run its functions.
#pragma once
#include "ps2_runtime.h"
#include "runtime/ee_scheduler.h"
#include "ps2_runtime_macros.h"
#include <cstdio>
#include <cstring>
#include <vector>

// The game's fighters are updated with the stack in the 16 KB scratchpad, too small for more. This is the lower end of the main thread's 128 KB, of which the game uses 15.
// A call uses it downwards from here; what we hand over lies above it; who has which part: the table "Our places in the game's memory" in RADIATA.md.
constexpr uint32_t kStack = 0x1FE8000u;

// A fighter keeps two objects that do its work, and the game calls their methods by number. All of them, with what they do: radiata-decomp/docs/fighter.md.
constexpr uint32_t kBody = 0x70u, kMind = 0x58u, kBrain = 0x28u;         // where the fighter keeps them; the brain decides (the pad, a script), the mind carries it out
enum BodyMethod : uint32_t { kSetTarget = 13u, kTarget = 14u, kAilment = 21u, kIsAlive = 27u, kHp = 28u, kMaxHp = 29u, kGauge = 52u, kMoveList = 83u };
enum MindMethod : uint32_t { kCanAttack = 14u, kAct = 110u, kBigSpell = 111u, kSpecialMove = 112u };
constexpr uint32_t kValues = 0x8Cu, kRecord = 0x60u, kAttackSet = 0x9Cu;  // body + 8C = values, values + 60 = record of the person (health at its start); body + 9C = set of attacks
constexpr uint32_t kComboHits = 0x6Cu, kAttackNow = 0x284u, kSpellPhase = 0x2D2u;       // in the mind: attacks of this combo so far, the one at hand, how far the big spell is (0 = none)

struct Guest
{
    uint8_t *ram; R5900Context *ctx; PS2Runtime *rt;
    template <class T> T get(uint32_t a) const { T v{}; a &= 0x1FFFFFFu; if (a + sizeof(T) <= 0x2000000u) std::memcpy(&v, ram + a, sizeof(T)); return v; }
    template <class T> void put(uint32_t a, T v) const { a &= 0x1FFFFFFu; if (a + sizeof(T) <= 0x2000000u) std::memcpy(ram + a, &v, sizeof(T)); }
    uint32_t word(uint32_t a) const { return get<uint32_t>(a); }

    // The saved part of the game (radiata-decomp/docs/save-data.md): +830 who leads, +834 the party, 4 bytes each. The records of all people, 0x370 bytes each, start 0xC into the table.
    uint32_t saved() const { return word(0x37F9B4u); }
    uint32_t leader() const { return get<uint16_t>(saved() + 0x830u); }
    void lead(uint32_t who) const { put<uint16_t>(saved() + 0x830u, (uint16_t)who); }
    uint32_t people() const { return word(word(word(0x37FE88u) + 0x54u) + 0x20u); }
    uint32_t record(uint32_t who) const { return people() + who * 0x370u + 0xCu; }

    // Runs one of the game's functions here and now; the caller's registers are as before afterwards. It must neither wait nor wake another thread, and every sound wakes one: the change of
    // thread is thrown through here, the registers are not put back, and the main thread ends at kBack for good. If that ever happens the log says which function it was.
    uint32_t call(uint32_t function, uint32_t a0, uint32_t a1 = 0u, uint32_t a2 = 0u, uint32_t a3 = 0u, uint32_t a4 = 0u, uint32_t a5 = 0u) const
    {
        constexpr uint32_t kBack = 0x000FFFF0u;                 // no code there: "it has returned"
        const R5900Context before = *ctx; const uint32_t arg[4] = {a0, a1, a2, a3}; const uint32_t was = GPR_U32(ctx, 29);
        const uint32_t sp = was > kStack - 0x8000u && was <= kStack ? (was - 0x40u) & ~0xFu : kStack;      // called from a function that we have called: below its own part
        for (int k = 0; k < 4; ++k) SET_GPR_S32(ctx, 4 + k, (int32_t)arg[k]);
        SET_GPR_S32(ctx, 8, (int32_t)a4); SET_GPR_S32(ctx, 9, (int32_t)a5);          // a fifth and sixth argument, which some of them have
        SET_GPR_S32(ctx, 29, (int32_t)sp); SET_GPR_S32(ctx, 31, (int32_t)kBack); ctx->pc = function;
        int steps = 0;
        try { while (ctx->pc != kBack && ctx->pc != 0u && ++steps < 100000 && rt->hasFunction(ctx->pc)) rt->lookupFunction(ctx->pc)(ram, ctx, rt); }
        catch (const EeDispatcherTransfer &) { std::fprintf(stderr, "[guest] %x changes the thread within a call of ours (at %x): the game will stand still\n", function, ctx->pc); std::fflush(stderr); throw; }
        if (ctx->pc != kBack) std::fprintf(stderr, "[battle] %x did not come back (at %x)\n", function, ctx->pc);
        const uint32_t result = GPR_U32(ctx, 2); *ctx = before; return result;
    }
    uint32_t methodAt(uint32_t object, uint32_t n) const { return word(word(object) + 8u + 4u * n); }
    uint32_t method(uint32_t object, uint32_t n) const { return call(word(word(object) + 8u + 4u * n), object); }

    // f + a4 = the fighter's entry in the list of actors ([37fe88] + 14, 80 bytes each): number of the person, copy number at +4 (0 = the person, not a double), +5c its part of the scene, +74 its motions.
    uint32_t person(uint32_t f) const { return word(word(f + 0xA4u)); }
    uint32_t kind(uint32_t f) const { const uint32_t b = word(f + 0x28u); return b ? word(b + 0x10u) : 0u; }
    bool stands(uint32_t f) const { return (method(word(f + kBody), kIsAlive) & 0xFFu) == 1u; }
    std::vector<uint32_t> party() const                         // the game's own list (f_003b6c60) of the fighters on Jack's side
    {
        const uint32_t list = kStack + 0x100u; put<uint32_t>(list + 0x310u, 0u); put<uint32_t>(list + 0x314u, ~0u); put<uint32_t>(list + 0x318u, 0u); put<uint32_t>(list + 0x31Cu, 0x15E2A8u);
        // The list is an object of the game (15e2a8 its class): up to 196 fighters, +310 who asks, +314 how many (-1 = not filled yet), +318 turn the next filter round. The call is Fighters_OfSide, 0 = Jack's side.
        call(0x3B6C60u, list, 0u); std::vector<uint32_t> r; const int32_t n = get<int32_t>(list + 0x314u); for (int32_t k = 0; k < n && k < 0xC4; ++k) if (const uint32_t f = word(list + 4u * k)) r.push_back(f);
        return r;
    }
};
