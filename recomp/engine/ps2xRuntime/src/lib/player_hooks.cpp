// Our hooks into the game. Every call of the game passes playerHooks() (PS2Runtime::dispatchGuestBranch), so a function is caught by its
// address and the generated code stays as it is.
// The table is worked through from top to bottom. true from a hook = it has done the work and the game's function is left out.
// A hook may change c.to: then another function is called, and the hooks below it see the new address.
// Addresses from 381180 on exist in several code images: look at the word at 381184 first (2 title, 3 field, 4 battle).
// What each hook is for: RADIATA.md.
#include "ps2_runtime.h"
#include "ps2_runtime_macros.h"
#include "runtime/player_away.h"
#include "runtime/player_guest.h"
#include <bitset>
#include <cstring>
#include <vector>

void abilityPage(uint32_t function, uint32_t page); void abilitiesRest(uint8_t *ram); void playerLevelNotice(uint8_t *ram, R5900Context *ctx, PS2Runtime *rt);      // player_attacks.cpp
bool playerSettingsHook(uint8_t *ram, R5900Context *ctx, PS2Runtime *rt, uint32_t &function);
bool playerMenuHook(uint8_t *ram, R5900Context *ctx, PS2Runtime *rt, uint32_t function);
bool playerSavesHook(uint8_t *ram, R5900Context *ctx, PS2Runtime *rt, uint32_t &function);
uint32_t playerProgressiveHook(uint8_t *ram, R5900Context *ctx, PS2Runtime *rt, uint32_t function, uint32_t from);
void playerViewHook(uint8_t *ram, R5900Context *ctx, PS2Runtime *rt, uint32_t function, uint32_t from); void playerTrailBack(uint8_t *ram, uint32_t object);
bool playerPaceHook(uint8_t *ram, R5900Context *ctx, PS2Runtime *rt, uint32_t function, uint32_t from); extern float g_picturePart;
void playerPicture(uint8_t *ram, uint32_t renderer); void playerRound();
bool playerTurnHook(uint8_t *ram, R5900Context *ctx, PS2Runtime *rt, uint32_t function, uint32_t from);
bool playerVoiceHook(uint8_t *ram, R5900Context *ctx, PS2Runtime *rt, uint32_t function);
void playerMusicSeen(uint8_t *ram); void playerMusicBlock(uint8_t *ram, uint32_t block); void symbolsGuest(uint8_t *ram);
bool playerFixesHook(uint8_t *ram, R5900Context *ctx, PS2Runtime *rt, uint32_t function);
bool playerForgeHook(uint8_t *ram, R5900Context *ctx, PS2Runtime *rt, uint32_t &function);
bool playerItemsHook(uint8_t *ram, R5900Context *ctx, PS2Runtime *rt, uint32_t function);
bool playerMovesHook(uint8_t *ram, R5900Context *ctx, PS2Runtime *rt, uint32_t &function, uint32_t from); void playerMovesBack(uint8_t *ram, R5900Context *ctx); extern bool g_movesBack;
bool playerWornHook(uint8_t *ram, R5900Context *ctx, PS2Runtime *rt, uint32_t function); void playerWornBack(uint8_t *ram); extern bool g_wornAsLeader;
bool playerTextsHook(uint8_t *ram, R5900Context *ctx, PS2Runtime *rt);
void playerBridgeNew(uint32_t scene); void playerModsHook(uint8_t *ram, uint32_t scene, uint32_t from);
bool playerLendHook(uint8_t *ram, R5900Context *ctx, PS2Runtime *rt, uint32_t function); extern bool g_lending, g_spelling;
bool playerBattleHook(uint8_t *ram, R5900Context *ctx, PS2Runtime *rt, uint32_t function);

// Saved states know the game's memory but not our variables. For all parts together, called by savestate.cpp:
//   Kept    a state is written: what we have changed only for a moment is put back in its picture of the memory; the game that runs goes on with ours
//   Loaded  another state is there: what belonged to the picture before is forgotten, above all addresses. A new variable that holds something of the running game belongs in here
void playerViewKept(uint8_t *copy); void playerMovesKept(uint8_t *copy); void playerWornKept(uint8_t *copy); void playerMenuKept(uint8_t *copy);
void playerViewForget(); void playerMovesForget(); void playerWornForget(); void playerMenuForget(); void playerForgeForget(); void playerBattleForget(); void abilitiesForget();
void playerStateKept(uint8_t *copy) { playerViewKept(copy); playerMovesKept(copy); playerWornKept(copy); playerMenuKept(copy); }
void playerStateLoaded() { playerViewForget(); playerMovesForget(); playerWornForget(); playerMenuForget(); playerForgeForget(); playerBattleForget(); abilitiesForget(); }

