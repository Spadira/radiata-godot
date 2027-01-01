// The player's own additions (player_menu.cpp): the settings file, saving anywhere, turbo, the way into our pages of the pause menu.
#pragma once
#include <cstdint>
#include <string>
#include <vector>

constexpr uint32_t kPadL3 = 0x0002u, kPadR3 = 0x0004u, kPadUp = 0x0010u, kPadRight = 0x0020u, kPadDown = 0x0040u, kPadLeft = 0x0080u,
                   kPadL2 = 0x0100u, kPadR2 = 0x0200u, kPadL1 = 0x0400u, kPadR1 = 0x0800u, kPadCircle = 0x2000u, kPadCross = 0x4000u;

// Head of a .sav file: "RSV1", this, the preview (width * height * 3 bytes), then the packed state.
struct SaveHead { uint32_t width, height; uint64_t whole; uint32_t packed; char when[32], where[60]; };

constexpr int kShotW = 384, kShotH = 216;                      // the picture in a save
void saveGameRequest(const std::string &file, const SaveHead &head, const std::vector<uint8_t> &shot);     // savestate.cpp
bool saveStateTold(int &seen, std::string &text, bool &good);   // true once after every finished save or load
bool saveStateInGame();                                         // false: logos and title menu
void saveStateFinish();                                         // waits for files still being written
void playerChangeSetting(const char *name, int v);
bool playerDraws(bool cardShows);                              // something of ours is to be seen in the window; cardShows: the picture itself is the card's (gs_window.cpp)
void playerNote(const std::string &text);                     // from any thread: a line at the top left for a moment
int playerSetting(const char *name, int otherwise);            // from the settings file (PS2X_SETTINGS)
struct R5900Context;
class PS2Runtime;
bool playerMenuHook(uint8_t *ram, R5900Context *ctx, PS2Runtime *rt, uint32_t function);     // the pause menu; true: the game's own function is left out this time
#ifdef RAYLIB_H
void playerMenuFrame(const Rectangle &picture);                 // every frame of the window, after the picture is drawn
#endif
