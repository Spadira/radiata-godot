// The saves made anywhere, in the game's own page for saving and loading (player_saves.cpp).
#pragma once
#include <cstdint>
#include <string>
#include <vector>

struct R5900Context;
class PS2Runtime;

// What the list shows of a save. It stands in the head of the file, behind the day and the hour.
struct SaveInfo { char mark[4]; uint32_t seconds; uint16_t chapter; uint8_t flags, level; uint32_t people[4]; };      // mark "RSI1"; flags and people as in the game's own saves (save-data.md)
// chapter: the game's number for the title of a save (below 32; it goes with the last place to sleep). Ours adds the room one stands in: bits 5 to 14, bit 15 = it is there.
inline uint32_t saveRoom(const SaveInfo &i) { return i.chapter & 0x8000u ? i.chapter >> 5 & 0x3FFu : 0u; }
constexpr uint32_t kInfoAt = 32u;                               // in SaveHead::where

struct SaveFile { std::string name, file; bool used = false, told = false; std::string when, where; SaveInfo info{}; };      // told: info is there
std::vector<SaveFile> saveFiles();                               // the quick save, then 1 to 40, looked up now
void saveFileWrite(const SaveFile &s);                           // asked for here, done a moment later: saveStateTold
void saveFileLoad(const SaveFile &s);
bool saveFileJustLoaded();                                       // true once, right after a state has been loaded
std::vector<uint8_t> playerShot();                               // the picture for a save (player_menu.cpp)
bool playerSavesHook(uint8_t *ram, R5900Context *ctx, PS2Runtime *rt, uint32_t &function);      // true: done, the game's own function is left out; it can also put another in its place