namespace
{
struct Call
{
    uint8_t *ram; R5900Context *ctx; PS2Runtime *rt; uint32_t to, from;
    uint32_t a0() const { return GPR_U32(ctx, 4); }
    uint32_t word(uint32_t at) const { uint32_t v; std::memcpy(&v, ram + at, 4); return v; }
    bool fromIn(uint32_t first, uint32_t end) const { return from >= first && from < end; }
};
struct Span { uint32_t first, end; Span(uint32_t one) : first(one), end(one + 4u) {} Span(uint32_t a, uint32_t b) : first(a), end(b) {} };      // one function, or all from first to before end
struct Hook
{
    std::vector<Span> to;                                       // the functions it waits for
    bool (*run)(Call &c);
    std::vector<uint32_t> from{};                               // calls from these places too, whatever they call
    bool always = false;                                        // at every call while playerHooks() runs
    bool wants(const Call &c) const
    {
        if (always) return true;
        for (const Span &s : to) if (c.to >= s.first && c.to < s.end) return true;
        for (uint32_t f : from) if (c.from == f) return true;
        return false;
    }
};

const std::vector<Hook> &hooks()
{
    static const std::vector<Hook> table = {
        // the page of abilities; a companion's own abilities
        {{0x4147F0u, 0x404DB0u}, [](Call &c) { abilityPage(c.to, c.a0()); return false; }},
        {{0x381680u}, [](Call &c) { if (c.word(0x381184u) == 4u) abilitiesRest(c.ram); return false; }},
        // the game's own menus: settings, pause menu, saves
        {{{0x417A00u, 0x41A600u}}, [](Call &c) { return playerSettingsHook(c.ram, c.ctx, c.rt, c.to); }},
        {{{0x40F7F0u, 0x411151u}}, [](Call &c) { return playerMenuHook(c.ram, c.ctx, c.rt, c.to); }},
        {{{0x387200u, 0x38C000u}, {0x3AC900u, 0x3B1500u}}, [](Call &c) { return playerSavesHook(c.ram, c.ctx, c.rt, c.to); }},
        // the pause when the player is away: before Time_Step, which asks whether the game stands still
        {{0x2C4FC0u}, [](Call &c) { awayGuest(c.ram, c.ctx, c.rt); return false; }},
        // progressive mode; camera and wide picture; what counts pictures instead of time
        {{0x314FE0u, 0x1030B0u}, [](Call &c) { c.to = playerProgressiveHook(c.ram, c.ctx, c.rt, c.to, c.from); return false; }},
        {{0x141720u, 0x12B780u, 0x388B10u, 0x2C0B20u, 0x2A8E90u, 0x278E30u, 0x27A3F0u}, [](Call &c) { playerViewHook(c.ram, c.ctx, c.rt, c.to, c.from); return false; }},
        {{0x1271A0u}, [](Call &) { playerRound(); return false; }},
        {{0x1F4DD0u}, [](Call &c) { playerPicture(c.ram, c.a0()); return false; }},
        {{0x2BDE20u, 0x39ABF0u, 0x29E9B0u, 0x29F270u}, [](Call &c) { return playerTurnHook(c.ram, c.ctx, c.rt, c.to, c.from); }},
        {{0x313CC0u, 0x2AEAF0u, 0x2AE9D0u, 0x26D2B0u, 0x2C15F0u, 0x3C0320u, 0x3A31C0u, 0x3B1950u, 0x3D6290u}, [](Call &c) { return g_picturePart < 0.99f && playerPaceHook(c.ram, c.ctx, c.rt, c.to, c.from); }},
        // slips of the original: the row for the disc, the window "received"; the third is only for the test
        {{0x1383D0u, 0x397F70u, 0x2C4FC0u}, [](Call &c) { return playerFixesHook(c.ram, c.ctx, c.rt, c.to); }},
        // the voices of opponents who are people
        {{0x2DE740u, 0x2DE590u}, [](Call &c) { return c.fromIn(0x3D1960u, 0x3D1A08u) && playerVoiceHook(c.ram, c.ctx, c.rt, c.to); }},
        // the tint of the after-image; music; button signs
        {{0x207420u}, [](Call &c) { playerTrailBack(c.ram, c.a0()); return false; }},
        {{0x2DD580u}, [](Call &c) { playerMusicSeen(c.ram); symbolsGuest(c.ram); return false; }},
        {{0x13AD90u}, [](Call &c) { if (c.from == 0x13AC2Cu) playerMusicBlock(c.ram, c.a0()); return false; }},
        // the smiths; tables of things and the list of a shop
        {{0x2EC180u, 0x2C9AE0u, 0x2FA840u, 0x2FA1F0u, 0x2FA510u, 0x2F9180u, 0x2F86A0u, 0x2F8F00u, 0x2FB740u, 0x323C50u, 0x324340u, 0x4006F0u, 0x31A320u, 0x3BB4C0u},
         [](Call &c) { return playerForgeHook(c.ram, c.ctx, c.rt, c.to); }},
        {{0x2AA320u, 0x2FA840u}, [](Call &c) { return playerItemsHook(c.ram, c.ctx, c.rt, c.to); }},
        // the companions' attacks, support and ability on the page Status; the first puts back what the second has changed for one call
        {{}, [](Call &c) { if (g_movesBack) playerMovesBack(c.ram, c.ctx); return false; }, {}, true},
        {{{0x3FA000u, 0x402F00u}, 0x2EB180u, 0x276FC0u, 0x3255B0u},
         [](Call &c) { return (c.to != 0x276FC0u || c.fromIn(0x3FAB20u, 0x404220u)) && playerMovesHook(c.ram, c.ctx, c.rt, c.to, c.from); }, {0x403D10u, 0x4041F8u, 0x3FC844u}},
        // accessories for companions
        {{0x276FC0u, 0x31AB00u}, [](Call &c) { if (g_wornAsLeader) playerWornBack(c.ram); return false; }},
        {{0x3FE850u, 0x3FEA00u, 0x3FFEB0u, 0x400210u, 0x401790u}, [](Call &c) { return playerWornHook(c.ram, c.ctx, c.rt, c.to); }},
        // the panel of a level up; a line of text is looked up; a room is about to be built
        {{0x3FB390u}, [](Call &c) { if (c.word(0x3FB390u) != 0x27BDFF10u) return false; playerLevelNotice(c.ram, c.ctx, c.rt); return true; }},
        {{0x2EB180u}, [](Call &c) { return playerTextsHook(c.ram, c.ctx, c.rt); }},
        {{0x23A480u}, [](Call &c) { playerBridgeNew(c.a0()); playerModsHook(c.ram, c.a0(), c.from); return false; }},
        // fights: attacks and spells of others, change of person
        {{0x304DD0u, 0x28C880u, 0x385180u}, [](Call &c) { return (g_lending || g_spelling) && playerLendHook(c.ram, c.ctx, c.rt, c.to); }},
        {{0x3A3300u, 0x3A15A0u, 0x3D0340u, 0x3D5A80u, 0x3D5960u, 0x3A0CF0u, 0x399D20u, 0x39A620u, 0x3CF020u}, [](Call &c) { return playerBattleHook(c.ram, c.ctx, c.rt, c.to); }},
        // practice with weapons (Reward_CountPractice): only what the first player strikes down counts, also while the computer leads him (wish of the user).
        // While somebody else is played his number stands at +832; for this one call he is the leader again. g.call runs the game's function without passing this table.
        {{0x383420u}, [](Call &c)
         {
             if (c.word(0x381184u) != 4u) return false;
             const Guest g{c.ram, c.ctx, c.rt}; const uint32_t first = g.get<uint16_t>(g.saved() + 0x832u), now = g.leader();
             if (first == 0u) return false;                     // nobody else is played
             g.lead(first); g.call(0x383420u, c.a0(), GPR_U32(c.ctx, 5)); g.lead(now); return true;
         }},
    };
    return table;
}

// One bit for each address of code: does any hook want it? Nearly all calls stop here.
constexpr uint32_t kCode = 0x100000u, kCodeEnd = 0x500000u;
struct Filter
{
    std::bitset<(kCodeEnd - kCode) / 4u> to; std::vector<uint32_t> from;
    Filter()
    {
        for (const Hook &h : hooks())
        {
            for (const Span &s : h.to) for (uint32_t a = s.first & ~3u; a < s.end; a += 4u) to.set((a - kCode) / 4u);
            from.insert(from.end(), h.from.begin(), h.from.end());
        }
    }
    bool wants(uint32_t t, uint32_t f) const
    {
        if (t - kCode < kCodeEnd - kCode && to[(t - kCode) / 4u]) return true;
        for (uint32_t k : from) if (k == f) return true;
        return false;
    }
};
}

// true: the game's function is left out. "to" may be another function afterwards.
bool playerHooks(uint8_t *ram, R5900Context *ctx, PS2Runtime *rt, uint32_t &to, uint32_t from)
{
    static const Filter filter;
    if (!g_movesBack && !filter.wants(to, from)) return false;
    Call c{ram, ctx, rt, to, from};
    for (const Hook &h : hooks()) if (h.wants(c) && h.run(c)) return true;
    to = c.to; return false;
}
