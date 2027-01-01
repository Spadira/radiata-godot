// Our settings as pages of the game's own Settings Menu (player_settings.cpp).
#pragma once
#include <cstdint>
#include <string>

struct R5900Context;
class PS2Runtime;

bool playerSettingsHook(uint8_t *ram, R5900Context *ctx, PS2Runtime *rt, uint32_t &function);      // true: done, the game's own function is left out; it can also put another in its place
void playerSettingsFrame();                                      // the window's thread, every frame
uint32_t playerSettingsKeys();                                   // while the Settings Menu is open: arrows, Enter and Backspace, whatever is bound to what
bool playerSettingsCatch();                                      // a new key or button is being chosen: the game must not see it

// The Settings Menu can also be opened at one of these instead of its own list (once, the next time it opens).
enum class MenuAt { kSettings, kSaves, kPeople };
void playerSettingsOpenAt(MenuAt what, bool book);               // book: the list of people offers the game's own book of friends
bool playerSettingsBook();                                       // true once: the book has been chosen, the menu is closed

// Our own words on a part of one of the game's pages, in the game's letters.
struct Guest;
std::string pageLetters(const Guest &g, const std::string &text);
std::string pageFitted(const Guest &g, const std::string &text, int width);      // smaller letters when it would be wider
void pageWrite(const Guest &g, uint32_t page, uint32_t part, const std::string &raw, uint32_t owner = 0u, uint32_t colour = 0xFFFFFFFFu);
