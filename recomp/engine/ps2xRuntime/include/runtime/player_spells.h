// The spells the 36 mages learn with their level (player_spells.cpp).
#pragma once
#include <cstdint>
#include <vector>

struct Guest;
struct Spell { uint32_t who; int level; const char *name; int rank; const char *element; int power; bool heal; const char *what; uint32_t donor; int motion, kind, whom, hits, effect; };
struct Known { int k; const Spell *s; };                        // k: which of this mage's different spells, in the order they are learned; s: its strongest rank so far
constexpr int kSpellNumber = 16;                                // in the places of the menu a spell is 16 + k; 0..9 are the person's own attacks, 10 the big spell

std::vector<const Spell *> spellsOf(uint32_t who);              // all of them, learned or not
std::vector<Known> knownSpells(uint32_t who, int level = 0);          // 0 = the level of now
int levelOf(uint32_t who);                                      // 0 = not seen yet
inline bool shield(const Spell &s) { return !s.heal && s.what[0] == 's'; }       // "shield around self .."
void spellsSeen(const uint8_t *ram);                            // the game's thread, once a round

// In a fight
void spellsFollow(const Guest &g, uint32_t fighter, uint32_t who);      // each of ours, once a picture: fetches what the spells need
bool spellGathers(uint32_t who, int k);                         // like the big spells: takes time before it goes off
bool spellReady(uint32_t who, int k);
int32_t castSpell(const Guest &g, uint32_t fighter, uint32_t who, int k, uint32_t whom);        // like the game's own calls: below 0 = not now
bool spellsHook(const Guest &g, uint32_t function);             // 304DD0, 28C880, 385180: true = answered
void spellNone(uint32_t who);                                   // the next big spell is the person's own
extern bool g_spelling;                                         // there is something for spellsHook to do
