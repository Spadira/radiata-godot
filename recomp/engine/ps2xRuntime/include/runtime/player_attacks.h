// Attacks of the companions, chosen by the player (player_attacks.cpp).
#pragma once
#include <array>
#include <cstdint>
#include <string>
#include <vector>

struct Attack { int number, hits, strength; bool far_; };
struct Help { int number, kind, whom, effect, value, hits, strength; };       // number 10 = the big spell; whom: 0 a friend, 1 oneself, 3 enemies; kind 0, 1 attacks, 3 healing, 4, 5 support, 6 against enemies, 7 healing for all
using Combo = std::array<int, 5>;                               // -1 = empty
struct Companion { uint32_t who; std::string name; };

std::string personName(const uint8_t *ram, uint32_t who);
std::vector<Companion> companions();                            // who is in the party now
struct Told { const char *name, *what; };                       // from the disc (player_names.inc, player_abilities.inc)
Told moveTold(uint32_t who, int number);                        // of the person's own moves; "" = not known
std::vector<Attack> attacksOf(uint32_t who);
int cpOf(uint32_t who, int number);                             // what a move costs, as with Jack
int cpUsed(uint32_t who, const Combo &combo);
int cpLimit(uint32_t who, int level = 0);                       // what the weapon carries at that level; 0 = the level of now
// The ability of a companion ("Equipped Skill"): 1..39. Their own, or one that Jack has learned, at his level.
constexpr int kAbilities = 39;
Told abilityTold(int ability);
int abilityLearned(int ability);                                // Jack's level in it, 0 = not learned
int abilityOwnLevel(uint32_t who);                              // their own level, also while they have another one
int abilityOwn(uint32_t who);                                   // 0 = none, or not seen yet
int abilityChosen(uint32_t who);                                // 0 = the own one
void chooseAbility(uint32_t who, int ability);
void abilitiesRest(uint8_t *ram);                               // a fight is being counted up: everybody has the own one again
bool attacksChosen(uint32_t who);                               // by the player; otherwise as on the disc
Combo comboOf(uint32_t who, bool byPad = true);                 // false: as the computer plays them
void chooseCombo(uint32_t who, const Combo *combo);             // nullptr: as on the disc again
constexpr int kHelps = 3;                                       // places for help, SELECT
std::vector<Help> ownHelps(uint32_t who);                        // on the disc
std::vector<Help> helpsOf(uint32_t who);                         // with the spells learned (player_spells.h)
bool inTurn(uint32_t who, bool byPad = true);                                      // his combo has spells in it: one place for each press, not a chain
std::array<int, kHelps> helpCombo(uint32_t who);                // numbers, -1 = empty
bool helpChosen(uint32_t who);
void chooseHelp(uint32_t who, const std::array<int, kHelps> *combo);
bool borrows(uint32_t who);                                     // has no attack of its own and uses Jack's
struct Guest;
void companionsSeen(const Guest &g);
void abilityPage(uint32_t function, uint32_t object);          // the page Status opens (404db0) or the pause menu around it is alive (4147f0: the menu asks how long to wait before its line of help; object = the pause menu)
bool comboFollows(uint8_t *ram, uint32_t fighter, uint32_t who, bool byPad);
